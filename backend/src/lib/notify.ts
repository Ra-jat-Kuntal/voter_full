import { pool } from '../db.js';

export async function notify(userId: number, kind: string, title: string, body?: string | null, link?: string | null, dedupeKey?: string) {
  await pool.query(
    `insert into notifications (user_id, kind, title, body, link, dedupe_key) values ($1,$2,$3,$4,$5,$6)
     on conflict (user_id, dedupe_key) where dedupe_key is not null do nothing`,
    [userId, kind, title, body ?? null, link ?? null, dedupeKey ?? null],
  );
}
