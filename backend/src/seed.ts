/**
 * npm run seed               -> UP districts + super admin (from SEED_ADMIN_EMAIL / SEED_ADMIN_PASSWORD)
 * npm run seed -- --demo     -> also demo admins, employees, villages, ~3,000 contacts, complaints, tasks, events, works
 */
import bcrypt from 'bcryptjs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { pool, one, q } from './db.js';
import { migrate } from './migrate.js';

const DISTRICTS = 'Agra,Aligarh,Ambedkar Nagar,Amethi,Amroha,Auraiya,Ayodhya,Azamgarh,Baghpat,Bahraich,Ballia,Balrampur,Banda,Barabanki,Bareilly,Basti,Bhadohi,Bijnor,Budaun,Bulandshahr,Chandauli,Chitrakoot,Deoria,Etah,Etawah,Farrukhabad,Fatehpur,Firozabad,Gautam Buddha Nagar,Ghaziabad,Ghazipur,Gonda,Gorakhpur,Hamirpur,Hapur,Hardoi,Hathras,Jalaun,Jaunpur,Jhansi,Kannauj,Kanpur Dehat,Kanpur Nagar,Kasganj,Kaushambi,Kushinagar,Lakhimpur Kheri,Lalitpur,Lucknow,Maharajganj,Mahoba,Mainpuri,Mathura,Mau,Meerut,Mirzapur,Moradabad,Muzaffarnagar,Pilibhit,Pratapgarh,Prayagraj,Raebareli,Rampur,Saharanpur,Sambhal,Sant Kabir Nagar,Shahjahanpur,Shamli,Shravasti,Siddharthnagar,Sitapur,Sonbhadra,Sultanpur,Unnao,Varanasi'.split(',');

// Demo tree under Bulandshahr (city > tehsil > villages).
const DEMO: Record<string, Record<string, string[]>> = {
  Bulandshahr: { Bulandshahr: ['Chandauk', 'Chanderu', 'Asawar', 'Rambagh', 'Kakor'] },
  Khurja: { Khurja: ['Arniya', 'Jhajhar', 'Pachauta'] },
  Sikandrabad: { Sikandrabad: ['Dhanaura', 'Ranchi Bangar'] },
  Anupshahr: { Anupshahr: ['Ahar', 'Jahangirabad'] },
};

async function area(parent: number | null, level: number, name: string): Promise<number> {
  const found = await one('select id from areas where coalesce(parent_id,0) = $1 and lower(name) = lower($2)', [parent ?? 0, name]);
  if (found) return found.id;
  return (await one('insert into areas (parent_id, level, name) values ($1,$2,$3) returning id', [parent, level, name])).id;
}

async function user(name: string, email: string, phone: string | null, role: string, scope: number | null, password: string, extra: object = {}) {
  const ex = await one('select id from users where email = $1', [email]);
  if (ex) return ex.id;
  return (await one(
    `insert into users (name, email, phone, password_hash, role, scope_area_id, can_export) values ($1,$2,$3,$4,$5,$6,$7) returning id`,
    [name, email, phone, await bcrypt.hash(password, 10), role, scope, (extra as any).can_export ?? false])).id;
}

