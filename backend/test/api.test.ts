// Integration tests against a real Postgres. Set DATABASE_URL to an empty throwaway database.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import type { FastifyInstance } from 'fastify';
import { pool } from '../src/db.js';
import { seed } from '../src/seed.js';
import { buildApp } from '../src/app.js';
import { runDailyReminders } from '../src/jobs/reminders.js';

let app: FastifyInstance;
const tok: Record<string, string> = {};

async function call(who: string | null, method: string, url: string, payload?: unknown) {
  const r = await app.inject({ method: method as any, url, payload: payload as any, headers: who ? { authorization: `Bearer ${tok[who]}` } : {} });
  return { status: r.statusCode, body: r.headers['content-type']?.toString().includes('json') ? r.json() : r.body };
}

before(async () => {
  await pool.query('drop schema public cascade; create schema public;');
  await seed(true, () => {});
  app = await buildApp();
  for (const [k, login, pw] of [['super', 'super@example.com', 'ChangeMe@123'], ['admin', 'admin@example.com', 'Admin@123'],
    ['mathura', 'admin.mathura@example.com', 'Admin@123'], ['rohit', 'rohit@example.com', 'Employee@123'], ['kiran', '9876500012', 'Employee@123']]) {
    const r = await call(null, 'POST', '/api/auth/login', { login, password: pw });
    assert.equal(r.status, 200, `login ${k}`);
    tok[k] = r.body.token;
  }
});
after(async () => { await app.close(); await pool.end(); });

test('auth: wrong password and missing token are rejected', async () => {
  assert.equal((await call(null, 'POST', '/api/auth/login', { login: 'admin@example.com', password: 'nope' })).status, 401);
  assert.equal((await call(null, 'GET', '/api/contacts')).status, 401);
  assert.equal((await call(null, 'GET', '/health')).status, 200);
});

test('scoping: Mathura admin sees no Bulandshahr contacts; super sees all', async () => {
  const all = (await call('super', 'GET', '/api/contacts?limit=1')).body.total;
  const bsr = (await call('admin', 'GET', '/api/contacts?limit=1')).body.total;
  const mat = (await call('mathura', 'GET', '/api/contacts?limit=1')).body.total;
  assert.ok(all > 3000);
  assert.equal(bsr + mat, all);
  const one = (await call('admin', 'GET', '/api/contacts?limit=1')).body.rows[0];
  assert.equal((await call('mathura', 'GET', `/api/contacts/${one.id}`)).status, 404);
});

test('employee only sees contacts linked to their work', async () => {
  const r = await call('rohit', 'GET', '/api/contacts?limit=500');
  assert.equal(r.status, 200);
  assert.ok(r.body.total > 0 && r.body.total < 200, `rohit total ${r.body.total}`);
  const c = await call('rohit', 'GET', '/api/complaints');
  assert.ok(c.body.rows.every((x: any) => x.assignee === 'Rohit Verma'));
  assert.equal((await call('rohit', 'GET', '/api/villages')).status, 403);
  assert.equal((await call('rohit', 'GET', '/api/contacts/export')).status, 403);
});

test('filters: gender, age, area, search, birthdays', async () => {
  const f = (await call('admin', 'GET', '/api/contacts?gender=F&age_min=30&age_max=40&limit=500')).body;
  assert.ok(f.rows.every((r: any) => r.gender === 'F' && r.age >= 30 && r.age <= 40));
  const asawar = (await call('admin', 'GET', '/api/areas/search?q=Asawar&level=2')).body[0];
  const inV = (await call('admin', 'GET', `/api/contacts?village_ids=${asawar.id}&limit=1`)).body.total;
  const byArea = (await call('admin', 'GET', `/api/contacts?area_id=${asawar.id}&limit=1`)).body.total;
  assert.equal(inV, byArea);
  const s = (await call('admin', 'GET', '/api/contacts?q=UP/1002&limit=5')).body;
  assert.ok(s.total >= 1);
  const bd = (await call('super', 'GET', '/api/contacts?birthday=today&limit=500')).body;
  assert.ok(bd.total > 0, 'seed puts some birthdays today');
  const sum = (await call('admin', 'GET', '/api/contacts/summary')).body;
  assert.equal(sum.male + sum.female, sum.total);
});

