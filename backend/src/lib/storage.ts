import { mkdir, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { randomUUID } from 'node:crypto';
import { config } from '../config.js';

const SUPABASE_URL = process.env.SUPABASE_URL ?? '';
const SUPABASE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY ?? '';
const BUCKET = process.env.STORAGE_BUCKET ?? 'photos';

/** Stores a file and returns its public URL. Uses Supabase Storage when configured, else local disk. */
export async function saveFile(buf: Buffer, ext: string, mime: string, folder: string): Promise<string> {
  const name = `${folder}/${new Date().toISOString().slice(0, 7)}/${randomUUID()}.${ext}`;
  if (SUPABASE_URL && SUPABASE_KEY) {
    const res = await fetch(`${SUPABASE_URL}/storage/v1/object/${BUCKET}/${name}`, {
      method: 'POST',
      headers: { authorization: `Bearer ${SUPABASE_KEY}`, 'content-type': mime, 'x-upsert': 'false' },
      body: new Uint8Array(buf),
    });
    if (!res.ok) throw new Error(`Storage upload failed: ${res.status}`);
    return `${SUPABASE_URL}/storage/v1/object/public/${BUCKET}/${name}`;
  }
  const full = path.resolve(config.uploadDir, name);
  await mkdir(path.dirname(full), { recursive: true });
  await writeFile(full, buf);
  return `${config.publicUrl}/files/${name}`;
}
