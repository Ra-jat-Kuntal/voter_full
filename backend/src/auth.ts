import type { FastifyInstance, FastifyRequest } from 'fastify';
import { one } from './db.js';
import { HttpError, forbidden, type Where } from './lib/http.js';

export type Role = 'super_admin' | 'admin' | 'employee';
export interface AuthUser {
  id: number;
  name: string;
  role: Role;
  scope_area_id: number | null;
  can_export: boolean;
}

declare module 'fastify' {
  interface FastifyRequest { me: AuthUser }
}
declare module '@fastify/jwt' {
  interface FastifyJWT { payload: { sub: number }; user: { sub: number } }
}

export function registerAuth(app: FastifyInstance) {
  app.decorateRequest('me', null as unknown as AuthUser);
  app.addHook('onRequest', async (req) => {
    const open = req.routeOptions.config as { public?: boolean } | undefined;
    if (open?.public) return;
    try {
      await req.jwtVerify();
    } catch {
      throw new HttpError(401, 'Please sign in');
    }
    const u = await one<AuthUser & { active: boolean }>(
      'select id, name, role, scope_area_id, can_export, active from users where id = $1',
      [req.user.sub],
    );
    if (!u || !u.active) throw new HttpError(401, 'Account is disabled');
    req.me = u;
  });
}

export function requireRole(req: FastifyRequest, ...roles: Role[]) {
  if (!roles.includes(req.me.role)) throw forbidden();
}
export const isManager = (me: AuthUser) => me.role === 'super_admin' || me.role === 'admin';

/**
 * SQL condition: the area in `col` lies inside the caller's scope.
 * Super admins see everything.
 */
export function inScope(me: AuthUser, w: Where, col: string): string {
  if (me.role === 'super_admin') return 'true';
  return `exists (select 1 from areas sa where sa.id = ${col} and sa.ancestors @> array[${w.p(me.scope_area_id)}::bigint])`;
}

/** Throws unless the area is inside the caller's scope. */
export async function assertAreaInScope(me: AuthUser, areaId: number) {
  if (me.role === 'super_admin') {
    if (!(await one('select 1 from areas where id = $1', [areaId]))) throw new HttpError(404, 'Area not found');
    return;
  }
  const r = await one('select 1 from areas where id = $1 and ancestors @> array[$2::bigint]', [areaId, me.scope_area_id]);
  if (!r) throw forbidden('That area is outside your scope');
}