test('contacts CRUD with validation, and saved filters', async () => {
  const v = (await call('rohit', 'GET', '/api/areas/search?q=Rambagh&level=2')).body[0];
  assert.ok(v, 'rohit can pick villages in his tehsil');
  assert.equal((await call('rohit', 'POST', '/api/contacts', { village_id: v.id, name: 'X', mobile: '123' })).status, 400);
  const c = await call('rohit', 'POST', '/api/contacts', { village_id: v.id, name: 'Test Person', mobile: '9811111111', dob: '1990-05-17', gender: 'M' });
  assert.equal(c.status, 201);
  assert.equal(c.body.village, 'Rambagh');
  assert.ok(c.body.age >= 35);
  // employee can now see the contact they added
  assert.equal((await call('rohit', 'GET', `/api/contacts/${c.body.id}`)).status, 200);
  const khurja = (await call('admin', 'GET', '/api/areas/search?q=Arniya&level=2')).body[0];
  assert.equal((await call('rohit', 'POST', '/api/contacts', { village_id: khurja.id, name: 'Out Of Scope' })).status, 403);
  assert.equal((await call('rohit', 'DELETE', `/api/contacts/${c.body.id}`)).status, 403);
  const up = await call('admin', 'PATCH', `/api/contacts/${c.body.id}`, { status: 'shifted', tags: ['karyakarta'] });
  assert.equal(up.body.status, 'shifted');
  const sf = await call('admin', 'POST', '/api/filters', { name: 'Women 30-40', filter: { gender: ['F'], age_min: 30, age_max: 40 } });
  assert.equal(sf.status, 201);
  assert.equal((await call('admin', 'GET', '/api/filters')).body.length, 1);
  assert.equal((await call('admin', 'DELETE', `/api/contacts/${c.body.id}`)).status, 200);
});

test('export: CSV for admins with export permission, scoped', async () => {
  const r = await app.inject({ method: 'GET', url: '/api/contacts/export?gender=F', headers: { authorization: `Bearer ${tok.admin}` } });
  assert.equal(r.statusCode, 200);
  const lines = r.body.trim().split('\n');
  assert.match(lines[0], /name,father_name/);
  const total = (await call('admin', 'GET', '/api/contacts?gender=F&limit=1')).body.total;
  assert.equal(lines.length - 1, total);
  assert.equal((await call('mathura', 'GET', '/api/contacts/export')).status, 403); // no can_export
});

test('import: CSV with Hindi headers, errors reported per row, upsert by voter no', async () => {
  const v = (await call('admin', 'GET', '/api/areas/search?q=Kakor&level=2')).body[0];
  const csv = 'नाम,पिता का नाम,लिंग,आयु,मोबाइल,गाँव,वोटर लिस्ट सं.\n' +
    'Ram Lal,Shyam Lal,पुरुष,45,+91 98765 43210,Kakor,IMP/1\n' +
    'Sita Devi,Ram Lal,F,40,9876543211,Kakor,IMP/2\n' +
    'Bad Mobile,,M,30,12345,Kakor,IMP/3\n' +
    'Nowhere,,M,30,,Atlantis,IMP/4\n' +
    'Ram Lal Updated,,,,,Kakor,IMP/1\n';
  const boundary = '----x';
  const body = `--${boundary}\r\nContent-Disposition: form-data; name="village_id"\r\n\r\n${v.id}\r\n` +
    `--${boundary}\r\nContent-Disposition: form-data; name="file"; filename="list.csv"\r\nContent-Type: text/csv\r\n\r\n${csv}\r\n--${boundary}--\r\n`;
  const r = await app.inject({ method: 'POST', url: '/api/contacts/import', payload: body,
    headers: { authorization: `Bearer ${tok.admin}`, 'content-type': `multipart/form-data; boundary=${boundary}` } });
  assert.equal(r.statusCode, 200, r.body);
  const j = r.json();
  assert.equal(j.inserted, 2);
  assert.equal(j.errors.length, 2);
  const ram = (await call('admin', 'GET', '/api/contacts?q=IMP/1&limit=5')).body.rows[0];
  assert.equal(ram.name, 'Ram Lal Updated');
  assert.equal(ram.mobile, '9876543210');
  // A Mathura admin re-using that voter number must not hijack the Bulandshahr record
  const mv = (await call('mathura', 'GET', '/api/areas/search?level=2')).body[0];
  const body2 = `--${boundary}\r\nContent-Disposition: form-data; name="file"; filename="l.csv"\r\nContent-Type: text/csv\r\n\r\nname,village_id,voter no\nHijack,${mv.id},IMP/1\r\n--${boundary}--\r\n`;
  const r2 = await app.inject({ method: 'POST', url: '/api/contacts/import', payload: body2,
    headers: { authorization: `Bearer ${tok.mathura}`, 'content-type': `multipart/form-data; boundary=${boundary}` } });
  assert.equal(r2.json().inserted + r2.json().updated, 0);
  assert.equal((await call('admin', 'GET', '/api/contacts?q=IMP/1&limit=5')).body.rows[0].name, 'Ram Lal Updated');
});

