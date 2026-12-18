import { parse as parseCsv } from 'csv-parse/sync';
import ExcelJS from 'exceljs';
import { q, tx } from '../db.js';
import type { AuthUser } from '../auth.js';
import { parseLooseDate } from './dates.js';

// Header aliases accepted in the uploaded sheet (English or Hindi).
const ALIASES: Record<string, string[]> = {
  name: ['name', 'full name', 'नाम', 'voter name'],
  father_name: ['father', 'father name', "father's name", 'father_name', 'पिता', 'पिता का नाम', 'relative name'],
  gender: ['gender', 'sex', 'लिंग'],
  dob: ['dob', 'date of birth', 'birthday', 'birth date', 'जन्म तिथि', 'जन्मदिन'],
  age: ['age', 'आयु', 'उम्र'],
  anniversary: ['anniversary', 'marriage anniversary', 'सालगिरह'],
  mobile: ['mobile', 'mobile no', 'phone', 'mobile number', 'मोबाइल'],
  address: ['address', 'पता', 'house'],
  booth_no: ['booth', 'booth no', 'booth number', 'part no', 'बूथ'],
  voter_list_no: ['voter list no', 'voter no', 'epic', 'epic no', 'voter id', 'serial no', 'वोटर लिस्ट सं.'],
  district: ['district', 'जिला', 'जनपद', 'zila'],
  tehsil: ['tehsil', 'तहसील', 'taluka'],
  village: ['village', 'गाँव', 'गांव', 'gram', 'ग्राम'],
  village_id: ['village_id', 'village id'],
  status: ['status', 'स्थिति'],
  tags: ['tags'],
};
const norm = (s: string) => s.toLowerCase().replace(/[_.]/g, ' ').replace(/\s+/g, ' ').trim();
const lookup = new Map<string, string>();
for (const [k, list] of Object.entries(ALIASES)) for (const a of list) lookup.set(norm(a), k);

async function readRows(buf: Buffer, filename: string): Promise<Record<string, unknown>[]> {
  if (/\.xlsx$/i.test(filename)) {
    const wb = new ExcelJS.Workbook();
    await wb.xlsx.load(buf as any);
    const ws = wb.worksheets[0];
    if (!ws) return [];
    const header: string[] = [];
    ws.getRow(1).eachCell({ includeEmpty: true }, (c, i) => { header[i] = String(c.text ?? ''); });
    const rows: Record<string, unknown>[] = [];
    ws.eachRow((row, n) => {
      if (n === 1) return;
      const o: Record<string, unknown> = {};
      header.forEach((h, i) => { if (h) { const v = row.getCell(i).value as any; o[h] = v?.text ?? v?.result ?? v; } });
      rows.push(o);
    });
    return rows;
  }
  return parseCsv(buf, { columns: true, skip_empty_lines: true, bom: true, trim: true, relax_column_count: true });
}

const GENDER: Record<string, string> = { m: 'M', male: 'M', पुरुष: 'M', f: 'F', female: 'F', महिला: 'F', o: 'O', other: 'O', अन्य: 'O' };
const STATUS: Record<string, string> = { active: 'active', सक्रिय: 'active', shifted: 'shifted', स्थानांतरित: 'shifted', deceased: 'deceased', dead: 'deceased', मृत: 'deceased' };

export interface ImportResult { total: number; inserted: number; updated: number; errors: { row: number; message: string }[] }

