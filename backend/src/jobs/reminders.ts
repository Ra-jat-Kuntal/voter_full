import { one, pool, q } from '../db.js';
import { config } from '../config.js';
import { notify } from '../lib/notify.js';
import { sendWhatsApp } from '../lib/whatsapp.js';
import { today, upcomingMonthDays } from '../lib/dates.js';

const scopeOf = (alias: string, userAlias = 'm') =>
  `(${userAlias}.role = 'super_admin' or exists (select 1 from areas sa where sa.id = ${alias} and sa.ancestors @> array[${userAlias}.scope_area_id]))`;

/**
 * Daily reminders (run once a day, 8 AM IST by default):
 * pending complaints, follow-ups due, overdue tasks, tomorrow's meetings,
 * birthdays & anniversaries, weekly summary (Mondays), fortnightly performance (1st & 16th).
 * Every notification has a dedupe key, so running twice on a day is harmless.
 */
export async function runDailyReminders(day = today()) {
  const out: Record<string, number> = {};
  const bump = (k: string, n = 1) => { out[k] = (out[k] ?? 0) + n; };
  const tz = config.timezone;

  // 1. Pending complaints digest per assignee.
  for (const r of await q(`select assigned_to as uid, count(*)::int n from complaints where status in ('open','in_progress') and assigned_to is not null group by 1`)) {
    await notify(r.uid, 'daily_pending', `${r.n} pending complaint${r.n > 1 ? 's' : ''}`, 'Open the app to follow up today.', '/complaints?mine=true', `pending-${day}`);
    bump('pending_digest');
  }
  // 2. Complaint follow-ups due today (or already missed).
  for (const r of await q(
    `select c.id, c.ref_no, c.title, c.assigned_to from complaints c
      where c.status in ('open','in_progress') and c.assigned_to is not null and (c.next_follow_up_at at time zone $1)::date <= $2::date`, [tz, day])) {
    await notify(r.assigned_to, 'follow_up', `Follow up ${r.ref_no}`, r.title, `/complaints/${r.id}`, `fu-${r.id}-${day}`);
    bump('follow_ups');
  }
  // 3. Overdue tasks: tell the assignee, and the person who assigned it.
  for (const r of await q(`select t.id, t.title, t.assigned_to, t.created_by, u.name from tasks t join users u on u.id = t.assigned_to where t.status <> 'done' and t.due_at < now()`)) {
    await notify(r.assigned_to, 'overdue', 'Overdue task', `${r.title}. Add a reason if it is delayed.`, `/tasks/${r.id}`, `od-${r.id}-${day}`);
    if (r.created_by && r.created_by !== r.assigned_to)
      await notify(r.created_by, 'overdue_team', `${r.name} has an overdue task`, r.title, `/tasks/${r.id}`, `odm-${r.id}-${day}`);
    bump('overdue');
  }
  // 4. Meetings/events in the next 24-48h: organisers + managers of that village, and WhatsApp to invited contacts.
  const events = await q(
    `select e.id, e.title, e.starts_at, e.location, e.village_id, e.created_by from events e
      where (e.starts_at at time zone $1)::date = ($2::date + 1)`, [tz, day]);
  for (const e of events) {
    const when = new Date(e.starts_at).toLocaleString('en-IN', { timeZone: tz, dateStyle: 'medium', timeStyle: 'short' });
    const managers = await q(`select m.id from users m where m.active and m.role <> 'employee' and ${e.village_id ? scopeOf(String(e.village_id)) : `m.id = ${Number(e.created_by)}`}`);
    for (const m of managers) await notify(m.id, 'meeting', `Tomorrow: ${e.title}`, `${when}${e.location ? ' · ' + e.location : ''}`, `/events/${e.id}`, `ev-${e.id}`);
    const people = await q(`select p.contact_id, c.mobile from event_participants p join contacts c on c.id = p.contact_id where p.event_id = $1 and p.reminded_at is null and c.mobile is not null`, [e.id]);
    for (const p of people) {
      if (await sendWhatsApp(p.mobile, `${e.title}, ${when}${e.location ? ', ' + e.location : ''}`)) {
        await pool.query('update event_participants set reminded_at = now() where event_id = $1 and contact_id = $2', [e.id, p.contact_id]);
        bump('whatsapp_event');
      }
    }
    bump('meetings');
  }
  // 5. Birthdays & anniversaries today, per manager (counts inside their area).
  const md = upcomingMonthDays(1, day);
  for (const m of await q(`select m.id, m.role, m.scope_area_id from users m where m.active and m.role <> 'employee'`)) {
    const r = await one(
      `select count(*) filter (where c.birth_md = any($1::smallint[]))::int b, count(*) filter (where c.anniv_md = any($1::smallint[]))::int a
         from contacts c where c.status = 'active' and (c.birth_md = any($1::smallint[]) or c.anniv_md = any($1::smallint[]))
          and ($2::bigint is null or exists (select 1 from areas sa where sa.id = c.village_id and sa.ancestors @> array[$2::bigint]))`,
      [md, m.role === 'super_admin' ? null : m.scope_area_id]);
    if (r.b || r.a) {
      await notify(m.id, 'birthdays', `Today: ${r.b} birthday${r.b === 1 ? '' : 's'}, ${r.a} anniversar${r.a === 1 ? 'y' : 'ies'}`, 'Open the list to send wishes.', '/contacts?birthday=today', `bd-${day}`);
      bump('birthday_digest');
    }
  }
  // 6. Weekly summary to managers (Mondays).
  const dow = new Date(day + 'T00:00:00Z').getUTCDay();
  if (dow === 1) {
    for (const m of await q(`select m.id, m.role, m.scope_area_id from users m where m.active and m.role <> 'employee'`)) {
      const s = m.role === 'super_admin' ? null : m.scope_area_id;
      const r = await one(
        `select (select count(*) from contacts c where c.created_at > now() - interval '7 days' and ($1::bigint is null or exists (select 1 from areas sa where sa.id = c.village_id and sa.ancestors @> array[$1::bigint])))::int nc,
                (select count(*) from complaints c where c.created_at > now() - interval '7 days' and ($1::bigint is null or exists (select 1 from areas sa where sa.id = c.village_id and sa.ancestors @> array[$1::bigint])))::int cr,
                (select count(*) from complaints c where c.resolved_at > now() - interval '7 days' and ($1::bigint is null or exists (select 1 from areas sa where sa.id = c.village_id and sa.ancestors @> array[$1::bigint])))::int rs`, [s]);
      await notify(m.id, 'weekly', 'Weekly report', `${r.nc} new contacts · ${r.cr} complaints received · ${r.rs} resolved`, '/reports', `wk-${day}`);
      bump('weekly');
    }
  }
  // 7. Fortnightly nudge to employees (1st and 16th).
  if (day.endsWith('-01') || day.endsWith('-16')) {
    for (const u of await q(`select id from users where active and role = 'employee'`)) {
      await notify(u.id, 'fortnightly', 'Fortnightly check-in', 'See your completion rate and pending follow-ups.', '/me/performance', `fn-${day}`);
      bump('fortnightly');
    }
  }
  // WhatsApp copies of today's reminders for users with a phone number.
  const pending = await q(
    `select n.id, n.title, n.body, u.phone from notifications n join users u on u.id = n.user_id
      where n.whatsapp_sent_at is null and u.phone is not null and n.created_at > now() - interval '1 hour'
        and n.kind in ('daily_pending','follow_up','overdue','meeting','birthdays')`);
  for (const n of pending) {
    if (await sendWhatsApp(n.phone, `${n.title}${n.body ? ' – ' + n.body : ''}`)) {
      await pool.query('update notifications set whatsapp_sent_at = now() where id = $1', [n.id]);
      bump('whatsapp');
    }
  }
  return out;
}

/** Runs the daily job once per IST day, at/after 08:00. Safe across several server instances. */
export function startScheduler(log: (m: string) => void) {
  const tick = async () => {
    const hour = Number(new Intl.DateTimeFormat('en-GB', { timeZone: config.timezone, hour: '2-digit', hour12: false }).format(new Date()));
    if (hour < 8) return;
    const day = today();
    const claim = await pool.query(`insert into job_runs (name, run_on) values ('daily', $1) on conflict do nothing returning run_on`, [day]);
    if (!claim.rowCount) return;
    try {
      const r = await runDailyReminders(day);
      await pool.query(`update job_runs set result = $2 where name = 'daily' and run_on = $1`, [day, r]);
      log(`daily reminders ${JSON.stringify(r)}`);
    } catch (e) {
      await pool.query(`delete from job_runs where name = 'daily' and run_on = $1`, [day]);
      log(`daily reminders failed: ${(e as Error).message}`);
    }
  };
  const t = setInterval(() => tick().catch(() => {}), 5 * 60 * 1000);
  t.unref();
  tick().catch(() => {});
  return t;
}