test('areas: tree, counts, bulk add, admin cannot add districts', async () => {
  const roots = (await call('super', 'GET', '/api/areas')).body;
  assert.equal(roots.length, 75);
  const bsr = roots.find((r: any) => r.name === 'Bulandshahr');
  assert.ok(bsr.contacts > 0);
  const mine = (await call('admin', 'GET', '/api/areas')).body;
  assert.deepEqual(mine.map((a: any) => a.name), ['Bulandshahr']);
  const kids = (await call('admin', 'GET', `/api/areas?parent_id=${bsr.id}`)).body;
  assert.equal(kids.reduce((s: number, k: any) => s + k.contacts, 0), bsr.contacts);
  assert.equal((await call('admin', 'POST', '/api/areas/bulk', { names: ['New District'] })).status, 403);
  const tehsil = (await call('admin', 'GET', '/api/areas/search?q=Khurja&level=1')).body[0];
  const b = await call('admin', 'POST', '/api/areas/bulk', { parent_id: tehsil.id, names: ['Navgaon', 'Navgaon', 'Arniya', 'Tilbegampur'] });
  assert.equal(b.body.created, 2);
  assert.equal((await call('mathura', 'GET', `/api/areas/${tehsil.id}`)).status, 403);
});

test('village profile shows contacts, works, meetings, complaints', async () => {
  const v = (await call('admin', 'GET', '/api/villages?q=Asawar')).body.rows[0];
  const p = (await call('admin', 'GET', `/api/villages/${v.id}`)).body;
  assert.equal(p.name, 'Asawar');
  assert.ok(p.stats.contacts > 0);
  assert.equal(p.works.completed.length, 2);
  assert.equal(p.works.proposed.length, 2);
  assert.ok(p.meetings.length >= 4);
  assert.equal(p.profile.pradhan, 'Ramvir Singh');
});

test('complaint lifecycle: register, assign, follow up, resolve needs notes, escalate', async () => {
  const contact = (await call('admin', 'GET', '/api/contacts?q=Sita Devi&limit=1')).body.rows[0];
  const users = (await call('admin', 'GET', '/api/users?role=employee')).body;
  const rohit = users.find((u: any) => u.name === 'Rohit Verma');
  assert.ok(!users.some((u: any) => u.name === 'Sunil Rawat'));
  const c = await call('admin', 'POST', '/api/complaints', { contact_id: contact.id, title: 'Hand pump broken', category: 'Water supply', assigned_to: rohit.id });
  assert.equal(c.status, 201);
  assert.match(c.body.ref_no, /^C\d\d-\d{5}$/);
  const n = (await call('rohit', 'GET', '/api/notifications')).body;
  assert.ok(n.rows.some((x: any) => x.title.includes(c.body.ref_no)));
  assert.equal((await call('kiran', 'GET', `/api/complaints/${c.body.id}`)).status, 404);
  const fu = await call('rohit', 'POST', `/api/complaints/${c.body.id}/updates`, { body: 'Called Jal Nigam JE', next_follow_up_at: new Date(Date.now() + 864e5).toISOString() });
  assert.equal(fu.status, 201);
  assert.equal((await call('rohit', 'GET', `/api/complaints/${c.body.id}`)).body.status, 'in_progress');
  assert.equal((await call('rohit', 'PATCH', `/api/complaints/${c.body.id}`, { title: 'hack' })).status, 403);
  assert.equal((await call('rohit', 'PATCH', `/api/complaints/${c.body.id}`, { status: 'resolved' })).status, 400);
  const res = await call('rohit', 'PATCH', `/api/complaints/${c.body.id}`, { status: 'resolved', resolution_notes: 'Pump repaired' });
  assert.equal(res.body.status, 'resolved');
  const auth = (await call('admin', 'GET', '/api/authorities?designation=DM')).body[0];
  const esc = await call('admin', 'POST', `/api/complaints/${c.body.id}/escalate`, { authority_id: auth.id });
  assert.equal(esc.body.escalation_level, 1);
  const d = (await call('admin', 'GET', `/api/complaints/${c.body.id}`)).body;
  assert.deepEqual(d.updates.map((u: any) => u.kind), ['status', 'follow_up', 'status', 'escalate']);
});

