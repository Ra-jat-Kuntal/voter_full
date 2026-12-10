import type { FastifyInstance } from 'fastify';
import bcrypt from 'bcryptjs';
import { z } from 'zod';
import { one, pool } from '../db.js';
import { HttpError, parse } from '../lib/http.js';
import { config } from '../config.js';

export default async function (app: FastifyInstance) {
  app.post('/auth/login', { config: { public: true } }, async (req) => {
    const b = parse(z.object({ login: z.string().trim().min(3), password: z.string().min(1) }), req.body);
    const login = b.login.toLowerCase();
    const u = await one(
      `select u.id, u.name, u.email, u.phone, u.role, u.scope_area_id, u.can_export, u.active, u.lang, u.password_hash,
              a.name as scope_name, a.level as scope_level
         from users u left join areas a on a.id = u.scope_area_id
        where lower(u.email) = $1 or u.phone = $1`,
      [login],
    );
    if (!u || !(await bcrypt.compare(b.password, u.password_hash))) throw new HttpError(401, 'Wrong email/phone or password');
    if (!u.active) throw new HttpError(401, 'Account is disabled');
    delete u.password_hash;
    const token = app.jwt.sign({ sub: u.id }, { expiresIn: config.jwtExpiresIn });
    return { token, user: u };
  });

  app.get('/auth/me', async (req) => {
    return one(
      `select u.id, u.name, u.email, u.phone, u.role, u.scope_area_id, u.can_export, u.lang,
              a.name as scope_name, a.level as scope_level
         from users u left join areas a on a.id = u.scope_area_id where u.id = $1`,
      [req.me.id],
    );
  });

  app.patch('/auth/me', async (req) => {
    const b = parse(z.object({ lang: z.enum(['en', 'hi']).optional(), name: z.string().trim().min(2).optional() }), req.body);
    await pool.query('update users set lang = coalesce($2, lang), name = coalesce($3, name) where id = $1', [req.me.id, b.lang ?? null, b.name ?? null]);
    return { ok: true };
  });

  app.post('/auth/password', async (req) => {
    const b = parse(z.object({ current: z.string(), next: z.string().min(8, 'Use at least 8 characters') }), req.body);
    const u = await one('select password_hash from users where id = $1', [req.me.id]);
    if (!(await bcrypt.compare(b.current, u.password_hash))) throw new HttpError(400, 'Current password is wrong');
    await pool.query('update users set password_hash = $2 where id = $1', [req.me.id, await bcrypt.hash(b.next, 10)]);
    return { ok: true };
  });
}
