import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { one, q } from '../db.js';
import { inScope } from '../auth.js';
import { Where, id, optTs, page, parse } from '../lib/http.js';
import { visibleContact } from './contacts.js';

export default async function (app: FastifyInstance) {
  // The app logs this automatically after a call placed from a contact card.
  app.post('/calls', async (req, rep) => {
    const b = parse(z.object({
      contact_id: id,
      complaint_id: id.nullish(),
      direction: z.enum(['outgoing', 'incoming']).default('outgoing'),
      started_at: optTs,
      duration_sec: z.number().int().min(0).max(86400).default(0),
      outcome: z.enum(['connected', 'no_answer', 'busy', 'switched_off', 'wrong_number', 'callback']),
      notes: z.string().max(2000).nullish(),
      follow_up_at: optTs,
    }), req.body);
    const ct = await visibleContact(req.me, b.contact_id);
    const call = await one(
      `insert into calls (contact_id, user_id, complaint_id, direction, started_at, duration_sec, outcome, notes, follow_up_at)
       values ($1,$2,$3,$4,coalesce($5, now()),$6,$7,$8,$9) returning *`,
      [b.contact_id, req.me.id, b.complaint_id ?? null, b.direction, b.started_at ?? null, b.duration_sec, b.outcome, b.notes ?? null, b.follow_up_at ?? null]);
    if (b.follow_up_at)
      await q(`insert into tasks (title, assigned_to, created_by, contact_id, complaint_id, village_id, due_at) values ($1,$2,$2,$3,$4,$5,$6)`,
        [`Call back ${ct.name}`, req.me.id, b.contact_id, b.complaint_id ?? null, ct.village_id, b.follow_up_at]);
    if (b.complaint_id && b.outcome === 'connected')
      await q(`insert into complaint_updates (complaint_id, user_id, kind, body) values ($1,$2,'follow_up',$3)`,
        [b.complaint_id, req.me.id, `Call (${Math.round(b.duration_sec / 60)} min)${b.notes ? ': ' + b.notes : ''}`]);
    rep.code(201);
    return call;
  });

  app.get('/calls', async (req) => {
    const f = parse(page.extend({ contact_id: id.optional(), user_id: id.optional() }), req.query);
    const w = new Where();
    if (req.me.role === 'employee') w.add(`cl.user_id = ${w.p(req.me.id)}`);
    else if (req.me.role === 'admin') w.add(inScope(req.me, w, 'c.village_id'));
    if (f.contact_id) w.add(`cl.contact_id = ${w.p(f.contact_id)}`);
    if (f.user_id) w.add(`cl.user_id = ${w.p(f.user_id)}`);
    return q(`select cl.*, c.name as contact_name, c.mobile, u.name as by from calls cl join contacts c on c.id = cl.contact_id join users u on u.id = cl.user_id
              ${w.sql} order by cl.started_at desc limit ${w.p(f.limit)} offset ${w.p(f.offset)}`, w.params);
  });
}