test('tasks: overdue task needs a delay reason; performance report', async () => {
  const users = (await call('admin', 'GET', '/api/users?role=employee')).body;
  const kiran = users.find((u: any) => u.name === 'Kiran Tomar');
  const t = await call('admin', 'POST', '/api/tasks', { title: 'Collect documents', assigned_to: kiran.id, due_at: new Date(Date.now() - 3600e3).toISOString() });
  assert.equal(t.status, 201);
  assert.equal((await call('rohit', 'PATCH', `/api/tasks/${t.body.id}`, { status: 'done' })).status, 404);
  const late = await call('kiran', 'PATCH', `/api/tasks/${t.body.id}`, { status: 'done' });
  assert.equal(late.status, 422);
  const ok = await call('kiran', 'PATCH', `/api/tasks/${t.body.id}`, { status: 'done', delay_reason: 'Office was closed' });
  assert.equal(ok.body.status, 'done');
  const mine = (await call('kiran', 'GET', '/api/tasks?status=open')).body;
  assert.ok(mine.every((x: any) => x.assignee === 'Kiran Tomar'));
  const perf = (await call('admin', 'GET', '/api/reports/performance')).body;
  const kp = perf.rows.find((r: any) => r.name === 'Kiran Tomar');
  assert.ok(kp.assigned >= 1 && kp.completed >= 1);
  assert.equal(kp.pending, kp.assigned - kp.completed);
  assert.equal((await call('mathura', 'GET', '/api/reports/performance')).body.rows.length, 0);
});

test('calls: logging a call with a follow-up creates a task', async () => {
  const c = (await call('admin', 'GET', '/api/contacts?q=Sita Devi&limit=1')).body.rows[0];
  const r = await call('admin', 'POST', '/api/calls', { contact_id: c.id, duration_sec: 95, outcome: 'connected', follow_up_at: new Date(Date.now() + 2 * 864e5).toISOString() });
  assert.equal(r.status, 201);
  const p = (await call('admin', 'GET', `/api/contacts/${c.id}`)).body;
  assert.equal(p.calls[0].duration_sec, 95);
  const tasks = (await call('admin', 'GET', '/api/tasks?mine=true')).body;
  assert.ok(tasks.some((t: any) => t.title === 'Call back Sita Devi'));
});

test('team: admin adds employees in scope only; disabled user cannot sign in', async () => {
  const t = (await call('admin', 'GET', '/api/areas/search?q=Sikandrabad&level=1')).body[0];
  const mt = (await call('mathura', 'GET', '/api/areas/search?level=1')).body[0];
  assert.equal((await call('admin', 'POST', '/api/users', { name: 'New Admin', email: 'na@example.com', password: 'Password1', role: 'admin', scope_area_id: t.id })).status, 403);
  assert.equal((await call('admin', 'POST', '/api/users', { name: 'Far Away', email: 'fa@example.com', password: 'Password1', role: 'employee', scope_area_id: mt.id })).status, 403);
  const u = await call('admin', 'POST', '/api/users', { name: 'Vijay Kumar', phone: '9876500099', password: 'Password1', role: 'employee', scope_area_id: t.id });
  assert.equal(u.status, 201);
  assert.equal((await call(null, 'POST', '/api/auth/login', { login: '9876500099', password: 'Password1' })).status, 200);
  await call('admin', 'PATCH', `/api/users/${u.body.id}`, { active: false });
  assert.equal((await call(null, 'POST', '/api/auth/login', { login: '9876500099', password: 'Password1' })).status, 401);
});

