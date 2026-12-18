import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { one, q, tx } from '../db.js';
import { assertAreaInScope, inScope, requireRole, type AuthUser } from '../auth.js';
import { HttpError, Where, forbidden, id, idParam, parse } from '../lib/http.js';
import { logActivity } from '../lib/activity.js';

export const LEVELS = ['district', 'tehsil', 'village'] as const;

async function contactCounts(ids: number[]): Promise<Map<number, number>> {
  if (!ids.length) return new Map();
  const rows = await q<{ aid: number; n: number }>(
    `select x.aid, count(*)::int as n
       from contacts c join areas v on v.id = c.village_id, unnest(v.ancestors) as x(aid)
      where v.ancestors && $1::bigint[] and x.aid = any($1::bigint[])
      group by x.aid`,
    [ids],
  );
  return new Map(rows.map((r) => [r.aid, r.n]));
}

/** Areas a user may browse: their subtree, plus the ancestors leading to it (read-only, for breadcrumbs). */
async function canSee(me: AuthUser, areaId: number) {
  if (me.role === 'super_admin') return true;
  const a = await one('select ancestors from areas where id = $1', [areaId]);
  if (!a) return false;
  if (a.ancestors.includes(me.scope_area_id)) return true;
  const s = await one('select ancestors from areas where id = $1', [me.scope_area_id]);
  return s.ancestors.includes(areaId);
}

export default async function (app: FastifyInstance) {
  app.get('/areas', async (req) => {
    const f = parse(z.object({ parent_id: id.optional() }), req.query);
    let rows: any[];
    if (!f.parent_id) {
      rows = req.me.role === 'super_admin'
        ? await q('select id, parent_id, level, name, name_hi from areas where parent_id is null order by name')
        : await q('select id, parent_id, level, name, name_hi from areas where id = $1', [req.me.scope_area_id]);
    } else {
      if (!(await canSee(req.me, f.parent_id))) throw forbidden();
      const w = new Where([f.parent_id]);
      rows = await q(
        `select id, parent_id, level, name, name_hi from areas a where parent_id = $1 and ${inScopeOrAncestor(req.me, w)} order by name`,
        w.params,
      );
    }
    const counts = await contactCounts(rows.map((r) => r.id));
    const kids = new Map((await q<{ id: number; n: number }>(
      'select parent_id as id, count(*)::int as n from areas where parent_id = any($1::bigint[]) group by parent_id', [rows.map((r) => r.id)])).map((r) => [r.id, r.n]));
    return rows.map((r) => ({ ...r, level_name: LEVELS[r.level], contacts: counts.get(r.id) ?? 0, children: kids.get(r.id) ?? 0 }));
  });

  // Picker search, e.g. villages in my scope.
  app.get('/areas/search', async (req) => {
    const f = parse(z.object({ q: z.string().default(''), level: z.coerce.number().int().min(0).max(2).optional() }), req.query);
    const w = new Where();
    w.add(inScope(req.me, w, 'a.id'));
    if (f.q) w.add(`a.name ilike ${w.p('%' + f.q + '%')}`);
    if (f.level !== undefined) w.add(`a.level = ${w.p(f.level)}`);
    return q(
      `select a.id, a.level, a.name, a.name_hi,
              (select string_agg(p.name, ' / ' order by p.level) from areas p where p.id = any(a.ancestors) and p.id <> a.id) as path
         from areas a ${w.sql} order by a.level, a.name limit 300`,
      w.params,
    );
  });

  app.get('/areas/:id', async (req) => {
    const { id: aid } = parse(idParam, req.params);
    if (!(await canSee(req.me, aid))) throw forbidden();
    const a = await one('select id, parent_id, level, name, name_hi, meta, ancestors from areas where id = $1', [aid]);
    if (!a) throw new HttpError(404, 'Area not found');
    const crumbs = await q('select id, level, name, name_hi from areas where id = any($1) order by level', [a.ancestors]);
    const counts = await contactCounts([aid]);
    return { ...a, level_name: LEVELS[a.level], breadcrumb: crumbs, contacts: counts.get(aid) ?? 0 };
  });

  // Add many children at once (one name per line in the app). Duplicates are skipped.
  app.post('/areas/bulk', async (req, rep) => {
    requireRole(req, 'super_admin', 'admin');
    const b = parse(z.object({ parent_id: id.nullish(), names: z.array(z.string().trim().min(1).max(120)).min(1).max(5000) }), req.body);
    let level = 0;
    if (b.parent_id) {
      await assertAreaInScope(req.me, b.parent_id);
      const p = await one('select level from areas where id = $1', [b.parent_id]);
      if (p.level >= 2) throw new HttpError(400, 'Villages cannot contain other areas');
      level = p.level + 1;
    } else if (req.me.role !== 'super_admin') throw forbidden('Only a super admin can add districts');
    const created = await tx(async (c) => {
      const out: any[] = [];
      const seen = new Set<string>();
      for (const n of b.names) {
        if (seen.has(n.toLowerCase())) continue;
        seen.add(n.toLowerCase());
        const r = await c.query(
          `insert into areas (parent_id, level, name) values ($1,$2,$3) on conflict do nothing returning id, name, level`,
          [b.parent_id ?? null, level, n],
        );
        if (r.rows[0]) out.push(r.rows[0]);
      }
      return out;
    });
    await logActivity(req.me, `added ${created.length} ${LEVELS[level]} entries`, 'area', b.parent_id ?? undefined, b.parent_id);
    rep.code(201);
    return { created: created.length, skipped: b.names.length - created.length, areas: created };
  });

  app.patch('/areas/:id', async (req) => {
    requireRole(req, 'super_admin', 'admin');
    const { id: aid } = parse(idParam, req.params);
    await assertAreaInScope(req.me, aid);
    const b = parse(z.object({
      name: z.string().trim().min(1).optional(),
      name_hi: z.string().trim().nullish(),
      meta: z.record(z.string(), z.unknown()).optional(),
    }), req.body);
    return one(
      `update areas set name = coalesce($2, name), name_hi = coalesce($3, name_hi), meta = meta || coalesce($4, '{}'::jsonb)
        where id = $1 returning id, parent_id, level, name, name_hi, meta`,
      [aid, b.name ?? null, b.name_hi ?? null, b.meta ? JSON.stringify(b.meta) : null],
    );
  });

  app.delete('/areas/:id', async (req) => {
    requireRole(req, 'super_admin', 'admin');
    const { id: aid } = parse(idParam, req.params);
    await assertAreaInScope(req.me, aid);
    if (req.me.role !== 'super_admin' && aid === req.me.scope_area_id) throw forbidden('You cannot delete your own area');
    const used = await one(
      `select (select count(*) from areas where parent_id = $1)::int as kids,
              (select count(*) from contacts where village_id = $1)::int as contacts`,
      [aid],
    );
    if (used.kids || used.contacts) throw new HttpError(409, 'Area still has sub-areas or contacts');
    await q('delete from areas where id = $1', [aid]);
    return { ok: true };
  });
}

function inScopeOrAncestor(me: AuthUser, w: Where) {
  if (me.role === 'super_admin') return 'true';
  const s = w.p(me.scope_area_id);
  return `(a.ancestors @> array[${s}::bigint] or a.id in (select unnest(ancestors) from areas where id = ${s}))`;
}
