import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { one, q } from '../db.js';
import { inScope, isManager, type AuthUser } from '../auth.js';
import { HttpError, Where, forbidden, id, idParam, optTs, page, parse, present } from '../lib/http.js';
import { notify } from '../lib/notify.js';
import { assertAssignable } from './complaints.js';
import { config } from '../config.js';

const taskIn = z.object({
  title: z.string().trim().min(2).max(200),
  description: z.string().max(5000).nullish(),
  assigned_to: id,
  complaint_id: id.nullish(),
  contact_id: id.nullish(),
  village_id: id.nullish(),
  due_at: optTs,
});

function taskScope(me: AuthUser, w: Where) {
  if (me.role === 'super_admin') return 'true';
  if (me.role === 'employee') return `t.assigned_to = ${w.p(me.id)}`;
  return `(t.created_by = ${w.p(me.id)} or t.assigned_to = ${w.p(me.id)} or ${inScope(me, w, 'au.scope_area_id')})`;
}

async function loadTask(me: AuthUser, tid: number) {
  const w = new Where([tid]);
  const t = await one(`select t.*, au.name as assignee from tasks t join users au on au.id = t.assigned_to where t.id = $1 and ${taskScope(me, w)}`, w.params);
  if (!t) throw new HttpError(404, 'Task not found');
  return t;
}

export default async function (app: FastifyInstance) {
  app.get('/tasks', async (req) => {
    const f = parse(page.extend({
      status: z.enum(['pending', 'in_progress', 'done', 'open']).optional(),   // open = pending + in_progress
      when: z.enum(['today', 'overdue', 'upcoming']).optional(),
      assigned_to: id.optional(), complaint_id: id.optional(), mine: z.enum(['true', 'false']).optional(),
    }), req.query);
    const w = new Where();
    w.add(taskScope(req.me, w));
    if (f.mine === 'true') w.add(`t.assigned_to = ${w.p(req.me.id)}`);
    if (f.status === 'open') w.add(`t.status <> 'done'`);
    else if (f.status) w.add(`t.status = ${w.p(f.status)}`);
    if (f.when === 'today') { const tz = w.p(config.timezone); w.add(`t.status <> 'done' and (t.due_at at time zone ${tz})::date = (now() at time zone ${tz})::date`); }
    if (f.when === 'overdue') w.add(`t.status <> 'done' and t.due_at < now()`);
    if (f.when === 'upcoming') w.add(`t.status <> 'done' and t.due_at >= now()`);
    if (f.assigned_to) w.add(`t.assigned_to = ${w.p(f.assigned_to)}`);
    if (f.complaint_id) w.add(`t.complaint_id = ${w.p(f.complaint_id)}`);
    return q(
      `select t.*, au.name as assignee, c.ref_no as complaint_ref, ct.name as contact_name, ct.mobile as contact_mobile, v.name as village,
              (t.status <> 'done' and t.due_at < now()) as overdue
         from tasks t join users au on au.id = t.assigned_to left join complaints c on c.id = t.complaint_id
         left join contacts ct on ct.id = t.contact_id left join areas v on v.id = t.village_id
         ${w.sql} order by (t.status = 'done'), t.due_at nulls last, t.id limit ${w.p(f.limit)} offset ${w.p(f.offset)}`, w.params);
  });

  app.post('/tasks', async (req, rep) => {
    const b = parse(taskIn, req.body);
    if (!isManager(req.me) && b.assigned_to !== req.me.id) throw forbidden('Employees can only add tasks for themselves');
    await assertAssignable(req.me, b.assigned_to);
    const t = await one(
      `insert into tasks (title, description, assigned_to, created_by, complaint_id, contact_id, village_id, due_at)
       values ($1,$2,$3,$4,$5,$6,$7,$8) returning *`,
      [b.title, b.description ?? null, b.assigned_to, req.me.id, b.complaint_id ?? null, b.contact_id ?? null, b.village_id ?? null, b.due_at ?? null]);
    if (b.assigned_to !== req.me.id) await notify(b.assigned_to, 'task_assigned', 'New task assigned', b.title, `/tasks/${t.id}`);
    rep.code(201);
    return t;
  });

  app.patch('/tasks/:id', async (req) => {
    const { id: tid } = parse(idParam, req.params);
    const cur = await loadTask(req.me, tid);
    const b = present(parse(taskIn.partial().extend({ status: z.enum(['pending', 'in_progress', 'done']).optional(), delay_reason: z.string().trim().max(2000).nullish() }), req.body), req.body);
    if (!isManager(req.me) && Object.keys(b).some((k) => !['status', 'delay_reason'].includes(k))) throw forbidden('You can only update status and delay reason');
    if (b.assigned_to) await assertAssignable(req.me, b.assigned_to);
    // "Ask for reasons for delayed tasks": completing late needs a reason.
    if (b.status === 'done' && cur.due_at && new Date(cur.due_at) < new Date() && !(b.delay_reason ?? cur.delay_reason))
      throw new HttpError(422, 'This task is overdue. Add a reason for the delay to complete it.', { needs: 'delay_reason' });
    const keys = Object.keys(b);
    if (!keys.length) return cur;
    const w = new Where([tid]);
    const sets = keys.map((k) => `${k} = ${w.p((b as any)[k] ?? null)}`);
    if (b.status === 'done') sets.push('completed_at = coalesce(completed_at, now())');
    else if (b.status) sets.push('completed_at = null');
    await q(`update tasks set ${sets.join(', ')} where id = $1`, w.params);
    if (b.assigned_to && b.assigned_to !== cur.assigned_to) await notify(b.assigned_to, 'task_assigned', 'Task assigned to you', cur.title, `/tasks/${tid}`);
    if (b.status === 'done' && cur.created_by && cur.created_by !== req.me.id)
      await notify(cur.created_by, 'task_done', `${req.me.name} completed a task`, cur.title, `/tasks/${tid}`);
    return loadTask(req.me, tid);
  });

  // Management asks the employee why an overdue task is late; the employee answers when completing it.
  app.post('/tasks/:id/ask-reason', async (req) => {
    if (!isManager(req.me)) throw forbidden();
    const { id: tid } = parse(idParam, req.params);
    const t = await loadTask(req.me, tid);
    if (t.status === 'done') throw new HttpError(400, 'Task is already done');
    await notify(t.assigned_to, 'delay_reason', `${req.me.name} asks why this task is late`, t.title, `/tasks/${tid}`, `ask-${tid}-${new Date().toISOString().slice(0, 10)}`);
    return { ok: true };
  });

  // Employee gives a reason without completing the task.
  app.post('/tasks/:id/reason', async (req) => {
    const { id: tid } = parse(idParam, req.params);
    const t = await loadTask(req.me, tid);
    if (t.assigned_to !== req.me.id) throw forbidden();
    const b = parse(z.object({ reason: z.string().trim().min(2).max(2000) }), req.body);
    await q('update tasks set delay_reason = $2 where id = $1', [tid, b.reason]);
    if (t.created_by && t.created_by !== req.me.id) await notify(t.created_by, 'delay_reason_given', `${req.me.name}: reason for delay`, `${t.title}: ${b.reason}`, `/tasks/${tid}`);
    return loadTask(req.me, tid);
  });

  app.delete('/tasks/:id', async (req) => {
    if (!isManager(req.me)) throw forbidden();
    const { id: tid } = parse(idParam, req.params);
    await loadTask(req.me, tid);
    await q('delete from tasks where id = $1', [tid]);
    return { ok: true };
  });
}
