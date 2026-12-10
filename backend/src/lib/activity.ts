import { pool } from '../db.js';
import type { AuthUser } from '../auth.js';

export async function logActivity(me: AuthUser | null, action: string, entity?: string, entityId?: number, areaId?: number | null, meta: object = {}) {
  await pool.query(
    'insert into activity_log (user_id, action, entity, entity_id, area_id, meta) values ($1,$2,$3,$4,$5,$6)',
    [me?.id ?? null, action, entity ?? null, entityId ?? null, areaId ?? null, meta],
  );
}
