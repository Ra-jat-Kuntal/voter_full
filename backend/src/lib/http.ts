import type { FastifyReply, FastifyRequest } from 'fastify';
import { z } from 'zod';

export class HttpError extends Error {
  constructor(public status: number, message: string, public details?: unknown) {
    super(message);
  }
}
export const notFound = (what = 'Not found') => new HttpError(404, what);
export const forbidden = (what = 'You do not have access to this') => new HttpError(403, what);
export const bad = (what: string, details?: unknown) => new HttpError(400, what, details);

export function parse<T extends z.ZodTypeAny>(schema: T, data: unknown): z.infer<T> {
  const r = schema.safeParse(data);
  if (!r.success) throw bad('Invalid input', r.error.issues.map((i) => ({ path: i.path.join('.'), message: i.message })));
  return r.data;
}

/** For PATCH: keep only keys the client actually sent (so schema defaults never overwrite stored values). */
export function present<T extends object>(parsed: T, raw: unknown): Partial<T> {
  const sent = raw && typeof raw === 'object' ? new Set(Object.keys(raw)) : new Set<string>();
  return Object.fromEntries(Object.entries(parsed).filter(([k]) => sent.has(k))) as Partial<T>;
}

export const id = z.coerce.number().int().positive();
export const idParam = z.object({ id });
export const page = z.object({
  limit: z.coerce.number().int().min(1).max(500).default(50),
  offset: z.coerce.number().int().min(0).default(0),
});
export const optDate = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Use YYYY-MM-DD').nullish();
export const optTs = z.string().datetime({ offset: true }).nullish();

export type Req = FastifyRequest;
export type Rep = FastifyReply;

/** Tiny builder for parameterised WHERE clauses. */
export class Where {
  parts: string[] = [];
  params: unknown[];
  constructor(params: unknown[] = []) { this.params = params; }
  p(v: unknown) { this.params.push(v); return `$${this.params.length}`; }
  add(sql: string) { this.parts.push(sql); return this; }
  get sql() { return this.parts.length ? 'where ' + this.parts.join(' and ') : ''; }
}
