import type { FastifyInstance } from 'fastify';
import { createReadStream } from 'node:fs';
import { stat } from 'node:fs/promises';
import path from 'node:path';
import { HttpError, forbidden } from '../lib/http.js';
import { isManager } from '../auth.js';
import { saveFile } from '../lib/storage.js';
import { config } from '../config.js';

const TYPES: Record<string, string> = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' };

export default async function (app: FastifyInstance) {
  // Photo upload for development works / events. Returns { url } to put in a work's photos list.
  app.post('/uploads', async (req, rep) => {
    if (!isManager(req.me)) throw forbidden();
    const file = await req.file({ limits: { fileSize: 8 * 1024 * 1024 } });
    if (!file) throw new HttpError(400, 'Attach an image');
    const ext = TYPES[file.mimetype];
    if (!ext) throw new HttpError(415, 'Only JPEG, PNG or WebP images');
    const buf = await file.toBuffer();
    if (file.file.truncated) throw new HttpError(413, 'Image is larger than 8 MB');
    rep.code(201);
    return { url: await saveFile(buf, ext, file.mimetype, 'works') };
  });

  // Local-disk fallback only (Supabase Storage serves its own public URLs).
  app.get('/files/*', { config: { public: true } }, async (req, rep) => {
    const rel = (req.params as any)['*'] as string;
    const root = path.resolve(config.uploadDir);
    const full = path.resolve(root, rel);
    if (!full.startsWith(root + path.sep)) throw new HttpError(404, 'Not found');
    try { await stat(full); } catch { throw new HttpError(404, 'Not found'); }
    const ext = path.extname(full).slice(1);
    rep.header('content-type', ext === 'png' ? 'image/png' : ext === 'webp' ? 'image/webp' : 'image/jpeg');
    rep.header('cache-control', 'public, max-age=31536000, immutable');
    return rep.send(createReadStream(full));
  });
}