test('dashboard and reports', async () => {
  const s = (await call('super', 'GET', '/api/dashboard')).body;
  assert.ok(s.totals.contacts > 3000 && s.by_area.length > 0 && s.activity.length > 0);
  const a = (await call('admin', 'GET', '/api/dashboard')).body;
  assert.ok(a.by_area.every((x: any) => x.level === 1));
  const e = (await call('rohit', 'GET', '/api/dashboard')).body;
  assert.equal(e.role, 'employee');
  assert.ok('overdue' in e.mine);
  const sum = (await call('admin', 'GET', '/api/reports/summary')).body;
  assert.ok(sum.complaints_received > 0);
});

test('daily reminders are idempotent', async () => {
  const r1 = await runDailyReminders();
  const n1 = (await pool.query('select count(*)::int n from notifications')).rows[0].n;
  await runDailyReminders();
  const n2 = (await pool.query('select count(*)::int n from notifications')).rows[0].n;
  assert.ok(r1.pending_digest > 0 && r1.birthday_digest > 0);
  assert.equal(n1, n2);
});

test('hierarchy: super admin builds District > Tehsil > Village and adds a voter', async () => {
  const agra = (await call('super', 'GET', '/api/areas')).body.find((a: any) => a.name === 'Agra');
  assert.equal(agra.level, 0);
  const t = await call('super', 'POST', '/api/areas/bulk', { parent_id: agra.id, names: ['Kiraoli', 'Etmadpur'] });
  assert.equal(t.status, 201);
  assert.deepEqual(t.body.areas.map((a: any) => a.level), [1, 1]);
  const tehsils = (await call('super', 'GET', `/api/areas?parent_id=${agra.id}`)).body;
  assert.deepEqual(tehsils.map((a: any) => [a.name, a.level_name]), [['Etmadpur', 'tehsil'], ['Kiraoli', 'tehsil']]);
  const kiraoli = tehsils.find((a: any) => a.name === 'Kiraoli');
  const v = await call('super', 'POST', '/api/areas/bulk', { parent_id: kiraoli.id, names: ['Achhnera', 'Magtai'] });
  assert.deepEqual(v.body.areas.map((a: any) => a.level), [2, 2]);
  const ach = v.body.areas[0];
  assert.equal((await call('super', 'POST', '/api/areas/bulk', { parent_id: ach.id, names: ['Too deep'] })).status, 400);
  assert.equal((await call('super', 'GET', `/api/areas?parent_id=${agra.id}`)).body.find((a: any) => a.name === 'Kiraoli').children, 2);
  const crumbs = (await call('super', 'GET', `/api/areas/${ach.id}`)).body.breadcrumb.map((b: any) => b.name);
  assert.deepEqual(crumbs, ['Agra', 'Kiraoli', 'Achhnera']);
  // voters live in villages only
  assert.equal((await call('super', 'POST', '/api/contacts', { village_id: kiraoli.id, name: 'Wrong Level' })).status, 400);
  const c = await call('super', 'POST', '/api/contacts', { village_id: ach.id, name: 'Shyam Babu', mobile: '9811100000' });
  assert.equal(c.status, 201);
  assert.equal((await call('super', 'GET', `/api/villages/${ach.id}`)).body.stats.contacts, 1);
  // rename and delete
  assert.equal((await call('super', 'PATCH', `/api/areas/${v.body.areas[1].id}`, { name: 'Magtai Khurd' })).body.name, 'Magtai Khurd');
  assert.equal((await call('super', 'DELETE', `/api/areas/${ach.id}`)).status, 409); // has a contact
  assert.equal((await call('super', 'DELETE', `/api/areas/${v.body.areas[1].id}`)).status, 200);
});

test('delayed tasks: manager asks for a reason, employee answers', async () => {
  const users = (await call('admin', 'GET', '/api/users?role=employee')).body;
  const pooja = users.find((u: any) => u.name === 'Pooja Singh');
  const t = (await call('admin', 'POST', '/api/tasks', { title: 'Late task', assigned_to: pooja.id, due_at: new Date(Date.now() - 864e5).toISOString() })).body;
  assert.ok((await call('admin', 'GET', '/api/reports/delayed')).body.some((x: any) => x.id === t.id));
  assert.equal((await call('admin', 'POST', `/api/tasks/${t.id}/ask-reason`)).status, 200);
  const tok = (await call(null, 'POST', '/api/auth/login', { login: 'pooja@example.com', password: 'Employee@123' })).body.token;
  const r = await app.inject({ method: 'POST', url: `/api/tasks/${t.id}/reason`, payload: { reason: 'Waiting for the Lekhpal' }, headers: { authorization: `Bearer ${tok}` } });
  assert.equal(r.json().delay_reason, 'Waiting for the Lekhpal');
  const n = (await call('admin', 'GET', '/api/notifications')).body.rows;
  assert.ok(n.some((x: any) => x.kind === 'delay_reason_given'));
});

