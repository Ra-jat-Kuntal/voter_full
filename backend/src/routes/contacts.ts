import type { FastifyInstance, FastifyRequest } from 'fastify';
import { z } from 'zod';
import { one, q } from '../db.js';
import { assertAreaInScope, isManager, type AuthUser } from '../auth.js';
import { HttpError, Where, forbidden, id, idParam, optDate, page, parse, present } from '../lib/http.js';
import { CONTACT_COLS, buildContactWhere, contactFilter } from '../lib/contactFilter.js';
import { logActivity } from '../lib/activity.js';
import { importContacts } from '../lib/importer.js';

const contactIn = z.object({
  village_id: id,
  name: z.string().trim().min(2).max(120),
  father_name: z.string().trim().max(120).nullish(),
  gender: z.enum(['M', 'F', 'O']).nullish(),
  dob: optDate,
  age_years: z.number().int().min(0).max(130).nullish(),
  anniversary: optDate,
  mobile: z.string().regex(/^[6-9]\d{9}$/, 'Mobile must be 10 digits').nullish(),
  alt_mobile: z.string().max(20).nullish(),
  address: z.string().max(500).nullish(),
  booth_no: z.number().int().min(0).nullish(),
  voter_list_no: z.string().trim().max(40).nullish(),
  status: z.enum(['active', 'shifted', 'deceased']).default('active'),
  tags: z.array(z.string().trim().min(1).max(40)).max(20).default([]),
  notes: z.string().max(2000).nullish(),
});

/** Loads a contact the caller is allowed to see, or throws. */
export async function visibleContact(me: AuthUser, contactId: number) {
  const w = buildContactWhere(me, {}, new Where());
  w.add(`c.id = ${w.p(contactId)}`);
  const c = await one(`select ${CONTACT_COLS} from contacts c join areas v on v.id = c.village_id ${w.sql}`, w.params);
  if (!c) throw new HttpError(404, 'Contact not found');
  return c;
}

function canExport(req: FastifyRequest) {
  if (!(req.me.role === 'super_admin' || (req.me.role === 'admin' && req.me.can_export))) throw forbidden('Export is not enabled for your account');
}

