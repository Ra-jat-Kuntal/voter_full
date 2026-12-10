import pg from 'pg';
import { config } from './config.js';

// Return bigint ids / counts as JS numbers (safe well below 2^53 for this app).
pg.types.setTypeParser(20, (v) => Number(v));
pg.types.setTypeParser(1700, (v) => Number(v));
// bigint[] (e.g. areas.ancestors) as number[]
const parseBigintArray = pg.types.getTypeParser(1016 as any);
pg.types.setTypeParser(1016 as any, (v) => (parseBigintArray(v) as unknown as string[]).map(Number));
// Keep DATE columns as 'YYYY-MM-DD' strings instead of shifting through JS Date.
pg.types.setTypeParser(1082, (v) => v);

export const pool = new pg.Pool({
  connectionString: config.databaseUrl,
  ssl: config.databaseSsl ? { rejectUnauthorized: false } : undefined,
  max: Number(process.env.DB_POOL_MAX ?? 10),
});

export async function q<T = any>(text: string, params: unknown[] = []): Promise<T[]> {
  const r = await pool.query(text, params);
  return r.rows as T[];
}

export async function one<T = any>(text: string, params: unknown[] = []): Promise<T | undefined> {
  const r = await pool.query(text, params);
  return r.rows[0] as T | undefined;
}

export async function tx<T>(fn: (c: pg.PoolClient) => Promise<T>): Promise<T> {
  const c = await pool.connect();
  try {
    await c.query('begin');
    const out = await fn(c);
    await c.query('commit');
    return out;
  } catch (e) {
    await c.query('rollback');
    throw e;
  } finally {
    c.release();
  }
}