export async function importContacts(me: AuthUser, buf: Buffer, filename: string, defaultVillage?: number): Promise<ImportResult> {
  const raw = await readRows(buf, filename);
  const res: ImportResult = { total: raw.length, inserted: 0, updated: 0, errors: [] };
  if (raw.length > 400_000) { res.errors.push({ row: 0, message: 'File has more than 4 lakh rows; split it' }); return res; }

  // Villages in scope, keyed by "district|tehsil|village" (lower case), with any of the
  // three parts left blank, so a row may give the full address or only part of it.
  const scopeSql = me.role === 'super_admin' ? '' : 'and v.ancestors @> array[$1::bigint]';
  const villages = await q<{ id: number; name: string; tehsil: string; district: string }>(
    `select v.id, v.name, t.name as tehsil, d.name as district
       from areas v join areas t on t.id = v.ancestors[2] join areas d on d.id = v.ancestors[1]
      where v.level = 2 ${scopeSql}`,
    me.role === 'super_admin' ? [] : [me.scope_area_id]);
  const byPath = new Map<string, number | 'dup'>();
  const low = (s: unknown) => (s === undefined || s === null ? '' : String(s).trim().toLowerCase());
  for (const v of villages) {
    for (const d of [low(v.district), '']) for (const t of [low(v.tehsil), '']) {
      const k = `${d}|${t}|${low(v.name)}`;
      byPath.set(k, byPath.has(k) && byPath.get(k) !== v.id ? 'dup' : v.id);
    }
  }
  const allowed = new Set(villages.map((v) => v.id));

  const good = new Map<string, unknown[]>(); // keyed by voter_list_no (or row number) so in-file duplicates collapse
  raw.forEach((r, idx) => {
    const rowNo = idx + 2;
    const o: Record<string, any> = {};
    for (const [h, v] of Object.entries(r)) { const k = lookup.get(norm(h)); if (k && v !== '' && v !== null && v !== undefined) o[k] = v; }
    const fail = (m: string) => res.errors.push({ row: rowNo, message: m });
    const name = String(o.name ?? '').trim();
    if (name.length < 2) return fail('Name is missing');
    let village: number | undefined;
    if (o.village_id) village = Number(o.village_id);
    else if (o.village) {
      const where = [o.village, o.tehsil, o.district].filter((x) => x !== undefined).map((x) => String(x).trim()).join(', ');
      const hit = byPath.get(`${low(o.district)}|${low(o.tehsil)}|${low(o.village)}`);
      if (hit === 'dup') return fail(`"${where}" matches more than one village; fill in the district and tehsil columns`);
      village = hit;
      if (!village) return fail(`Village "${where}" not found in your area`);
    } else if (o.district || o.tehsil) return fail('Village is missing');
    else village = defaultVillage;
    if (!village || !allowed.has(village)) return fail('Village missing or outside your area');
    let mobile: string | null = o.mobile ? String(o.mobile).replace(/\D/g, '').replace(/^(91|0)(?=\d{10}$)/, '') : null;
    if (mobile && !/^[6-9]\d{9}$/.test(mobile)) return fail(`Mobile "${o.mobile}" is not a valid 10-digit number`);
    const dob = parseLooseDate(o.dob);
    if (o.dob && !dob) return fail(`Date of birth "${o.dob}" not understood`);
    const ann = parseLooseDate(o.anniversary);
    if (o.anniversary && !ann) return fail(`Anniversary "${o.anniversary}" not understood`);
    const age = o.age !== undefined ? Number(o.age) : null;
    if (age !== null && (!Number.isInteger(age) || age < 0 || age > 130)) return fail(`Age "${o.age}" is not valid`);
    const gender = o.gender ? GENDER[String(o.gender).trim().toLowerCase()] : null;
    if (o.gender && !gender) return fail(`Gender "${o.gender}" not understood`);
    const status = o.status ? STATUS[String(o.status).trim().toLowerCase()] : 'active';
    if (!status) return fail(`Status "${o.status}" not understood`);
    const booth = o.booth_no !== undefined ? parseInt(String(o.booth_no), 10) : null;
    const vno = o.voter_list_no ? String(o.voter_list_no).trim() : null;
    const tags = o.tags ? String(o.tags).split(/[|,]/).map((t) => t.trim()).filter(Boolean) : [];
    const key = vno ?? `#${rowNo}`;
    const prev = good.get(key);
    const row = [village, name, o.father_name ? String(o.father_name).trim() : null, gender, dob, age,
      ann, mobile, o.address ? String(o.address).trim() : null, Number.isNaN(booth) ? null : booth, vno, status, `{${tags.map((t) => JSON.stringify(t)).join(',')}}`];
    // Same voter no. twice in one file: later non-empty values win.
    good.set(key, prev ? row.map((v, i) => (v === null || v === undefined ? prev[i] : v)) : row);
  });

  const rows = [...good.values()];
  await tx(async (c) => {
    for (let i = 0; i < rows.length; i += 1000) {
      const chunk = rows.slice(i, i + 1000);
      const col = (n: number) => chunk.map((r) => r[n]);
      const r = await c.query(
        `insert into contacts (village_id, name, father_name, gender, dob, age_years, age_recorded_on, anniversary, mobile, address,
                               booth_no, voter_list_no, status, tags, created_by)
         select v, n, f, g, d::date, a, case when a is null then null else current_date end, an::date, m, ad, b, vn, s::contact_status, t::text[], $14
           from unnest($1::bigint[], $2::text[], $3::text[], $4::char(1)[], $5::text[], $6::smallint[], $7::text[], $8::text[], $9::text[],
                       $10::int[], $11::text[], $12::text[], $13::text[]) as x(v, n, f, g, d, a, an, m, ad, b, vn, s, t)
         on conflict (voter_list_no) where voter_list_no is not null do update set
           village_id = excluded.village_id, name = excluded.name, father_name = coalesce(excluded.father_name, contacts.father_name),
           gender = coalesce(excluded.gender, contacts.gender), dob = coalesce(excluded.dob, contacts.dob),
           age_years = coalesce(excluded.age_years, contacts.age_years), age_recorded_on = coalesce(excluded.age_recorded_on, contacts.age_recorded_on),
           anniversary = coalesce(excluded.anniversary, contacts.anniversary), mobile = coalesce(excluded.mobile, contacts.mobile),
           address = coalesce(excluded.address, contacts.address), booth_no = coalesce(excluded.booth_no, contacts.booth_no),
           status = excluded.status, updated_at = now()
         where $15::bigint is null
            or exists (select 1 from areas sa where sa.id = contacts.village_id and sa.ancestors @> array[$15::bigint])
         returning (xmax = 0) as inserted`,
        [col(0), col(1), col(2), col(3), col(4), col(5), col(6), col(7), col(8), col(9), col(10), col(11), col(12), me.id, me.role === 'super_admin' ? null : me.scope_area_id],
      );
      for (const row of r.rows) row.inserted ? res.inserted++ : res.updated++;
      const blocked = chunk.length - r.rows.length;
      if (blocked) res.errors.push({ row: 0, message: `${blocked} rows match voter list numbers that belong to another area and were skipped` });
    }
  });
  return res;
}
