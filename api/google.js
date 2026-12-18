// GOOGLE İLE GİRİŞ: telefon Google'dan aldığı kimlik kartını (credential) buraya yollar.
// Kart Google'ın imzasıyla doğrulanır; doğruysa hesaba girilir. İlk girişte kullanıcı adı seçilir.
// POST /api/google {credential, username?}
//   -> {token, user}                      (giriş tamam)
//   -> {need_username:true, suggest}      (ilk giriş: kullanıcı adı seçilmeli; aynı kartla username ile tekrar gönderilir)
// Gerekli ayar: JUDGE_SECRET (sunucu hakemiyle aynı gizli kod; veritabanı bu kodu görünce Google girişine izin verir).
import { verifyGoogle } from '../lib/gauth.mjs';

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
  if (req.method !== 'POST') return res.status(405).json({ error: 'POST gerekli' });
  const secret = String(process.env.JUDGE_SECRET || '').trim();
  if (!secret) return res.status(500).json({ error: 'Sunucu ayarı eksik (JUDGE_SECRET).' });
  let body = req.body || {};
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
  const cred = String(body.credential || '').slice(0, 5000), username = String(body.username || '').trim().slice(0, 40);
  let g;
  try { g = await verifyGoogle(cred); }
  catch (e) { return res.status(401).json({ error: String(e.message || e) }); }
  try {
    const j = await rpc('kd_google_login', { p_secret: secret, p_sub: g.sub, p_email: g.email || null, p_name: g.name || null, p_username: username || null });
    return res.status(200).json(j);
  } catch (e) {
    const m = String(e && e.message || e);
    if (e.status === 404 || /Could not find the function|PGRST202/.test(m)) return res.status(500).json({ error: 'Google girişi için veritabanı adımı bekleniyor.' });
    return res.status(e.status && e.status < 500 ? 400 : 500).json({ error: m });
  }
}
