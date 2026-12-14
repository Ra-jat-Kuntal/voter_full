import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { one, q } from '../db.js';
import { assertAreaInScope, inScope, isManager, requireRole } from '../auth.js';
import { HttpError, Where, forbidden, id, idParam, optDate, optTs, page, parse, present } from '../lib/http.js';
import { logActivity } from '../lib/activity.js';
import { sendWhatsApp } from '../lib/whatsapp.js';
import { config } from '../config.js';

async function village(me: any, vid: number) {
  await assertAreaInScope(me, vid);
  const v = await one('select id, name, name_hi, meta, ancestors, level from areas where id = $1', [vid]);
  if (v.level !== 2) throw new HttpError(400, 'Not a village');
  return v;
}

const workIn = z.object({
  village_id: id,
  title: z.string().trim().min(2).max(200),
  description: z.string().max(5000).nullish(),
  status: z.enum(['proposed', 'ongoing', 'completed']).default('proposed'),
  department: z.string().max(120).nullish(),
  budget: z.number().nonnegative().nullish(),
  start_date: optDate,
  end_date: optDate,
  photos: z.array(z.string().url()).max(30).default([]),
});

const eventIn = z.object({
  village_id: id.nullish(),
  kind: z.enum(['meeting', 'event']).default('meeting'),
  title: z.string().trim().min(2).max(200),
  description: z.string().max(5000).nullish(),
  starts_at: z.string().datetime({ offset: true }),
  location: z.string().max(300).nullish(),
  minutes: z.string().max(10000).nullish(),
});

