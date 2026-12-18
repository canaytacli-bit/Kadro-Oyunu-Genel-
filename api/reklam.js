// ÖDÜLLÜ REKLAM SUNUCU DOĞRULAMASI (AdMob SSV)
// Oyuncu Android uygulamasında ödüllü videoyu sonuna kadar izleyince Google (AdMob) bu adrese haber verir:
//   GET /api/reklam?ad_network=...&ad_unit=...&custom_data=...&reward_amount=...&reward_item=...&timestamp=...&transaction_id=...&signature=...&key_id=...
// İmza Google'ın açık anahtarlarıyla (verifier-keys.json) kontrol edilir. İmza doğruysa jetonları
// veritabanı (kd_ad_ssv) verir. Jetonu telefon değil sunucu verdiği için hile yapılamaz.
// custom_data = oyuncu videoyu açarken kd_ad_start'tan aldığı tek kullanımlık kod (ad_nonce).
// AdMob ayarındaki "Sunucu tarafı doğrulama" adresi: https://<Cloud Run adresi>/api/reklam
import crypto from 'node:crypto';

const KEYS_URL = 'https://www.gstatic.com/admob/reward/verifier-keys.json';
// sadece bizim ödüllü reklam birimimiz jeton verir
const AD_UNITS = new Set(['9722500123', 'ca-app-pub-7334539276966440/9722500123']);
let KEYS = null, KEYS_AT = 0;

async function keys(force) {
  if (!force && KEYS && Date.now() - KEYS_AT < 12 * 3600 * 1000) return KEYS;
  const r = await fetch(KEYS_URL);
  if (!r.ok) throw new Error('anahtarlar alınamadı ' + r.status);
  const j = await r.json(), m = {};
  for (const k of (j.keys || [])) m[String(k.keyId)] = crypto.createPublicKey(k.pem);
  KEYS = m; KEYS_AT = Date.now();
  return m;
}

// Google'ın imza kuralı: sorgu metninin "&signature=" öncesindeki kısmı, hiç değiştirilmeden imzalanır
export function splitQuery(raw) {
  const q = String(raw || '').replace(/^\?/, '');
  const i = q.indexOf('&signature=');
  if (i < 0) return null;
  const msg = q.slice(0, i);
  const p = new URLSearchParams(q.slice(i + 1));
  return { msg, sig: p.get('signature') || '', keyId: p.get('key_id') || '', params: new URLSearchParams(q) };
}

export async function verify(raw, keyGetter = keys) {
  const s = splitQuery(raw);
  if (!s || !s.sig || !s.keyId) return null;
  const sig = Buffer.from(s.sig.replace(/-/g, '+').replace(/_/g, '/'), 'base64');
  let k = (await keyGetter(false))[s.keyId];
  if (!k) k = (await keyGetter(true))[s.keyId];   // anahtarlar yenilenmiş olabilir
  if (!k) return null;
  const ok = crypto.verify('sha256', Buffer.from(s.msg, 'utf8'), { key: k, dsaEncoding: 'der' }, sig);
  return ok ? s.params : null;
}

function base(u) { u = String(u || '').trim(); try { return new URL(u.includes('://') ? u : 'https://' + u).origin; } catch (e) { return u.replace(/\/+$/, ''); } }
async function rpc(fn, args) {
  const u = base(process.env.SUPABASE_URL), k = String(process.env.SUPABASE_ANON_KEY || '').trim();
  const r = await fetch(u + '/rest/v1/rpc/' + fn, { method: 'POST', headers: { apikey: k, authorization: 'Bearer ' + k, 'content-type': 'application/json' }, body: JSON.stringify(args) });
  const t = await r.text(); let j = null; try { j = t ? JSON.parse(t) : null; } catch (e) {}
  if (!r.ok) { const e = new Error((j && j.message) || t || 'veritabanı hatası'); e.status = r.status; throw e; }
  return j;
}

export default async function handler(req, res) {
  res.setHeader('cache-control', 'no-store');
  const raw = String(req.url || '').split('?')[1] || '';
  // AdMob'daki "URL'yi doğrula" düğmesi de imzalı istek yollar; imzasız istek reddedilir
  let p;
  try { p = await verify(raw); } catch (e) { return res.status(500).json({ error: 'doğrulama yapılamadı' }); }
  if (!p) return res.status(403).json({ error: 'imza geçersiz' });
  const tx = p.get('transaction_id') || '', unit = p.get('ad_unit') || '', custom = p.get('custom_data') || '';
  // test isteği (AdMob panelindeki doğrulama) ya da başka reklam birimi: kabul et ama jeton verme
  if (!tx || !AD_UNITS.has(unit) || !custom) return res.status(200).json({ ok: true, granted: 0 });
  const secret = String(process.env.JUDGE_SECRET || '').trim();
  if (!secret) return res.status(500).json({ error: 'JUDGE_SECRET yok' });
  try {
    const r = await rpc('kd_ad_ssv', { p_secret: secret, p_tx: tx.slice(0, 200), p_nonce: custom.slice(0, 100), p_unit: unit.slice(0, 100) });
    return res.status(200).json({ ok: true, granted: (r && r.granted) || 0 });
  } catch (e) {
    // veritabanı geçici hata verdiyse Google tekrar dener (5 kez)
    return res.status(500).json({ error: 'kaydedilemedi' });
  }
}
