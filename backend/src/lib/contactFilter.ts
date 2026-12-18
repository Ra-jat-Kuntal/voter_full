import { z } from 'zod';
import { inScope, type AuthUser } from '../auth.js';
import { Where } from './http.js';
import { upcomingMonthDays } from './dates.js';

const ids = z.preprocess(
  (v) => (typeof v === 'string' ? v.split(',').filter(Boolean) : v),
  z.array(z.coerce.number().int().positive()),
);
const strs = z.preprocess((v) => (typeof v === 'string' ? v.split(',').filter(Boolean) : v), z.array(z.string()));

/** Every condition is ANDed; multiple values inside one condition are ORed. Saved filters store this object. */
export const contactFilter = z.object({
  q: z.string().trim().optional(),                 // name, mobile or voter list no.
  area_id: z.coerce.number().int().positive().optional(),  // any level: district, tehsil or village
  area_ids: ids.optional(),                        // several areas at any level, ORed
  village_ids: ids.optional(),
  gender: strs.pipe(z.array(z.enum(['M', 'F', 'O']))).optional(),
  age_min: z.coerce.number().int().min(0).optional(),
  age_max: z.coerce.number().int().max(130).optional(),
  status: strs.pipe(z.array(z.enum(['active', 'shifted', 'deceased']))).optional(),
  booth_no: z.coerce.number().int().optional(),
  tags: strs.optional(),
  has_mobile: z.preprocess((v) => (v === 'true' ? true : v === 'false' ? false : v), z.boolean()).optional(),
  birthday: z.enum(['today', 'week', 'month']).optional(),
  anniversary: z.enum(['today', 'week', 'month']).optional(),
  has_open_complaint: z.preprocess((v) => (v === 'true' ? true : v === 'false' ? false : v), z.boolean()).optional(),
});
export type ContactFilter = z.infer<typeof contactFilter>;

const span = { today: 1, week: 7, month: 31 } as const;

/** Rows an employee may see: ones they added, or linked to their complaints / tasks. */
export function employeeVisible(me: AuthUser, w: Where, alias = 'c') {
  const u = w.p(me.id);
  return `(${alias}.created_by = ${u}
    or exists (select 1 from complaints x where x.contact_id = ${alias}.id and x.assigned_to = ${u})
    or exists (select 1 from tasks t where t.contact_id = ${alias}.id and t.assigned_to = ${u}))`;
}

export function buildContactWhere(me: AuthUser, f: ContactFilter, w = new Where()) {
  if (me.role !== 'super_admin') w.add(inScope(me, w, 'c.village_id'));
  if (me.role === 'employee') w.add(employeeVisible(me, w));
  if (f.q) {
    const digits = f.q.replace(/\D/g, '');
    const like = w.p('%' + f.q + '%');
    const parts = [`c.name ilike ${like}`, `c.voter_list_no ilike ${like}`, `c.father_name ilike ${like}`];
    if (digits.length >= 4) parts.push(`c.mobile like ${w.p('%' + digits + '%')}`);
    w.add(`(${parts.join(' or ')})`);
  }
  if (f.area_id) w.add(`exists (select 1 from areas fa where fa.id = c.village_id and fa.ancestors @> array[${w.p(f.area_id)}::bigint])`);
  if (f.area_ids?.length) w.add(`exists (select 1 from areas fa where fa.id = c.village_id and fa.ancestors && ${w.p(f.area_ids)}::bigint[])`);
  if (f.village_ids?.length) w.add(`c.village_id = any(${w.p(f.village_ids)}::bigint[])`);
  if (f.gender?.length) w.add(`c.gender = any(${w.p(f.gender)}::char(1)[])`);
  if (f.age_min !== undefined) w.add(`contact_age(c) >= ${w.p(f.age_min)}`);
  if (f.age_max !== undefined) w.add(`contact_age(c) <= ${w.p(f.age_max)}`);
  if (f.status?.length) w.add(`c.status = any(${w.p(f.status)}::contact_status[])`);
  if (f.booth_no !== undefined) w.add(`c.booth_no = ${w.p(f.booth_no)}`);
  if (f.tags?.length) w.add(`c.tags && ${w.p(f.tags)}::text[]`);
  if (f.has_mobile !== undefined) w.add(f.has_mobile ? 'c.mobile is not null' : 'c.mobile is null');
  if (f.birthday) w.add(`c.birth_md = any(${w.p(upcomingMonthDays(span[f.birthday]))}::smallint[])`);
  if (f.anniversary) w.add(`c.anniv_md = any(${w.p(upcomingMonthDays(span[f.anniversary]))}::smallint[])`);
  if (f.has_open_complaint !== undefined)
    w.add(`${f.has_open_complaint ? '' : 'not '}exists (select 1 from complaints oc where oc.contact_id = c.id and oc.status in ('open','in_progress'))`);
  return w;
}

/** Needs `join areas v on v.id = c.village_id`. ancestors run district, tehsil, village. */
export const CONTACT_COLS = `c.id, c.village_id, v.name as village,
  (select t.name from areas t where t.id = v.ancestors[2]) as tehsil, (select d.name from areas d where d.id = v.ancestors[1]) as district, c.name, c.father_name, c.gender, c.dob, contact_age(c) as age,
  c.anniversary, c.mobile, c.alt_mobile, c.address, c.booth_no, c.voter_list_no, c.status, c.tags, c.notes, c.created_at, c.updated_at`;