export default async function (app: FastifyInstance) {
  app.get('/contacts', async (req) => {
    const qs = req.query as Record<string, unknown>;
    const f = parse(contactFilter, qs);
    const p = parse(page.extend({ sort: z.enum(['name', 'recent', 'age', 'birthday']).default('name') }), qs);
    const w = buildContactWhere(req.me, f);
    const order = { name: 'c.name', recent: 'c.created_at desc', age: 'contact_age(c) nulls last', birthday: 'c.birth_md nulls last, c.name' }[p.sort];
    const total = (await one(`select count(*)::int as n from contacts c ${w.sql}`, w.params)).n;
    const rows = await q(
      `select ${CONTACT_COLS} from contacts c join areas v on v.id = c.village_id ${w.sql}
        order by ${order}, c.id limit ${w.p(p.limit)} offset ${w.p(p.offset)}`,
      w.params,
    );
    return { total, rows };
  });

  // Quick counts for filter chips (gender / age groups / status) for the current filter.
  app.get('/contacts/summary', async (req) => {
    const w = buildContactWhere(req.me, parse(contactFilter, req.query));
    return one(
      `select count(*)::int as total,
              count(*) filter (where gender = 'M')::int as male,
              count(*) filter (where gender = 'F')::int as female,
              count(*) filter (where contact_age(c) between 18 and 25)::int as age_18_25,
              count(*) filter (where contact_age(c) between 26 and 40)::int as age_26_40,
              count(*) filter (where contact_age(c) between 41 and 60)::int as age_41_60,
              count(*) filter (where contact_age(c) > 60)::int as age_60_plus,
              count(*) filter (where status = 'active')::int as active,
              count(*) filter (where status = 'shifted')::int as shifted,
              count(*) filter (where status = 'deceased')::int as deceased
         from contacts c ${w.sql}`,
      w.params,
    );
  });

  app.get('/contacts/export', async (req, rep) => {
    canExport(req);
    const f = parse(contactFilter, req.query);
    const head = ['id', 'name', 'father_name', 'gender', 'age', 'dob', 'anniversary', 'mobile', 'address', 'district', 'tehsil', 'village', 'booth_no', 'voter_list_no', 'status', 'tags'];
    const cell = (v: unknown) => {
      const s = v === null || v === undefined ? '' : Array.isArray(v) ? v.join('|') : String(v);
      const safe = /^[=+\-@\t\r]/.test(s) ? "'" + s : s; // block spreadsheet formula injection
      return /[",\n]/.test(safe) ? `"${safe.replace(/"/g, '""')}"` : safe;
    };
    rep.raw.writeHead(200, {
      'content-type': 'text/csv; charset=utf-8',
      'content-disposition': `attachment; filename="contacts-${new Date().toISOString().slice(0, 10)}.csv"`,
      'access-control-allow-origin': rep.getHeader('access-control-allow-origin') as string ?? '*',
    });
    rep.raw.write('﻿' + head.join(',') + '\n');
    let last = 0, n = 0;
    for (;;) {
      const w = buildContactWhere(req.me, f);
      w.add(`c.id > ${w.p(last)}`);
      const rows = await q(`select ${CONTACT_COLS} from contacts c join areas v on v.id = c.village_id ${w.sql} order by c.id limit 5000`, w.params);
      if (!rows.length) break;
      rep.raw.write(rows.map((r) => head.map((h) => cell(r[h])).join(',')).join('\n') + '\n');
      last = rows[rows.length - 1].id;
      n += rows.length;
    }
    rep.raw.end();
    await logActivity(req.me, `exported ${n} contacts`, 'contact', undefined, f.area_id ?? (f.area_ids?.length === 1 ? f.area_ids[0] : null), { filter: f });
    return rep;
  });

  app.post('/contacts/import', async (req) => {
    if (!isManager(req.me)) throw forbidden('Only admins can import');
    const file = await req.file({ limits: { fileSize: 50 * 1024 * 1024 } });
    if (!file) throw new HttpError(400, 'Attach a CSV or Excel file');
    const fields = Object.fromEntries(Object.entries(file.fields).map(([k, v]: [string, any]) => [k, v?.value]));
    const defaultVillage = fields.village_id ? Number(fields.village_id) : undefined;
    if (defaultVillage) await assertAreaInScope(req.me, defaultVillage);
    const buf = await file.toBuffer();
    const result = await importContacts(req.me, buf, file.filename, defaultVillage);
    await logActivity(req.me, `imported ${result.inserted + result.updated} contacts`, 'contact', undefined, defaultVillage ?? null, { file: file.filename });
    return result;
  });

  app.get('/contacts/:id', async (req) => {
    const { id: cid } = parse(idParam, req.params);
    const c = await visibleContact(req.me, cid);
    const [complaints, calls, events] = await Promise.all([
      q(`select id, ref_no, title, status, created_at, assigned_to from complaints where contact_id = $1 order by created_at desc limit 50`, [cid]),
      q(`select cl.id, cl.started_at, cl.duration_sec, cl.outcome, cl.notes, cl.direction, u.name as by
           from calls cl join users u on u.id = cl.user_id where cl.contact_id = $1 order by cl.started_at desc limit 50`, [cid]),
      q(`select e.id, e.title, e.kind, e.starts_at, p.attended from event_participants p join events e on e.id = p.event_id
          where p.contact_id = $1 order by e.starts_at desc limit 50`, [cid]),
    ]);
    const crumbs = await q(`select p.id, p.level, p.name from areas p where p.id = any(array(select unnest(ancestors) from areas where id = $1)) order by p.level`, [c.village_id]);
    return { ...c, breadcrumb: crumbs, complaints, calls, events };
  });

  app.post('/contacts', async (req, rep) => {
    const b = parse(contactIn, req.body);
    await assertAreaInScope(req.me, b.village_id);
    const v = await one('select level from areas where id = $1', [b.village_id]);
    if (v.level !== 2) throw new HttpError(400, 'Contacts belong to a village');
    if (b.voter_list_no && (await one('select 1 from contacts where voter_list_no = $1', [b.voter_list_no])))
      throw new HttpError(409, 'That voter list number already exists');
    const c = await one(
      `insert into contacts (village_id, name, father_name, gender, dob, age_years, age_recorded_on, anniversary, mobile, alt_mobile,
                             address, booth_no, voter_list_no, status, tags, notes, created_by)
       values ($1,$2,$3,$4,$5,$6::int, case when $6::int is null then null else current_date end,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16)
       returning id`,
      [b.village_id, b.name, b.father_name ?? null, b.gender ?? null, b.dob ?? null, b.age_years ?? null, b.anniversary ?? null,
        b.mobile ?? null, b.alt_mobile ?? null, b.address ?? null, b.booth_no ?? null, b.voter_list_no ?? null, b.status, b.tags,
        b.notes ?? null, req.me.id],
    );
    await logActivity(req.me, `added ${b.name}`, 'contact', c.id, b.village_id);
    rep.code(201);
    return visibleContact(req.me, c.id);
  });

  app.patch('/contacts/:id', async (req) => {
    const { id: cid } = parse(idParam, req.params);
    const cur = await visibleContact(req.me, cid);
    const b = present(parse(contactIn.partial(), req.body), req.body);
    if (b.village_id && b.village_id !== cur.village_id) {
      await assertAreaInScope(req.me, b.village_id);
      if ((await one('select level from areas where id = $1', [b.village_id])).level !== 2) throw new HttpError(400, 'Contacts belong to a village');
    }
    const cols = Object.keys(b) as (keyof typeof b)[];
    if (!cols.length) return cur;
    const w = new Where([cid]);
    const sets = cols.map((k) => `${k} = ${w.p((b as any)[k] ?? null)}`);
    if (b.age_years !== undefined) sets.push('age_recorded_on = current_date');
    try {
      await q(`update contacts set ${sets.join(', ')}, updated_at = now() where id = $1`, w.params);
    } catch (e: any) {
      if (e.code === '23505') throw new HttpError(409, 'That voter list number already exists');
      throw e;
    }
    await logActivity(req.me, `updated ${b.name ?? cur.name}`, 'contact', cid, b.village_id ?? cur.village_id);
    return visibleContact(req.me, cid);
  });

  app.delete('/contacts/:id', async (req) => {
    if (!isManager(req.me)) throw forbidden('Only admins can delete contacts');
    const { id: cid } = parse(idParam, req.params);
    const c = await visibleContact(req.me, cid);
    await q('delete from contacts where id = $1', [cid]);
    await logActivity(req.me, `deleted ${c.name} in ${c.village}`, 'contact', cid, c.village_id);
    return { ok: true };
  });

  // ---- saved filters ("lists")
  app.get('/filters', async (req) =>
    q(`select f.id, f.name, f.filter, f.shared, f.user_id, u.name as owner from saved_filters f join users u on u.id = f.user_id
        where f.user_id = $1 or (f.shared and $2) order by f.name`, [req.me.id, isManager(req.me)]));

  app.post('/filters', async (req, rep) => {
    const b = parse(z.object({ name: z.string().trim().min(1).max(80), filter: contactFilter, shared: z.boolean().default(false) }), req.body);
    rep.code(201);
    return one('insert into saved_filters (user_id, name, filter, shared) values ($1,$2,$3,$4) returning *', [req.me.id, b.name, b.filter, b.shared]);
  });

  app.delete('/filters/:id', async (req) => {
    const { id: fid } = parse(idParam, req.params);
    const r = await q('delete from saved_filters where id = $1 and user_id = $2 returning id', [fid, req.me.id]);
    if (!r.length) throw new HttpError(404, 'Filter not found');
    return { ok: true };
  });
}
