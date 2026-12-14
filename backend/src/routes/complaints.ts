import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { one, q, tx } from '../db.js';
import { assertAreaInScope, inScope, isManager, type AuthUser } from '../auth.js';
import { HttpError, Where, forbidden, id, idParam, optDate, optTs, page, parse, present } from '../lib/http.js';
import { logActivity } from '../lib/activity.js';
import { notify } from '../lib/notify.js';
import { visibleContact } from './contacts.js';

const STATUSES = ['open', 'in_progress', 'resolved', 'closed'] as const;

const complaintIn = z.object({
  contact_id: id.nullish(),
  village_id: id.nullish(),
  title: z.string().trim().min(3).max(200),
  description: z.string().max(5000).nullish(),
  category: z.string().max(80).nullish(),
  department: z.string().max(120).nullish(),
  authority_id: id.nullish(),
  assigned_to: id.nullish(),
  priority: z.number().int().min(1).max(3).default(2),
  due_date: optDate,
  next_follow_up_at: optTs,
});

/** Assignee must be an active user whose area overlaps the caller's scope. */
export async function assertAssignable(me: AuthUser, userId: number) {
  const u = await one('select id, active, scope_area_id, role from users where id = $1', [userId]);
  if (!u || !u.active) throw new HttpError(400, 'Assignee not found or disabled');
  if (me.role === 'employee' && userId !== me.id) throw forbidden('Employees can only assign to themselves');
  if (me.role === 'admin' && u.id !== me.id) {
    if (u.role !== 'employee') throw forbidden('Admins assign work to employees');
    await assertAreaInScope(me, u.scope_area_id);
  }
}

async function loadComplaint(me: AuthUser, cid: number) {
  const w = new Where([cid]);
  const extra = me.role === 'employee' ? `and c.assigned_to = ${w.p(me.id)}` : me.role === 'admin' ? `and ${inScope(me, w, 'c.village_id')}` : '';
  const c = await one(
    `select c.*, v.name as village, ct.name as contact_name, ct.mobile as contact_mobile, u.name as assignee, a.name as authority_name, a.designation as authority_designation
       from complaints c join areas v on v.id = c.village_id left join contacts ct on ct.id = c.contact_id
       left join users u on u.id = c.assigned_to left join authorities a on a.id = c.authority_id
      where c.id = $1 ${extra}`, w.params);
  if (!c) throw new HttpError(404, 'Complaint not found');
  return c;
}

