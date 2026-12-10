import { config } from '../config.js';

/**
 * Sends a WhatsApp template message through the Meta WhatsApp Cloud API.
 * Business-initiated messages must use a pre-approved template; ours takes one body parameter.
 * Without WHATSAPP_TOKEN this is a no-op that returns false (handy for dev).
 */
export async function sendWhatsApp(mobile10: string, text: string): Promise<boolean> {
  const { token, phoneNumberId, template, templateLang } = config.whatsapp;
  if (!token || !phoneNumberId || !/^[6-9]\d{9}$/.test(mobile10)) return false;
  const res = await fetch(`https://graph.facebook.com/v21.0/${phoneNumberId}/messages`, {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify({
      messaging_product: 'whatsapp',
      to: '91' + mobile10,
      type: 'template',
      template: { name: template, language: { code: templateLang }, components: [{ type: 'body', parameters: [{ type: 'text', text: text.slice(0, 1000) }] }] },
    }),
  });
  if (!res.ok) console.warn('whatsapp send failed', res.status, await res.text().catch(() => ''));
  return res.ok;
}
