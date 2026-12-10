function req(name: string, fallback?: string): string {
  const v = process.env[name] ?? fallback;
  if (v === undefined || v === '') throw new Error(`Missing env var ${name}`);
  return v;
}

export const config = {
  port: Number(process.env.PORT ?? 8080),
  databaseUrl: req('DATABASE_URL', 'postgres://postgres:postgres@localhost:5432/voter_crm'),
  databaseSsl: process.env.DATABASE_SSL === 'true',
  jwtSecret: req('JWT_SECRET', process.env.NODE_ENV === 'production' ? undefined : 'dev-only-secret-change-me'),
  jwtExpiresIn: process.env.JWT_EXPIRES_IN ?? '7d',
  corsOrigin: process.env.CORS_ORIGIN ?? '*',
  cronSecret: process.env.CRON_SECRET ?? '',
  runScheduler: process.env.RUN_SCHEDULER !== 'false',
  timezone: process.env.APP_TIMEZONE ?? 'Asia/Kolkata',
  uploadDir: process.env.UPLOAD_DIR ?? 'uploads',
  publicUrl: process.env.PUBLIC_URL ?? '',
  whatsapp: {
    token: process.env.WHATSAPP_TOKEN ?? '',
    phoneNumberId: process.env.WHATSAPP_PHONE_NUMBER_ID ?? '',
    template: process.env.WHATSAPP_TEMPLATE ?? 'reminder_generic',
    templateLang: process.env.WHATSAPP_TEMPLATE_LANG ?? 'hi',
  },
};