test('follow-ups due filter and meeting notify', async () => {
  const fu = (await call('rohit', 'GET', '/api/complaints?followup_due=true')).body;
  assert.ok(fu.rows.every((x: any) => x.status === 'open' || x.status === 'in_progress'));
  const ev = (await call('admin', 'GET', '/api/events')).body[0];
  const r = await call('admin', 'POST', `/api/events/${ev.id}/notify`);
  assert.equal(r.status, 200);
  assert.equal(r.body.whatsapp_configured, false);
});

test('same-name villages: import needs district and tehsil; export and filters carry the full address', async () => {
  const etah = (await call('super', 'GET', '/api/areas')).body.find((a: any) => a.name === 'Etah');
  const tehsils = (await call('super', 'POST', '/api/areas/bulk', { parent_id: etah.id, names: ['Aliganj', 'Jalesar'] })).body.areas;
  const [ali, jal] = tehsils;
  const v1 = (await call('super', 'POST', '/api/areas/bulk', { parent_id: ali.id, names: ['Rampur'] })).body.areas[0];
  const v2 = (await call('super', 'POST', '/api/areas/bulk', { parent_id: jal.id, names: ['Rampur'] })).body.areas[0];
  // search lists every district, not only the first 50
  assert.equal((await call('super', 'GET', '/api/areas/search?level=0')).body.length, 75);

  const boundary = '----y';
  const up = (csv: string) => app.inject({ method: 'POST', url: '/api/contacts/import',
    payload: `--${boundary}\r\nContent-Disposition: form-data; name="file"; filename="l.csv"\r\nContent-Type: text/csv\r\n\r\n${csv}\r\n--${boundary}--\r\n`,
    headers: { authorization: `Bearer ${tok.super}`, 'content-type': `multipart/form-data; boundary=${boundary}` } });
  const one = async (vno: string) => (await call('super', 'GET', `/api/contacts?q=${vno}&limit=1`)).body.rows[0];
  const r = (await up('name,district,tehsil,village,voter no\n' +
    'Only Village,,,Rampur,RP/1\n' +           // two Rampurs: refused
    'Aliganj Voter,Etah,Aliganj,Rampur,RP/2\n' +
    'Jalesar Voter,etah,JALESAR,rampur,RP/3\n' + // case does not matter
    'Tehsil Only,,Jalesar,Rampur,RP/4\n' +      // tehsil alone is enough here
    'New Places,Etah,Kasganj,Rampur,RP/5\n' +   // tehsil and village not there yet: created
    'Same New,ETAH,kasganj,RAMPUR,RP/6\n' +     // same new village again: created once
    'Typo District,Etaah,Aliganj,Rampur,RP/7\n')).json();
  assert.equal(r.inserted, 5);
  assert.equal(r.areas_created, 2);
  assert.deepEqual(r.errors.map((e: any) => e.row), [2, 8]);
  assert.match(r.errors[1].message, /District "Etaah" not found/);
  const kas = (await one('RP/6'));
  assert.deepEqual([kas.district, kas.tehsil, kas.village], ['Etah', 'Kasganj', 'Rampur']);
  assert.equal((await one('RP/5')).village_id, kas.village_id);
  assert.match(r.errors[0].message, /more than one village/);
  assert.equal((await one('RP/2')).village_id, v1.id);
  assert.equal((await one('RP/3')).village_id, v2.id);
  assert.deepEqual([(await one('RP/4')).district, (await one('RP/4')).tehsil, (await one('RP/4')).village], ['Etah', 'Jalesar', 'Rampur']);

  // several areas at once, at any level
  const both = (await call('super', 'GET', `/api/contacts?area_ids=${v1.id},${jal.id}&limit=10`)).body;
  assert.equal(both.total, 3);
  // An admin's import creates places inside their district only; a missing district column means their own.
  const upAs = (who: string, csv: string) => app.inject({ method: 'POST', url: '/api/contacts/import',
    payload: `--${boundary}\r\nContent-Disposition: form-data; name="file"; filename="l.csv"\r\nContent-Type: text/csv\r\n\r\n${csv}\r\n--${boundary}--\r\n`,
    headers: { authorization: `Bearer ${tok[who]}`, 'content-type': `multipart/form-data; boundary=${boundary}` } });
  const a = (await upAs('admin', 'name,district,tehsil,village,voter no\n' +
    'Own District,,Shikarpur,Naya Gaon,RP/10\n' +
    'Other District,Etah,Aliganj,Naya Gaon,RP/11\n')).json();
  assert.equal(a.inserted, 1);
  assert.equal(a.areas_created, 2); // Shikarpur tehsil is new in the demo data
  assert.match(a.errors[0].message, /outside your area/);
  const ng = await one('RP/10');
  assert.deepEqual([ng.district, ng.tehsil, ng.village], ['Bulandshahr', 'Shikarpur', 'Naya Gaon']);
  assert.equal((await call('super', 'GET', `/api/contacts?area_ids=${v1.id}&limit=10`)).body.total, 1);

  const ex = await app.inject({ method: 'GET', url: `/api/contacts/export?area_ids=${etah.id}`, headers: { authorization: `Bearer ${tok.super}` } });
  const lines = ex.body.replace(/^\uFEFF/, '').trim().split('\n');
  assert.match(lines[0], /,district,tehsil,village,/);
  assert.ok(lines.some((l) => l.includes(',Etah,Aliganj,Rampur,')));
  // the exported file imports back unchanged
  const again = (await up(ex.body.replace(/^\uFEFF/, ''))).json();
  assert.equal(again.errors.length, 0);
  assert.equal(again.updated, 5);
});

