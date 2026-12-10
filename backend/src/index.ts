import { buildApp } from './app.js';
import { config } from './config.js';
import { migrate } from './migrate.js';
import { startScheduler } from './jobs/reminders.js';

const app = await buildApp({ logger: true });
await migrate((m) => app.log.info(m));
if (config.runScheduler) startScheduler((m) => app.log.info(m));
await app.listen({ port: config.port, host: '0.0.0.0' });
