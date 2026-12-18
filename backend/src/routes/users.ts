import type { FastifyInstance } from 'fastify';
import bcrypt from 'bcryptjs';
import { z } from 'zod';
import { one, q } from '../db.js';
import { assertAreaInScope, inScope, requireRole } from '../auth.js';
import { HttpError, Where, forbidden, id, idParam, parse } from '../lib/http.js';
import { logActivity } from '../lib/activity.js';

const userIn = z.object({
  name: z.string().trim().min(2),
  email: z.string().trim().toLowerCase().email().nullish(),
  phone: z.string().regex(/^[6-9]\d{9}$/, '10-digit mobile').nullish(),
  password: z.string().min(8),
  role: z.enum(['admin', 'employee']),
  scope_area_id: id,
  can_export: z.boolean().default(false),
});

export default async function (app: FastifyInstance) {
  // Team list: super admin sees everyone, admin sees users inside their area.
  app.get('/users', async (req) => {
    requireRole(req, 'super_admin', 'admin');
    const f = parse(z.object({ role: z.enum(['super_admin', 'admin', 'employee']).optional(), q: z.string().optional() }), req.query);
    const w = new Where();
    if (req.me.role === 'admin') w.add(`(u.role = 'employee' and ${inScope(req.me, w, 'u.scope_area_id')})`);
    if (f.role) w.add(`u.role = ${w.p(f.role)}`);
    if (f.q) w.add(`(u.name ilike ${w.p('%' + f.q + '%')} or u.email ilike ${w.p('%' + f.q + '%')})`);
    return q(
      `select u.id, u.name, u.email, u.phone, u.role, u.scope_area_id, u.can_export, u.active, u.created_at,
              a.name as scope_name, a.level as scope_level
         from users u left join areas a on a.id = u.scope_area_id ${w.sql} order by u.role, u.name`,
      w.params,
    );
  });

  app.post('/users', async (req, rep) => {
    requireRole(req, 'super_admin', 'admin');
    const b = parse(userIn, req.body);
    if (!b.email && !b.phone) throw new HttpError(400, 'Give an email or a phone number');
    if (req.me.role === 'admin' && b.role !== 'employee') throw forbidden('Admins can only add employees');
    if (req.me.role === 'admin' && b.can_export) throw forbidden('Only a super admin can grant export');
    await assertAreaInScope(req.me, b.scope_area_id);
    const dup = await one('select 1 from users where lower(email) = $1 or phone = $2', [b.email ?? '', b.phone ?? '']);
    if (dup) throw new HttpError(409, 'A user with that email or phone already exists');
    const u = await one(
      `insert into users (name, email, phone, password_hash, role, scope_area_id, can_export, created_by)
       values ($1,$2,$3,$4,$5,$6,$7,$8) returning id, name, email, phone, role, scope_area_id, can_export, active`,
      [b.name, b.email ?? null, b.phone ?? null, await bcrypt.hash(b.password, 10), b.role, b.scope_area_id, b.can_export, req.me.id],
    );
    await logActivity(req.me, `added ${b.role} ${b.name}`, 'user', u.id, b.scope_area_id);
    rep.code(201);
    return u;
  });

  // One member's full details, with their workload.
  app.get('/users/:id', async (req) => {
    requireRole(req, 'super_admin', 'admin');
    const { id: uid } = parse(idParam, req.params);
    const u = await one(
      `select u.id, u.name, u.email, u.phone, u.role, u.scope_area_id, u.can_export, u.active, u.lang, u.created_at,
              a.name as scope_name, a.level as scope_level,
              (select string_agg(p.name, ' / ' order by p.level) from areas p where p.id = any(a.ancestors)) as scope_path,
              cb.name as created_by_name
         from users u left join areas a on a.id = u.scope_area_id left join users cb on cb.id = u.created_by
        where u.id = $1`, [uid]);
    if (!u) throw new HttpError(404, 'User not found');
    if (req.me.role === 'admin' && u.id !== req.me.id) {
      if (u.role !== 'employee') throw forbidden();
      await assertAreaInScope(req.me, u.scope_area_id);
    }
    const stats = await one(
      `select (select count(*) from tasks where assigned_to = $1 and status <> 'done')::int as open_tasks,
              (select count(*) from tasks where assigned_to = $1 and status <> 'done' and due_at < now())::int as overdue_tasks,
              (select count(*) from tasks where assigned_to = $1 and status = 'done')::int as done_tasks,
              (select count(*) from complaints where assigned_to = $1 and status in ('open','in_progress'))::int as open_complaints,
              (select count(*) from calls where user_id = $1 and started_at > now() - interval '30 days')::int as calls_30d,
              (select count(*) from contacts where created_by = $1)::int as contacts_added`, [uid]);
    return { ...u, stats };
  });

  app.patch('/users/:id', async (req) => {
    requireRole(req, 'super_admin', 'admin');
    const { id: uid } = parse(idParam, req.params);
    const b = parse(z.object({
      name: z.string().trim().min(2).optional(),
      email: z.string().trim().toLowerCase().email().nullish(),
      phone: z.string().regex(/^[6-9]\d{9}$/, '10-digit mobile').nullish(),
      role: z.enum(['admin', 'employee']).optional(),
      active: z.boolean().optional(),
      can_export: z.boolean().optional(),
      scope_area_id: id.optional(),
      password: z.string().min(8).optional(),
    }), req.body);
    const raw = (req.body ?? {}) as Record<string, unknown>;
    const target = await one('select id, role, scope_area_id, name, email, phone from users where id = $1', [uid]);
    if (!target) throw new HttpError(404, 'User not found');
    if (target.id === req.me.id && b.active === false) throw new HttpError(400, 'You cannot disable yourself');
    if (req.me.role === 'admin') {
      if (target.role !== 'employee') throw forbidden();
      await assertAreaInScope(req.me, target.scope_area_id);
      if (b.can_export !== undefined) throw forbidden('Only a super admin can grant export');
      if (b.role && b.role !== 'employee') throw forbidden('Admins can only manage employees');
    }
    if (b.role && target.role === 'super_admin') throw new HttpError(400, 'The super admin role cannot be changed');
    if (b.role && target.id === req.me.id) throw new HttpError(400, 'You cannot change your own role');
    // email / phone: a key sent as null clears it; a key left out keeps it.
    const email = 'email' in raw ? b.email ?? null : target.email;
    const phone = 'phone' in raw ? b.phone ?? null : target.phone;
    if (!email && !phone) throw new HttpError(400, 'Give an email or a phone number');
    if (email !== target.email || phone !== target.phone) {
      const dup = await one('select 1 from users where id <> $1 and (lower(email) = $2 or phone = $3)', [uid, email ?? '', phone ?? '']);
      if (dup) throw new HttpError(409, 'A user with that email or phone already exists');
    }
    if (target.role === 'super_admin' && b.scope_area_id) throw new HttpError(400, 'Super admins have no area');
    if (b.scope_area_id) await assertAreaInScope(req.me, b.scope_area_id);
    const hash = b.password ? await bcrypt.hash(b.password, 10) : null;
    const u = await one(
      `update users set name = coalesce($2, name), active = coalesce($3, active), can_export = coalesce($4, can_export),
              scope_area_id = coalesce($5, scope_area_id), password_hash = coalesce($6, password_hash),
              email = $7, phone = $8, role = coalesce($9::user_role, role)
        where id = $1 returning id, name, email, phone, role, scope_area_id, can_export, active`,
      [uid, b.name ?? null, b.active ?? null, b.can_export ?? null, b.scope_area_id ?? null, hash, email, phone, b.role ?? null],
    );
    if (b.active !== undefined) await logActivity(req.me, `${b.active ? 'enabled' : 'disabled'} ${target.name}`, 'user', uid);
    else await logActivity(req.me, `updated ${u.name}`, 'user', uid);
    return u;
  });
}