export default async function (app: FastifyInstance) {
  // Village directory with headline numbers.
  app.get('/villages', async (req) => {
    if (!isManager(req.me)) throw forbidden();
    const f = parse(page.extend({ q: z.string().optional(), area_id: id.optional() }), req.query);
    const w = new Where();
    w.add('a.level = 2');
    w.add(inScope(req.me, w, 'a.id'));
    if (f.q) w.add(`a.name ilike ${w.p('%' + f.q + '%')}`);
    if (f.area_id) w.add(`a.ancestors @> array[${w.p(f.area_id)}::bigint]`);
    const total = (await one(`select count(*)::int n from areas a ${w.sql}`, w.params)).n;
    const rows = await q(
      `select a.id, a.name, a.name_hi, a.meta,
              (select string_agg(p.name, ' / ' order by p.level) from areas p where p.id = any(a.ancestors) and p.id <> a.id) as path,
              (select count(*) from contacts c where c.village_id = a.id)::int as contacts,
              (select count(*) from complaints c where c.village_id = a.id and c.status in ('open','in_progress'))::int as open_complaints,
              (select count(*) from development_works d where d.village_id = a.id and d.status = 'ongoing')::int as ongoing_works
         from areas a ${w.sql} order by a.name limit ${w.p(f.limit)} offset ${w.p(f.offset)}`,
      w.params,
    );
    return { total, rows };
  });

  // Everything about one village (e.g. "Asawar"): contacts, works, meetings, complaints.
  app.get('/villages/:id', async (req) => {
    if (!isManager(req.me)) throw forbidden();
    const { id: vid } = parse(idParam, req.params);
    const v = await village(req.me, vid);
    const [stats, works, meetings, complaints, crumbs] = await Promise.all([
      one(`select count(*)::int as contacts,
                  count(*) filter (where gender = 'M')::int as male,
                  count(*) filter (where gender = 'F')::int as female,
                  count(*) filter (where status = 'active')::int as active,
                  count(*) filter (where mobile is not null)::int as with_mobile
             from contacts where village_id = $1`, [vid]),
      q(`select id, title, status, department, budget, start_date, end_date, photos from development_works where village_id = $1 order by updated_at desc`, [vid]),
      q(`select e.id, e.title, e.kind, e.starts_at, e.location,
                (select count(*) from event_participants p where p.event_id = e.id)::int as invited,
                (select count(*) from event_participants p where p.event_id = e.id and p.attended)::int as attended
           from events e where e.village_id = $1 order by e.starts_at desc limit 50`, [vid]),
      q(`select c.id, c.ref_no, c.title, c.status, c.created_at, u.name as assignee
           from complaints c left join users u on u.id = c.assigned_to where c.village_id = $1 order by c.created_at desc limit 50`, [vid]),
      q(`select id, level, name from areas where id = any($1) order by level`, [v.ancestors]),
    ]);
    const complaintCounts = await one(
      `select count(*) filter (where status = 'open')::int as open, count(*) filter (where status = 'in_progress')::int as in_progress,
              count(*) filter (where status = 'resolved')::int as resolved, count(*) filter (where status = 'closed')::int as closed
         from complaints where village_id = $1`, [vid]);
    return {
      id: v.id, name: v.name, name_hi: v.name_hi, profile: v.meta, breadcrumb: crumbs, stats, complaint_counts: complaintCounts,
      works: { completed: works.filter((w) => w.status === 'completed'), ongoing: works.filter((w) => w.status === 'ongoing'), proposed: works.filter((w) => w.status === 'proposed') },
      meetings, complaints,
    };
  });

  // ---- development works
  app.get('/works', async (req) => {
    if (!isManager(req.me)) throw forbidden();
    const f = parse(page.extend({ village_id: id.optional(), area_id: id.optional(), status: z.enum(['proposed', 'ongoing', 'completed']).optional() }), req.query);
    const w = new Where();
    w.add(inScope(req.me, w, 'd.village_id'));
    if (f.village_id) w.add(`d.village_id = ${w.p(f.village_id)}`);
    if (f.area_id) w.add(`exists (select 1 from areas a where a.id = d.village_id and a.ancestors @> array[${w.p(f.area_id)}::bigint])`);
    if (f.status) w.add(`d.status = ${w.p(f.status)}`);
    return q(`select d.*, v.name as village from development_works d join areas v on v.id = d.village_id ${w.sql}
               order by d.updated_at desc limit ${w.p(f.limit)} offset ${w.p(f.offset)}`, w.params);
  });

  app.post('/works', async (req, rep) => {
    requireRole(req, 'super_admin', 'admin');
    const b = parse(workIn, req.body);
    await village(req.me, b.village_id);
    const r = await one(
      `insert into development_works (village_id, title, description, status, department, budget, start_date, end_date, photos, created_by)
       values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) returning *`,
      [b.village_id, b.title, b.description ?? null, b.status, b.department ?? null, b.budget ?? null, b.start_date ?? null, b.end_date ?? null, b.photos, req.me.id],
    );
    await logActivity(req.me, `added ${b.status} work "${b.title}"`, 'work', r.id, b.village_id);
    rep.code(201);
    return r;
  });

  app.patch('/works/:id', async (req) => {
    requireRole(req, 'super_admin', 'admin');
    const { id: wid } = parse(idParam, req.params);
    const cur = await one('select * from development_works where id = $1', [wid]);
    if (!cur) throw new HttpError(404, 'Work not found');
    await assertAreaInScope(req.me, cur.village_id);
    const b = present(parse(workIn.partial().omit({ village_id: true }), req.body), req.body);
    const keys = Object.keys(b);
    if (!keys.length) return cur;
    const w = new Where([wid]);
    const r = await one(`update development_works set ${keys.map((k) => `${k} = ${w.p((b as any)[k] ?? null)}`).join(', ')}, updated_at = now()
                          where id = $1 returning *`, w.params);
    if (b.status && b.status !== cur.status) await logActivity(req.me, `marked "${cur.title}" ${b.status}`, 'work', wid, cur.village_id);
    return r;
  });

  app.delete('/works/:id', async (req) => {
    requireRole(req, 'super_admin', 'admin');
    const { id: wid } = parse(idParam, req.params);
    const cur = await one('select village_id from development_works where id = $1', [wid]);
    if (!cur) throw new HttpError(404, 'Work not found');
    await assertAreaInScope(req.me, cur.village_id);
    await q('delete from development_works where id = $1', [wid]);
    return { ok: true };
  });

  // ---- events & meetings
  app.get('/events', async (req) => {
    const f = parse(page.extend({ village_id: id.optional(), from: optTs, to: optTs }), req.query);
    const w = new Where();
    if (req.me.role !== 'super_admin') {
      // events without a village belong to whoever created them / super admins
      w.add(`(e.village_id is null and e.created_by = ${w.p(req.me.id)} or ${inScope(req.me, w, 'e.village_id')})`);
    }
    if (f.village_id) w.add(`e.village_id = ${w.p(f.village_id)}`);
    if (f.from) w.add(`e.starts_at >= ${w.p(f.from)}`);
    if (f.to) w.add(`e.starts_at < ${w.p(f.to)}`);
    return q(`select e.*, v.name as village,
                     (select count(*) from event_participants p where p.event_id = e.id)::int as invited,
                     (select count(*) from event_participants p where p.event_id = e.id and p.attended)::int as attended
                from events e left join areas v on v.id = e.village_id ${w.sql}
               order by e.starts_at limit ${w.p(f.limit)} offset ${w.p(f.offset)}`, w.params);
  });

  async function loadEvent(me: any, eid: number) {
    const e = await one('select * from events e where id = $1', [eid]);
    if (!e) throw new HttpError(404, 'Event not found');
    if (e.village_id) await assertAreaInScope(me, e.village_id);
    else if (me.role !== 'super_admin' && e.created_by !== me.id) throw forbidden();
    return e;
  }

  app.get('/events/:id', async (req) => {
    const { id: eid } = parse(idParam, req.params);
    const e = await loadEvent(req.me, eid);
    const participants = await q(
      `select c.id, c.name, c.mobile, v.name as village, p.attended from event_participants p
         join contacts c on c.id = p.contact_id join areas v on v.id = c.village_id where p.event_id = $1 order by c.name`, [eid]);
    return { ...e, participants };
  });

  app.post('/events', async (req, rep) => {
    requireRole(req, 'super_admin', 'admin');
    const b = parse(eventIn, req.body);
    if (b.village_id) await village(req.me, b.village_id);
    const e = await one(
      `insert into events (village_id, kind, title, description, starts_at, location, minutes, created_by)
       values ($1,$2,$3,$4,$5,$6,$7,$8) returning *`,
      [b.village_id ?? null, b.kind, b.title, b.description ?? null, b.starts_at, b.location ?? null, b.minutes ?? null, req.me.id]);
    await logActivity(req.me, `scheduled ${b.kind} "${b.title}"`, 'event', e.id, b.village_id ?? null);
    rep.code(201);
    return e;
  });

  app.patch('/events/:id', async (req) => {
    requireRole(req, 'super_admin', 'admin');
    const { id: eid } = parse(idParam, req.params);
    await loadEvent(req.me, eid);
    const b = present(parse(eventIn.partial().omit({ village_id: true }), req.body), req.body);
    const keys = Object.keys(b);
    if (!keys.length) return loadEvent(req.me, eid);
    const w = new Where([eid]);
    return one(`update events set ${keys.map((k) => `${k} = ${w.p((b as any)[k] ?? null)}`).join(', ')} where id = $1 returning *`, w.params);
  });

  app.delete('/events/:id', async (req) => {
    requireRole(req, 'super_admin', 'admin');
    const { id: eid } = parse(idParam, req.params);
    await loadEvent(req.me, eid);
    await q('delete from events where id = $1', [eid]);
    return { ok: true };
  });

  // Invite contacts (by ids, or everyone matching a village) and mark attendance.
  app.post('/events/:id/participants', async (req) => {
    requireRole(req, 'super_admin', 'admin');
    const { id: eid } = parse(idParam, req.params);
    await loadEvent(req.me, eid);
    const b = parse(z.object({ contact_ids: z.array(id).max(20000).default([]), village_id: id.optional() }), req.body);
    let ids = b.contact_ids;
    if (b.village_id) {
      await village(req.me, b.village_id);
      ids = ids.concat((await q('select id from contacts where village_id = $1 and status = $2', [b.village_id, 'active'])).map((r) => r.id));
    }
    const w = new Where([eid, ids]);
    const scope = req.me.role === 'super_admin' ? 'true' : inScope(req.me, w, 'c.village_id');
    const r = await q(`insert into event_participants (event_id, contact_id)
                         select $1, c.id from contacts c where c.id = any($2::bigint[]) and ${scope}
                       on conflict do nothing returning contact_id`, w.params);
    return { added: r.length };
  });

  // Send the meeting notice on WhatsApp now to every invited contact with a mobile number.
  app.post('/events/:id/notify', async (req) => {
    requireRole(req, 'super_admin', 'admin');
    const { id: eid } = parse(idParam, req.params);
    const e = await loadEvent(req.me, eid);
    const people = await q(`select c.id, c.mobile from event_participants p join contacts c on c.id = p.contact_id where p.event_id = $1 and c.mobile is not null`, [eid]);
    const when = new Date(e.starts_at).toLocaleString('en-IN', { timeZone: config.timezone, dateStyle: 'medium', timeStyle: 'short' });
    let sent = 0;
    for (const p of people) {
      if (await sendWhatsApp(p.mobile, `${e.title}, ${when}${e.location ? ', ' + e.location : ''}`)) {
        sent++;
        await q('update event_participants set reminded_at = now() where event_id = $1 and contact_id = $2', [eid, p.id]);
      }
    }
    return { recipients: people.length, sent, whatsapp_configured: Boolean(config.whatsapp.token) };
  });

  app.put('/events/:id/attendance', async (req) => {
    const { id: eid } = parse(idParam, req.params);
    await loadEvent(req.me, eid);
    const b = parse(z.object({ contact_id: id, attended: z.boolean() }), req.body);
    const r = await q('update event_participants set attended = $3 where event_id = $1 and contact_id = $2 returning contact_id', [eid, b.contact_id, b.attended]);
    if (!r.length) throw new HttpError(404, 'Not a participant');
    return { ok: true };
  });
}
