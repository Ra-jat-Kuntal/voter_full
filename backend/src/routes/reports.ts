import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { one, q } from '../db.js';
import { inScope, isManager, type AuthUser } from '../auth.js';
import { Where, forbidden, id, optDate, parse } from '../lib/http.js';
import { config } from '../config.js';
import { upcomingMonthDays } from '../lib/dates.js';

const month = z.string().regex(/^\d{4}-\d{2}$/, 'Use YYYY-MM');

function monthRange(m: string) {
  const [y, mo] = m.split('-').map(Number);
  const start = `${m}-01`;
  const next = new Date(Date.UTC(y, mo, 1)).toISOString().slice(0, 7) + '-01';
  const prev = new Date(Date.UTC(y, mo - 2, 1)).toISOString().slice(0, 7);
  return { start, next, prev };
}

/** Employee performance for one month (cohort: work assigned in that month). */
async function performance(me: AuthUser, m: string, userId?: number) {
  const { start, next } = monthRange(m);
  const w = new Where([start, next, config.timezone]);
  w.add(`u.role = 'employee'`);
  if (me.role === 'admin') w.add(inScope(me, w, 'u.scope_area_id'));
  if (me.role === 'employee') w.add(`u.id = ${w.p(me.id)}`);
  if (userId) w.add(`u.id = ${w.p(userId)}`);
  const rows = await q(
    `with win as (select ($1::date)::timestamp at time zone $3 as s, ($2::date)::timestamp at time zone $3 as e)
     select u.id, u.name, a.name as area,
       (select count(*) from complaints c, win where c.assigned_to = u.id and c.created_at >= win.s and c.created_at < win.e)::int as complaints_assigned,
       (select count(*) from complaints c, win where c.assigned_to = u.id and c.created_at >= win.s and c.created_at < win.e and c.status in ('resolved','closed'))::int as complaints_resolved,
       (select count(*) from tasks t, win where t.assigned_to = u.id and t.created_at >= win.s and t.created_at < win.e)::int as tasks_assigned,
       (select count(*) from tasks t, win where t.assigned_to = u.id and t.created_at >= win.s and t.created_at < win.e and t.status = 'done')::int as tasks_done,
       (select count(*) from complaint_updates cu, win where cu.user_id = u.id and cu.kind = 'follow_up' and cu.created_at >= win.s and cu.created_at < win.e)::int
         + (select count(*) from calls cl, win where cl.user_id = u.id and cl.started_at >= win.s and cl.started_at < win.e)::int as follow_ups_done,
       (select count(*) from tasks t where t.assigned_to = u.id and t.status <> 'done' and t.due_at < now())::int
         + (select count(*) from complaints c where c.assigned_to = u.id and c.status in ('open','in_progress') and c.next_follow_up_at < now())::int as missed_follow_ups,
       (select count(*) from tasks t where t.assigned_to = u.id and t.status <> 'done' and t.due_at < now() and t.delay_reason is null)::int as delayed_without_reason
     from users u left join areas a on a.id = u.scope_area_id ${w.sql} order by u.name`, w.params);
  return rows.map((r) => {
    const assigned = r.complaints_assigned + r.tasks_assigned;
    const completed = r.complaints_resolved + r.tasks_done;
    return { ...r, assigned, completed, pending: assigned - completed, completion_rate: assigned ? Math.round((completed / assigned) * 1000) / 10 : null };
  });
}

