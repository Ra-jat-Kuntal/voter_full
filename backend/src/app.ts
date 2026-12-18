import Fastify from 'fastify';
import cors from '@fastify/cors';
import jwt from '@fastify/jwt';
import multipart from '@fastify/multipart';
import { config } from './config.js';
import { registerAuth } from './auth.js';
import { HttpError } from './lib/http.js';
import { runDailyReminders } from './jobs/reminders.js';
import { pool } from './db.js';
import auth from './routes/auth.js';
import users from './routes/users.js';
import areas from './routes/areas.js';
import contacts from './routes/contacts.js';
import villages from './routes/villages.js';
import complaints from './routes/complaints.js';
import tasks from './routes/tasks.js';
import calls from './routes/calls.js';
import authorities from './routes/authorities.js';
import notifications from './routes/notifications.js';
import reports from './routes/reports.js';
import uploads from './routes/uploads.js';

export async function buildApp(opts: { logger?: boolean } = {}) {
  const app = Fastify({ logger: opts.logger ?? false, bodyLimit: 5 * 1024 * 1024, trustProxy: true });
  await app.register(cors, { origin: config.corsOrigin === '*' ? true : config.corsOrigin.split(','), credentials: false });
  await app.register(jwt, { secret: config.jwtSecret });
  await app.register(multipart);
  // Accept an empty JSON body (some clients send content-type: application/json on DELETE).
  app.removeContentTypeParser('application/json');
  app.addContentTypeParser('application/json', { parseAs: 'string' }, (_req, body, done) => {
    if (body === '' || body === undefined) return done(null, undefined);
    try { done(null, JSON.parse(body as string)); } catch (e: any) { e.statusCode = 400; done(e, undefined); }
  });

  app.setErrorHandler((err: any, req, rep) => {
    if (err instanceof HttpError) return rep.code(err.status).send({ error: err.message, details: err.details });
    if (err.validation) return rep.code(400).send({ error: 'Invalid input', details: err.validation });
    if (err.statusCode && err.statusCode < 500) return rep.code(err.statusCode).send({ error: err.message });
    if (err.code === '23505') return rep.code(409).send({ error: 'That record already exists' });
    if (err.code === '23503') return rep.code(409).send({ error: 'That record is still in use or refers to something missing' });
    req.log.error(err);
    return rep.code(500).send({ error: 'Something went wrong' });
  });

  app.get('/health', { config: { public: true } }, async () => {
    await pool.query('select 1');
    return { ok: true };
  });

  // External cron trigger (Render cron job, GitHub Actions, cron-job.org…): POST with header x-cron-secret.
  app.post('/jobs/daily', { config: { public: true } }, async (req) => {
    if (!config.cronSecret || req.headers['x-cron-secret'] !== config.cronSecret) throw new HttpError(401, 'Bad cron secret');
    return runDailyReminders();
  });

  registerAuth(app);
  await app.register(async (api) => {
    for (const r of [auth, users, areas, contacts, villages, complaints, tasks, calls, authorities, notifications, reports, uploads]) await api.register(r);
  }, { prefix: '/api' });
  return app;
}
