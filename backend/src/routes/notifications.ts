import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { one, q } from '../db.js';
import { idParam, page, parse } from '../lib/http.js';

export default async function (app: FastifyInstance) {
  app.get('/notifications', async (req) => {
    const f = parse(page.extend({ unread: z.enum(['true', 'false']).optional() }), req.query);
    const rows = await q(
      `select id, kind, title, body, link, read_at, created_at from notifications where user_id = $1 ${f.unread === 'true' ? 'and read_at is null' : ''}
        order by created_at desc limit $2 offset $3`, [req.me.id, f.limit, f.offset]);
    const unread = (await one('select count(*)::int n from notifications where user_id = $1 and read_at is null', [req.me.id])).n;
    return { unread, rows };
  });
  app.post('/notifications/:id/read', async (req) => {
    const { id } = parse(idParam, req.params);
    await q('update notifications set read_at = coalesce(read_at, now()) where id = $1 and user_id = $2', [id, req.me.id]);
    return { ok: true };
  });
  app.post('/notifications/read-all', async (req) => {
    await q('update notifications set read_at = now() where user_id = $1 and read_at is null', [req.me.id]);
    return { ok: true };
  });
}