export async function seed(demo: boolean, log = console.log) {
  await migrate(log);
  const ids: Record<string, number> = {};
  for (const d of DISTRICTS) ids[d] = await area(null, 0, d);
  const email = process.env.SEED_ADMIN_EMAIL ?? 'super@example.com';
  const pw = process.env.SEED_ADMIN_PASSWORD ?? 'ChangeMe@123';
  const superId = await user(process.env.SEED_ADMIN_NAME ?? 'Super Admin', email, null, 'super_admin', null, pw, { can_export: true });
  log(`super admin: ${email}`);
  if (!demo) return;

  const villages: number[] = [];
  let tehsilBulandshahr = 0, tehsilKhurja = 0;
  for (const [city, tehsils] of Object.entries(DEMO)) {
    const c = await area(ids.Bulandshahr, 1, city);
    for (const [t, vs] of Object.entries(tehsils)) {
      const tid = await area(c, 2, t);
      if (t === 'Bulandshahr') tehsilBulandshahr = tid;
      if (t === 'Khurja') tehsilKhurja = tid;
      for (const v of vs) villages.push(await area(tid, 3, v));
    }
  }
  const mathura = await area(await area(await area(ids.Mathura, 1, 'Mathura'), 2, 'Mathura'), 3, 'Vrindavan Gramin');
  villages.push(mathura);

  const admin = await user('Anil Kapoor', 'admin@example.com', '9876500001', 'admin', ids.Bulandshahr, 'Admin@123', { can_export: true });
  await user('Sunil Rawat', 'admin.mathura@example.com', null, 'admin', ids.Mathura, 'Admin@123');
  const emp1 = await user('Rohit Verma', 'rohit@example.com', '9876500011', 'employee', tehsilBulandshahr, 'Employee@123');
  const emp2 = await user('Kiran Tomar', 'kiran@example.com', '9876500012', 'employee', tehsilKhurja, 'Employee@123');
  const emp3 = await user('Pooja Singh', 'pooja@example.com', '9876500013', 'employee', tehsilBulandshahr, 'Employee@123');

  if ((await one('select count(*)::int n from contacts')).n > 0) { log('demo contacts already present'); return; }
  let s = 7;
  const rnd = (n: number) => Math.floor((s = (s * 9301 + 49297) % 233280) / 233280 * n);
  const M = ['Ramesh', 'Suresh', 'Mahesh', 'Rajesh', 'Vikram', 'Deepak', 'Arun', 'Sanjay', 'Mohit', 'Harish', 'Amit', 'Rakesh'];
  const F = ['Anita', 'Sunita', 'Pooja', 'Meena', 'Kavita', 'Seema', 'Geeta', 'Rekha', 'Priya', 'Neha'];
  const L = ['Sharma', 'Verma', 'Yadav', 'Singh', 'Gupta', 'Kushwaha', 'Chauhan', 'Baghel', 'Tomar', 'Jatav', 'Saini'];
  const today = new Date();
  const rows: unknown[][] = [];
  let vn = 100200;
  for (const v of villages) {
    const k = 150 + rnd(250);
    for (let i = 0; i < k; i++) {
      const g = rnd(2) ? 'F' : 'M';
      const l = L[rnd(L.length)];
      const first = g === 'F' ? F[rnd(F.length)] : M[rnd(M.length)];
      const age = 18 + rnd(62);
      // ~2% have a birthday today so the reminder demo shows something.
      const bd = rnd(50) === 0 ? new Date(Date.UTC(today.getUTCFullYear() - age, today.getUTCMonth(), today.getUTCDate()))
        : new Date(Date.UTC(today.getUTCFullYear() - age, rnd(12), 1 + rnd(28)));
      const married = g === 'F' ? age > 21 && rnd(3) > 0 : age > 24 && rnd(3) > 0;
      rows.push([v, `${first} ${l}`, `${M[rnd(M.length)]} ${l}`, g, rnd(3) ? bd.toISOString().slice(0, 10) : null, age,
        married ? new Date(Date.UTC(today.getUTCFullYear() - rnd(20) - 1, rnd(12), 1 + rnd(28))).toISOString().slice(0, 10) : null,
        rnd(8) ? '9' + String(100000000 + rnd(899999999)) : null, `House ${1 + rnd(200)}`, 1 + rnd(12), `UP/${vn++}`,
        rnd(20) ? 'active' : rnd(2) ? 'shifted' : 'deceased']);
    }
  }
  const col = (i: number) => rows.map((r) => r[i]);
  await pool.query(
    `insert into contacts (village_id, name, father_name, gender, dob, age_years, age_recorded_on, anniversary, mobile, address, booth_no, voter_list_no, status, created_by)
     select v, n, f, g, d::date, case when d is null then a end, case when d is null then current_date end, an::date, m, ad, b, vn, s::contact_status, $13
       from unnest($1::bigint[], $2::text[], $3::text[], $4::char(1)[], $5::text[], $6::smallint[], $7::text[], $8::text[], $9::text[], $10::int[], $11::text[], $12::text[])
         as x(v, n, f, g, d, a, an, m, ad, b, vn, s)`,
    [col(0), col(1), col(2), col(3), col(4), col(5), col(6), col(7), col(8), col(9), col(10), col(11), admin]);
  log(`demo contacts: ${rows.length}`);

  const auth = [
    ['CM', 'Chief Minister Office', 'Government of UP', null, '0522-2236181'],
    ['DM', 'District Magistrate Bulandshahr', 'District Administration', ids.Bulandshahr, '05732-280001'],
    ['SSP', 'SSP Bulandshahr', 'Police', ids.Bulandshahr, '05732-280100'],
    ['SDM', 'SDM Khurja', 'Revenue', null, '05738-262000'],
    ['CEO', 'CDO / CEO Zila Panchayat', 'Panchayati Raj', ids.Bulandshahr, '05732-280200'],
  ];
  const authIds: number[] = [];
  for (const [d, n, dep, a, ph] of auth)
    authIds.push((await one(`insert into authorities (designation, name, department, area_id, phone, verified) values ($1,$2,$3,$4,$5,true) returning id`, [d, n, dep, a, ph])).id);

  const cats = ['Water supply', 'Road', 'Electricity', 'Pension', 'Ration card', 'Police', 'Land record', 'Health'];
  const deps = ['Jal Nigam', 'PWD', 'UPPCL', 'Social Welfare', 'Food & Supply', 'Police', 'Revenue', 'Health'];
  const contacts = await q(`select c.id, c.village_id, a.ancestors from contacts c join areas a on a.id = c.village_id order by random() limit 120`);
  let k = 0;
  for (const c of contacts) {
    const ci = rnd(cats.length);
    const assignee = c.ancestors.includes(tehsilKhurja) ? emp2 : [emp1, emp3][rnd(2)];
    const status = ['open', 'open', 'in_progress', 'in_progress', 'resolved', 'closed'][rnd(6)];
    const created = new Date(Date.now() - rnd(60) * 864e5);
    const r = await one(
      `insert into complaints (contact_id, village_id, title, category, department, assigned_to, status, priority, due_date, next_follow_up_at,
                               resolution_notes, resolved_at, created_by, created_at, authority_id)
       values ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15) returning id`,
      [c.id, c.village_id, `${cats[ci]} issue`, cats[ci], deps[ci], assignee, status, 1 + rnd(3),
        new Date(created.getTime() + 15 * 864e5).toISOString().slice(0, 10),
        status === 'open' || status === 'in_progress' ? new Date(Date.now() + (rnd(10) - 4) * 864e5) : null,
        status === 'resolved' || status === 'closed' ? 'Resolved after visit by department' : null,
        status === 'resolved' || status === 'closed' ? new Date(created.getTime() + rnd(10) * 864e5) : null,
        admin, created, rnd(4) ? null : authIds[rnd(authIds.length)]]);
    await pool.query(`update complaints set ref_no = $2 where id = $1`, [r.id, `C${created.getFullYear() % 100}-${String(r.id).padStart(5, '0')}`]);
    await pool.query(`insert into complaint_updates (complaint_id, user_id, kind, body, to_status, created_at) values ($1,$2,'status','Complaint registered','open',$3)`, [r.id, admin, created]);
    if (status !== 'open') await pool.query(`insert into complaint_updates (complaint_id, user_id, kind, body, created_at) values ($1,$2,'follow_up','Spoke to the department; visit scheduled',$3)`, [r.id, assignee, new Date(created.getTime() + 2 * 864e5)]);
    if (k++ % 3 === 0)
      await pool.query(`insert into tasks (title, assigned_to, created_by, complaint_id, contact_id, village_id, due_at, status, completed_at)
                        values ($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
        [`Visit and verify ${cats[ci].toLowerCase()} complaint`, assignee, admin, r.id, c.id, c.village_id, new Date(Date.now() + (rnd(8) - 4) * 864e5),
          rnd(3) ? 'pending' : 'done', null]);
  }
  await pool.query(`update tasks set completed_at = now() - interval '1 day' where status = 'done'`);

  const asawar = await one(`select id from areas where name = 'Asawar'`);
  for (const [t, st, b] of [['CC road, main lane', 'completed', 850000], ['Hand pumps (6)', 'completed', 210000], ['Primary school boundary wall', 'ongoing', 480000], ['Drainage line', 'proposed', 1200000], ['Solar street lights', 'proposed', 300000]] as const)
    await pool.query(`insert into development_works (village_id, title, status, budget, department, created_by, start_date) values ($1,$2,$3,$4,'Gram Panchayat',$5, current_date - 90)`, [asawar.id, t, st, b, admin]);
  await pool.query(`update areas set meta = '{"population": 4200, "pradhan": "Ramvir Singh", "pincode": "203001"}' where id = $1`, [asawar.id]);

  for (const [t, days, kind] of [['Gram sabha meeting', -20, 'meeting'], ['Health camp', -5, 'event'], ['Village chaupal', 1, 'meeting'], ['Yoga day', 9, 'event']] as const) {
    const e = await one(`insert into events (village_id, kind, title, starts_at, location, created_by) values ($1,$2,$3, now() + ($4 || ' days')::interval, 'Panchayat Bhawan', $5) returning id`,
      [asawar.id, kind, t, String(days), admin]);
    await pool.query(`insert into event_participants (event_id, contact_id, attended) select $1, id, $2 and random() < 0.6 from contacts where village_id = $3 limit 40`, [e.id, days < 0, asawar.id]);
  }
  log(`demo users: admin@example.com / Admin@123, rohit@example.com / Employee@123 (super: ${email})`);
  void superId;
}

if (process.argv[1] && fileURLToPath(import.meta.url) === path.resolve(process.argv[1])) {
  seed(process.argv.includes('--demo')).then(() => pool.end()).catch((e) => { console.error(e); process.exit(1); });
}