export default async function (app: FastifyInstance) {
  app.get('/dashboard', async (req) => {
    const me = req.me;
    if (me.role === 'employee') {
      const r = await one(
        `select (select count(*) from tasks where assigned_to = $1 and status <> 'done' and (due_at at time zone $2)::date = (now() at time zone $2)::date)::int as today,
                (select count(*) from tasks where assigned_to = $1 and status <> 'done' and due_at < now())::int as overdue,
                (select count(*) from tasks where assigned_to = $1 and status <> 'done')::int as open_tasks,
                (select count(*) from complaints where assigned_to = $1 and status in ('open','in_progress'))::int as open_complaints,
                (select count(*) from complaints where assigned_to = $1 and status in ('open','in_progress') and next_follow_up_at < now() + interval '1 day')::int as follow_ups_due,
                (select count(*) from tasks where assigned_to = $1 and status = 'done' and completed_at >= date_trunc('month', now() at time zone $2) at time zone $2)::int as done_this_month,
                (select count(*) from notifications where user_id = $1 and read_at is null)::int as unread`,
        [me.id, config.timezone]);
      const perf = (await performance(me, new Date().toISOString().slice(0, 7)))[0] ?? null;
      return { role: me.role, mine: r, performance: perf };
    }
    const w = new Where();
    const cs = inScope(me, w, 'c.village_id');
    const vs = inScope(me, w, 'v.id');
    const totals = await one(
      `select (select count(*) from contacts c where ${cs})::int as contacts,
              (select count(*) from areas v where v.level = 3 and ${vs})::int as villages,
              (select count(*) from complaints c where ${cs})::int as complaints,
              (select count(*) from complaints c where ${cs} and c.status in ('open','in_progress'))::int as complaints_pending,
              (select count(*) from complaints c where ${cs} and c.status in ('resolved','closed'))::int as complaints_resolved,
              (select count(*) from complaints c where ${cs} and c.status in ('open','in_progress') and (c.next_follow_up_at < now() or c.due_date < current_date))::int as complaints_overdue,
              (select count(*) from contacts c where ${cs} and c.birth_md = any(${w.p(upcomingMonthDays(1))}::smallint[]))::int as birthdays_today,
              (select count(*) from contacts c where ${cs} and c.anniv_md = any(${w.p(upcomingMonthDays(1))}::smallint[]))::int as anniversaries_today,
              (select count(*) from users u where u.role <> 'super_admin' and u.active and ${me.role === 'super_admin' ? 'true' : inScope(me, w, 'u.scope_area_id')})::int as team,
              (select count(*) from contacts c where ${cs} and c.created_at > now() - interval '7 days')::int as new_this_week`,
      w.params);
    // Contacts by the next level down from the caller's base area.
    const base = me.role === 'super_admin' ? null : me.scope_area_id;
    const kids = await q(
      `select a.id, a.name, a.level, count(c.id)::int as contacts
         from areas a left join areas v on v.ancestors @> array[a.id] and v.level = 3 left join contacts c on c.village_id = v.id
        where ${base ? 'a.parent_id = $1' : 'a.parent_id is null'} group by a.id order by contacts desc, a.name limit 10`,
      base ? [base] : []);
    const weekly = await q(
      `select to_char(date_trunc('week', c.created_at at time zone $1), 'YYYY-MM-DD') as week, count(*)::int as n
         from contacts c where c.created_at > now() - interval '8 weeks' ${me.role === 'super_admin' ? '' : `and exists (select 1 from areas sa where sa.id = c.village_id and sa.ancestors @> array[$2::bigint])`}
        group by 1 order by 1`, me.role === 'super_admin' ? [config.timezone] : [config.timezone, me.scope_area_id]);
    const aw = new Where();
    const activity = await q(
      `select l.action, l.created_at, u.name as by from activity_log l left join users u on u.id = l.user_id
        ${me.role === 'super_admin' ? '' : `where l.area_id is null and l.user_id = ${aw.p(me.id)} or ${inScope(me, aw, 'l.area_id')}`}
        order by l.created_at desc limit 10`, aw.params);
    const ew = new Where();
    const events = await q(
      `select e.id, e.title, e.kind, e.starts_at, e.location, v.name as village from events e left join areas v on v.id = e.village_id
        where e.starts_at >= now() and ${me.role === 'super_admin' ? 'true' : inScope(me, ew, 'e.village_id')} order by e.starts_at limit 5`, ew.params);
    return { role: me.role, totals, by_area: kids, weekly_contacts: weekly, activity, upcoming_events: events };
  });

  app.get('/reports/performance', async (req) => {
    const f = parse(z.object({ month: month.optional(), user_id: id.optional() }), req.query);
    const m = f.month ?? new Date().toISOString().slice(0, 7);
    const { prev } = monthRange(m);
    const [cur, before] = await Promise.all([performance(req.me, m, f.user_id), performance(req.me, prev, f.user_id)]);
    const prevBy = new Map(before.map((r) => [r.id, r]));
    return {
      month: m, previous_month: prev,
      rows: cur.map((r) => ({ ...r, previous: prevBy.get(r.id) ? { assigned: prevBy.get(r.id)!.assigned, completed: prevBy.get(r.id)!.completed, completion_rate: prevBy.get(r.id)!.completion_rate } : null })),
    };
  });

  // Overdue tasks whose owner has not given a reason yet (management asks "why?").
  app.get('/reports/delayed', async (req) => {
    if (!isManager(req.me)) throw forbidden();
    const w = new Where();
    if (req.me.role === 'admin') w.add(inScope(req.me, w, 'u.scope_area_id'));
    w.add(`t.status <> 'done' and t.due_at < now()`);
    return q(`select t.id, t.title, t.due_at, t.delay_reason, u.id as user_id, u.name as assignee from tasks t join users u on u.id = t.assigned_to
               ${w.sql} order by t.due_at limit 200`, w.params);
  });

  app.get('/reports/summary', async (req) => {
    if (!isManager(req.me)) throw forbidden();
    const f = parse(z.object({ from: optDate, to: optDate, area_id: id.optional() }), req.query);
    const from = f.from ?? new Date(Date.now() - 30 * 864e5).toISOString().slice(0, 10);
    const to = f.to ?? new Date(Date.now() + 864e5).toISOString().slice(0, 10);
    // Each query gets its own parameter list so unused placeholders never appear.
    const mk = () => {
      const w = new Where([from, to]);
      const scope = (col: string) => {
        const parts = [inScope(req.me, w, col)];
        if (f.area_id) parts.push(`exists (select 1 from areas fa where fa.id = ${col} and fa.ancestors @> array[${w.p(f.area_id)}::bigint])`);
        return parts.join(' and ');
      };
      return { w, scope };
    };
    let x = mk();
    const r = await one(
      `select (select count(*) from contacts c where ${x.scope('c.village_id')} and c.created_at >= $1 and c.created_at < $2)::int as new_contacts,
              (select count(*) from complaints c where ${x.scope('c.village_id')} and c.created_at >= $1 and c.created_at < $2)::int as complaints_received,
              (select count(*) from complaints c where ${x.scope('c.village_id')} and c.resolved_at >= $1 and c.resolved_at < $2)::int as complaints_resolved,
              (select count(*) from complaints c where ${x.scope('c.village_id')} and c.status in ('open','in_progress') and $1::date is not null and $2::date is not null)::int as complaints_pending,
              (select count(*) from development_works d where ${x.scope('d.village_id')} and d.status = 'completed' and d.updated_at >= $1 and d.updated_at < $2)::int as works_completed,
              (select count(*) from development_works d where ${x.scope('d.village_id')} and d.status = 'ongoing')::int as works_ongoing,
              (select count(*) from development_works d where ${x.scope('d.village_id')} and d.status = 'proposed')::int as works_proposed,
              (select count(*) from events e where ${x.scope('e.village_id')} and e.starts_at >= $1 and e.starts_at < $2)::int as events_held,
              (select count(*) filter (where p.attended)::int from event_participants p join events e on e.id = p.event_id where ${x.scope('e.village_id')} and e.starts_at >= $1 and e.starts_at < $2) as attendees`,
      x.w.params);
    x = mk();
    const byCategory = await q(
      `select coalesce(c.category, 'Other') as category, count(*)::int as n from complaints c where ${x.scope('c.village_id')} and c.created_at >= $1 and c.created_at < $2
        group by 1 order by 2 desc limit 10`, x.w.params);
    x = mk();
    const topVillages = await q(
      `select v.id, v.name, count(c.id)::int as complaints from complaints c join areas v on v.id = c.village_id
        where ${x.scope('c.village_id')} and c.created_at >= $1 and c.created_at < $2 group by v.id order by 3 desc limit 10`, x.w.params);
    return { from, to, ...r, complaints_by_category: byCategory, top_villages: topVillages };
  });

  app.get('/activity', async (req) => {
    if (!isManager(req.me)) throw forbidden();
    const w = new Where();
    if (req.me.role === 'admin') w.add(`(l.user_id = ${w.p(req.me.id)} or ${inScope(req.me, w, 'l.area_id')})`);
    return q(`select l.*, u.name as by from activity_log l left join users u on u.id = l.user_id ${w.sql} order by l.created_at desc limit 100`, w.params);
  });
}