test('team: details and edit; deletes work when the app sends an empty JSON body', async () => {
  const t = (await call('admin', 'GET', '/api/areas/search?q=Sikandrabad&level=1')).body[0];
  const u = (await call('admin', 'POST', '/api/users', { name: 'Meena Devi', phone: '9876500077', password: 'Password1', role: 'employee', scope_area_id: t.id })).body;
  const d = (await call('admin', 'GET', `/api/users/${u.id}`)).body;
  assert.equal(d.phone, '9876500077');
  assert.match(d.scope_path, /Bulandshahr \/ Sikandrabad/);
  assert.equal(d.stats.open_tasks, 0);
  assert.equal((await call('mathura', 'GET', `/api/users/${u.id}`)).status, 403); // outside their area
  const e = await call('admin', 'PATCH', `/api/users/${u.id}`, { name: 'Meena Kumari', email: 'meena@example.com', phone: '9876500078' });
  assert.equal(e.status, 200, JSON.stringify(e.body));
  assert.deepEqual([e.body.name, e.body.email, e.body.phone], ['Meena Kumari', 'meena@example.com', '9876500078']);
  assert.equal((await call('admin', 'PATCH', `/api/users/${u.id}`, { email: null, phone: null })).status, 400); // needs one
  assert.equal((await call('admin', 'PATCH', `/api/users/${u.id}`, { phone: '9876500012' })).status, 409);    // Kiran's number
  assert.equal((await call('admin', 'PATCH', `/api/users/${u.id}`, { role: 'admin' })).status, 403);
  assert.equal((await call('super', 'PATCH', `/api/users/${u.id}`, { role: 'admin' })).body.role, 'admin');
  assert.equal((await call(null, 'POST', '/api/auth/login', { login: 'meena@example.com', password: 'Password1' })).status, 200);

  // The app sends content-type: application/json with no body on DELETE.
  const del = (url: string) => app.inject({ method: 'DELETE', url, headers: { authorization: `Bearer ${tok.super}`, 'content-type': 'application/json' } });
  const v = (await call('super', 'GET', '/api/areas/search?q=Kakor&level=2')).body[0];
  const c = (await call('super', 'POST', '/api/contacts', { village_id: v.id, name: 'To Delete' })).body;
  assert.equal((await del(`/api/contacts/${c.id}`)).statusCode, 200);
  const etah = (await call('super', 'GET', '/api/areas')).body.find((a: any) => a.name === 'Etah');
  const spare = (await call('super', 'POST', '/api/areas/bulk', { parent_id: etah.id, names: ['Spare Tehsil'] })).body.areas[0];
  assert.equal((await del(`/api/areas/${spare.id}`)).statusCode, 200);
});
