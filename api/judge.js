// SUNUCU HAKEMİ: iki kadro da teslim edilince maç sonucu burada hesaplanır ve veritabanına buradan yazılır.
// Telefon sonucu artık kendisi yazamaz (eski kd_save_result kapatıldı), böylece "her maçı kazandım" hilesi olmaz.
// POST /api/judge  {token, id}  ->  maçın güncel hali (kd_match_view)
// Gerekli Vercel ayarı: JUDGE_SECRET (veritabanı kurulum dosyasının en sonunda gösterilen gizli kod).
import { hakem } from '../lib/hakem.mjs';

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
  if (!secret) return res.status(500).json({ error: 'Sunucu hakemi henüz kurulmadı (JUDGE_SECRET eksik).' });
  let body = req.body || {};
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
  const token = String(body.token || '').slice(0, 200), id = String(body.id || '');
  if (!token || !/^[0-9a-f-]{36}$/i.test(id)) return res.status(400).json({ error: 'Geçersiz istek' });
  try {
    const m = await rpc('kd_judge_load', { p_secret: secret, p_token: token, p_id: id });
    if (!m || m.ready === false) return res.status(200).json({ view: m && m.view });
    const r = await hakem(m);
    const view = await rpc('kd_judge_save', { p_secret: secret, p_token: token, p_id: id, p_result: r });
    return res.status(200).json({ view });
  } catch (e) {
    return res.status(e.status && e.status < 500 ? 400 : 500).json({ error: String(e && e.message || e) });
  }
}
