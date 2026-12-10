import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { one, q } from '../db.js';
import { assertAreaInScope, requireRole } from '../auth.js';
import { HttpError, Where, id, idParam, parse, present } from '../lib/http.js';

const DESIGNATIONS = ['CM', 'Minister', 'MP', 'MLA', 'DM', 'ADM', 'SDM', 'SSP', 'SP', 'CO', 'CEO', 'BDO', 'Tehsildar', 'Other'] as const;
const authIn = z.object({
  designation: z.enum(DESIGNATIONS),
  name: z.string().trim().min(2).max(120),
  department: z.string().max(120).nullish(),
  area_id: id.nullish(),
  phone: z.string().max(40).nullish(),
  email: z.string().email().nullish(),
  office: z.string().max(300).nullish(),
  verified: z.boolean().default(false),
});

export default async function (app: FastifyInstance) {
  app.get('/authorities', async (req) => {
    const f = parse(z.object({ q: z.string().optional(), designation: z.enum(DESIGNATIONS).optional(), department: z.string().optional() }), req.query);
    const w = new Where();
    if (f.q) w.add(`(a.name ilike ${w.p('%' + f.q + '%')} or a.department ilike ${w.p('%' + f.q + '%')})`);
    if (f.designation) w.add(`a.designation = ${w.p(f.designation)}`);
    if (f.department) w.add(`a.department = ${w.p(f.department)}`);
    return q(`select a.*, ar.name as area,
                     (select count(*) from complaints c where c.authority_id = a.id and c.status in ('open','in_progress'))::int as open_escalations
                from authorities a left join areas ar on ar.id = a.area_id ${w.sql}
               order by array_position(array['CM','Minister','MP','MLA','DM','ADM','SDM','SSP','SP','CO','CEO','BDO','Tehsildar','Other'], a.designation), a.name`, w.params);
  });

  app.post('/authorities', async (req, rep) => {
    requireRole(req, 'super_admin', 'admin');
    const b = parse(authIn, req.body);
    if (b.area_id) await assertAreaInScope(req.me, b.area_id);
    rep.code(201);
    return one(`insert into authorities (designation, name, department, area_id, phone, email, office, verified)
                values ($1,$2,$3,$4,$5,$6,$7,$8) returning *`,
      [b.designation, b.name, b.department ?? null, b.area_id ?? null, b.phone ?? null, b.email ?? null, b.office ?? null, b.verified]);
  });

  app.patch('/authorities/:id', async (req) => {
    requireRole(req, 'super_admin', 'admin');
    const { id: aid } = parse(idParam, req.params);
    const b = present(parse(authIn.partial(), req.body), req.body);
    const keys = Object.keys(b);
    const w = new Where([aid]);
    const r = keys.length
      ? await one(`update authorities set ${keys.map((k) => `${k} = ${w.p((b as any)[k] ?? null)}`).join(', ')} where id = $1 returning *`, w.params)
      : await one('select * from authorities where id = $1', [aid]);
    if (!r) throw new HttpError(404, 'Not found');
    return r;
  });

  app.delete('/authorities/:id', async (req) => {
    requireRole(req, 'super_admin');
    const { id: aid } = parse(idParam, req.params);
    await q('update complaints set authority_id = null where authority_id = $1', [aid]);
    await q('delete from authorities where id = $1', [aid]);
    return { ok: true };
  });
}
