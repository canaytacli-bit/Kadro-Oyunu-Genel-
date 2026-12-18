// GOOGLE KİMLİK KONTROLÜ: telefondan gelen Google "kimlik kartını" (ID token) Google'ın imzasıyla doğrular.
// Ek paket gerekmez: Google'ın açık anahtarları indirilir (1 saat saklanır), imza node:crypto ile kontrol edilir.
import { createPublicKey, verify } from 'node:crypto';

// Google Cloud'da oluşturulan "Web uygulaması" OAuth istemci kimliği (herkese açık bilgi, gizli değil).
// Android uygulaması da girişte bu kimliği kullanır, böylece iki taraftan gelen kart da buraya uyar.
// Ortam değişkeni GOOGLE_CLIENT_ID verilirse o da kabul edilir.
export const GOOGLE_CLIENT_ID = '231929521174-nvgbp3qv9poqb3b67mvptq0r2sjgnod4.apps.googleusercontent.com';

let KEYS = null, KEYS_AT = 0;
async function keys() {
  if (KEYS && Date.now() - KEYS_AT < 3600e3) return KEYS;
  const r = await fetch('https://www.googleapis.com/oauth2/v3/certs');
  if (!r.ok) throw new Error('Google anahtarları alınamadı');
  const j = await r.json();
  KEYS = Object.fromEntries((j.keys || []).map(k => [k.kid, createPublicKey({ key: k, format: 'jwk' })]));
  KEYS_AT = Date.now();
  return KEYS;
}
const b64 = s => Buffer.from(String(s).replace(/-/g, '+').replace(/_/g, '/'), 'base64');

export function allowedAudiences() {
  return [GOOGLE_CLIENT_ID, ...String(process.env.GOOGLE_CLIENT_ID || '').split(',')].map(s => s.trim()).filter(Boolean);
}

// geçerliyse {sub, email, name} döner, değilse hata fırlatır
export async function verifyGoogle(idToken) {
  const parts = String(idToken || '').split('.');
  if (parts.length !== 3) throw new Error('Geçersiz Google kimliği.');
  let head, body;
  try { head = JSON.parse(b64(parts[0]).toString('utf8')); body = JSON.parse(b64(parts[1]).toString('utf8')); }
  catch (e) { throw new Error('Geçersiz Google kimliği.'); }
  if (head.alg !== 'RS256') throw new Error('Geçersiz Google kimliği.');
  let K = await keys();
  if (!K[head.kid]) { KEYS = null; K = await keys(); }
  const key = K[head.kid];
  if (!key) throw new Error('Google kimliği doğrulanamadı.');
  const ok = verify('RSA-SHA256', Buffer.from(parts[0] + '.' + parts[1]), key, b64(parts[2]));
  if (!ok) throw new Error('Google kimliği doğrulanamadı.');
  const now = Math.floor(Date.now() / 1000);
  if (!['accounts.google.com', 'https://accounts.google.com'].includes(body.iss)) throw new Error('Google kimliği doğrulanamadı.');
  const aud = allowedAudiences();
  if (!aud.length) throw new Error('Google girişi henüz kurulmadı (istemci kimliği eksik).');
  if (!aud.includes(body.aud)) throw new Error('Google kimliği bu oyun için değil.');
  if (!body.exp || body.exp < now - 60) throw new Error('Google girişinin süresi doldu, tekrar dene.');
  if (!body.sub) throw new Error('Google kimliği eksik.');
  return { sub: String(body.sub), email: body.email_verified ? String(body.email || '') : '', name: String(body.given_name || body.name || '') };
}