export default async function (app: FastifyInstance) {
  app.get('/complaints', async (req) => {
    const f = parse(page.extend({
      status: z.preprocess((v) => (typeof v === 'string' ? v.split(',') : v), z.array(z.enum(STATUSES))).optional(),
      assigned_to: id.optional(), village_id: id.optional(), area_id: id.optional(), contact_id: id.optional(),
      overdue: z.enum(['true', 'false']).optional(), followup_due: z.enum(['true', 'false']).optional(), q: z.string().optional(), mine: z.enum(['true', 'false']).optional(),
    }), req.query);
    const w = new Where();
    if (req.me.role === 'employee' || f.mine === 'true') w.add(`c.assigned_to = ${w.p(req.me.id)}`);
    else if (req.me.role === 'admin') w.add(inScope(req.me, w, 'c.village_id'));
    if (f.status?.length) w.add(`c.status = any(${w.p(f.status)}::complaint_status[])`);
    if (f.assigned_to) w.add(`c.assigned_to = ${w.p(f.assigned_to)}`);
    if (f.village_id) w.add(`c.village_id = ${w.p(f.village_id)}`);
    if (f.contact_id) w.add(`c.contact_id = ${w.p(f.contact_id)}`);
    if (f.area_id) w.add(`exists (select 1 from areas a where a.id = c.village_id and a.ancestors @> array[${w.p(f.area_id)}::bigint])`);
    if (f.overdue === 'true') w.add(`c.status in ('open','in_progress') and (c.next_follow_up_at < now() or c.due_date < current_date)`);
    if (f.followup_due === 'true') w.add(`c.status in ('open','in_progress') and c.next_follow_up_at < now() + interval '1 day'`);
    if (f.q) w.add(`(c.title ilike ${w.p('%' + f.q + '%')} or c.ref_no ilike ${w.p('%' + f.q + '%')})`);
    const total = (await one(`select count(*)::int n from complaints c ${w.sql}`, w.params)).n;
    const rows = await q(
      `select c.id, c.ref_no, c.title, c.status, c.priority, c.category, c.department, c.due_date, c.next_follow_up_at, c.created_at,
              c.village_id, v.name as village, c.contact_id, ct.name as contact_name, ct.mobile as contact_mobile, c.assigned_to, u.name as assignee,
              (c.status in ('open','in_progress') and (c.next_follow_up_at < now() or c.due_date < current_date)) as overdue
         from complaints c join areas v on v.id = c.village_id left join contacts ct on ct.id = c.contact_id left join users u on u.id = c.assigned_to
         ${w.sql} order by c.status, c.priority, coalesce(c.next_follow_up_at, c.created_at) limit ${w.p(f.limit)} offset ${w.p(f.offset)}`,
      w.params);
    return { total, rows };
  });

  app.get('/complaints/:id', async (req) => {
    const { id: cid } = parse(idParam, req.params);
    const c = await loadComplaint(req.me, cid);
    const updates = await q(
      `select cu.*, u.name as by from complaint_updates cu left join users u on u.id = cu.user_id where complaint_id = $1 order by created_at`, [cid]);
    const tasks = await q('select id, title, status, due_at, assigned_to from tasks where complaint_id = $1 order by created_at', [cid]);
    return { ...c, updates, tasks };
  });

  app.post('/complaints', async (req, rep) => {
    const b = parse(complaintIn, req.body);
    let villageId = b.village_id ?? null;
    if (b.contact_id) {
      const ct = await visibleContact(req.me, b.contact_id);
      villageId ??= ct.village_id;
    }
    if (!villageId) throw new HttpError(400, 'Choose a village or a contact');
    await assertAreaInScope(req.me, villageId);
    const assignee = b.assigned_to ?? (req.me.role === 'employee' ? req.me.id : null);
    if (assignee) await assertAssignable(req.me, assignee);
    const c = await tx(async (t) => {
      const r = (await t.query(
        `insert into complaints (contact_id, village_id, title, description, category, department, authority_id, assigned_to, priority,
                                 due_date, next_follow_up_at, created_by)
         values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12) returning *`,
        [b.contact_id ?? null, villageId, b.title, b.description ?? null, b.category ?? null, b.department ?? null, b.authority_id ?? null,
          assignee, b.priority, b.due_date ?? null, b.next_follow_up_at ?? null, req.me.id])).rows[0];
      const ref = `C${new Date().getFullYear() % 100}-${String(r.id).padStart(5, '0')}`;
      await t.query('update complaints set ref_no = $2 where id = $1', [r.id, ref]);
      await t.query(`insert into complaint_updates (complaint_id, user_id, kind, body, to_status) values ($1,$2,'status','Complaint registered','open')`, [r.id, req.me.id]);
      return { ...r, ref_no: ref };
    });
    if (assignee && assignee !== req.me.id) await notify(assignee, 'complaint_assigned', `New complaint ${c.ref_no}`, b.title, `/complaints/${c.id}`);
    await logActivity(req.me, `registered complaint ${c.ref_no}`, 'complaint', c.id, villageId);
    rep.code(201);
    return c;
  });

  app.patch('/complaints/:id', async (req) => {
    const { id: cid } = parse(idParam, req.params);
    const cur = await loadComplaint(req.me, cid);
    const b = present(parse(complaintIn.partial().extend({
      status: z.enum(STATUSES).optional(),
      resolution_notes: z.string().max(5000).nullish(),
      note: z.string().max(5000).optional(),        // optional comment stored with the change
    }), req.body), req.body);
    const managerOnly = ['contact_id', 'village_id', 'title', 'category', 'department', 'authority_id', 'assigned_to', 'priority', 'due_date', 'description'] as const;
    if (!isManager(req.me) && managerOnly.some((k) => b[k] !== undefined)) throw forbidden('Only admins can edit these fields');
    if (b.village_id) await assertAreaInScope(req.me, b.village_id);
    if (b.assigned_to) await assertAssignable(req.me, b.assigned_to);
    if (b.status === 'resolved' && !(b.resolution_notes ?? cur.resolution_notes)) throw new HttpError(400, 'Add resolution notes before resolving');
    const { note, ...fields } = b;
    const keys = Object.keys(fields);
    await tx(async (t) => {
      if (keys.length) {
        const w = new Where([cid]);
        const sets = keys.map((k) => `${k} = ${w.p((fields as any)[k] ?? null)}`);
        if (b.status === 'resolved' || b.status === 'closed') sets.push('resolved_at = coalesce(resolved_at, now())');
        if (b.status === 'open' || b.status === 'in_progress') sets.push('resolved_at = null');
        await t.query(`update complaints set ${sets.join(', ')}, updated_at = now() where id = $1`, w.params);
      }
      if (b.status && b.status !== cur.status)
        await t.query(`insert into complaint_updates (complaint_id, user_id, kind, body, from_status, to_status) values ($1,$2,'status',$3,$4,$5)`,
          [cid, req.me.id, note ?? b.resolution_notes ?? null, cur.status, b.status]);
      else if (note) await t.query(`insert into complaint_updates (complaint_id, user_id, kind, body) values ($1,$2,'note',$3)`, [cid, req.me.id, note]);
      if (b.assigned_to && b.assigned_to !== cur.assigned_to)
        await t.query(`insert into complaint_updates (complaint_id, user_id, kind, body) values ($1,$2,'assign',$3)`,
          [cid, req.me.id, `Assigned to ${(await t.query('select name from users where id = $1', [b.assigned_to])).rows[0].name}`]);
    });
    if (b.assigned_to && b.assigned_to !== cur.assigned_to && b.assigned_to !== req.me.id)
      await notify(b.assigned_to, 'complaint_assigned', `Complaint ${cur.ref_no} assigned to you`, cur.title, `/complaints/${cid}`);
    if (b.status && b.status !== cur.status) await logActivity(req.me, `moved ${cur.ref_no} to ${b.status.replace('_', ' ')}`, 'complaint', cid, cur.village_id);
    return loadComplaint(req.me, cid);
  });

  // Follow-up / note. A follow-up counts toward the employee's performance.
  app.post('/complaints/:id/updates', async (req, rep) => {
    const { id: cid } = parse(idParam, req.params);
    const cur = await loadComplaint(req.me, cid);
    const b = parse(z.object({ kind: z.enum(['note', 'follow_up']).default('follow_up'), body: z.string().trim().min(1).max(5000), next_follow_up_at: optTs }), req.body);
    const u = await one(`insert into complaint_updates (complaint_id, user_id, kind, body) values ($1,$2,$3,$4) returning *`, [cid, req.me.id, b.kind, b.body]);
    const nextStatus = cur.status === 'open' && b.kind === 'follow_up' ? 'in_progress' : cur.status;
    await q(`update complaints set next_follow_up_at = $2, status = $3, updated_at = now() where id = $1`,
      [cid, b.next_follow_up_at === undefined ? cur.next_follow_up_at : b.next_follow_up_at, nextStatus]);
    rep.code(201);
    return u;
  });

  app.post('/complaints/:id/escalate', async (req) => {
    if (!isManager(req.me)) throw forbidden();
    const { id: cid } = parse(idParam, req.params);
    const cur = await loadComplaint(req.me, cid);
    const b = parse(z.object({ authority_id: id, body: z.string().max(5000).nullish() }), req.body);
    const a = await one('select name, designation from authorities where id = $1', [b.authority_id]);
    if (!a) throw new HttpError(404, 'Authority not found');
    await q('update complaints set authority_id = $2, escalation_level = escalation_level + 1, updated_at = now() where id = $1', [cid, b.authority_id]);
    await q(`insert into complaint_updates (complaint_id, user_id, kind, body) values ($1,$2,'escalate',$3)`,
      [cid, req.me.id, `Escalated to ${a.designation} ${a.name}${b.body ? ': ' + b.body : ''}`]);
    await logActivity(req.me, `escalated ${cur.ref_no} to ${a.designation}`, 'complaint', cid, cur.village_id);
    return loadComplaint(req.me, cid);
  });
}
