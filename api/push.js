// MAÇ BİLDİRİMİ: oyuncu davet gönderdiğinde ya da kadrosunu teslim ettiğinde telefon buraya haber verir.
// Sunucu maçın diğer oyuncusunun telefonlarına bildirim yollar (uygulama kapalı olsa bile).
// Kimin kime ne zaman bildirim alacağına veritabanı karar verir (kd_push_load): sadece maçın oyuncusu isteyebilir,
// aynı maç için aynı bildirim bir kez gider. POST /api/push {token, id}
import { sendPush } from '../lib/fcm.mjs';

function base(u) { u = String(u || '').trim(); try { return new URL(u.includes('://') ? u : 'https://' + u).origin; } catch (e) { return u.replace(/\/+$/, ''); } }
async function rpc(fn, args) {
  const u = base(process.env.SUPABASE_URL), k = String(process.env.SUPABASE_ANON_KEY || '').trim();
  const r = await fetch(u + '/rest/v1/rpc/' + fn, { method: 'POST', headers: { apikey: k, authorization: 'Bearer ' + k, 'content-type': 'application/json' }, body: JSON.stringify(args) });
  const t = await r.text(); let j = null; try { j = t ? JSON.parse(t) : null; } catch (e) {}
  if (!r.ok) { const e = new Error((j && j.message) || t || 'veritabanı hatası'); e.status = r.status; throw e; }
  return j;
}
const TXT = {
  tr: { invite: ['Yeni maç daveti ⚽', '{0} seni maça davet etti. Kadronu kur!'], turn: ['Sıra sende ⚽', '{0} kadrosunu kurdu. Şimdi sıra sende!'], result: ['Maç sonucu hazır 🏁', '{0} ile maçının sonucu belli oldu. İzlemek için dokun.'] },
  en: { invite: ['New match invite ⚽', '{0} invited you to a match. Build your lineup!'], turn: ['Your turn ⚽', '{0} has built their lineup. Your turn now!'], result: ['Match result ready 🏁', 'Your match with {0} is decided. Tap to watch.'] }
};

export default async function handler(req, res) {
  res.setHeader('cache-control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ error: 'POST gerekli' });
  const secret = String(process.env.JUDGE_SECRET || '').trim();
  if (!secret) return res.status(200).json({ sent: 0 });
  let body = req.body || {};
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
  const token = String(body.token || '').slice(0, 200), id = String(body.id || '');
  if (!token || !/^[0-9a-f-]{36}$/i.test(id)) return res.status(400).json({ error: 'Geçersiz istek' });
  try {
    const p = await rpc('kd_push_load', { p_secret: secret, p_token: token, p_id: id });
    if (!p || !p.kind || !p.devices || !p.devices.length) return res.status(200).json({ sent: 0 });
    const L = TXT[p.lang === 'en' ? 'en' : 'tr'][p.kind] || TXT.tr.invite;
    const title = L[0], text = L[1].replace('{0}', p.from || '');
    let sent = 0;
    for (const d of p.devices) {
      const r = await sendPush(d, title, text, { match: id, kind: p.kind });
      if (r === 'ok') sent++;
      else if (r === 'gone') { try { await rpc('kd_push_drop', { p_secret: secret, p_fcm: d }); } catch (e) {} }
    }
    return res.status(200).json({ sent });
  } catch (e) {
    return res.status(200).json({ sent: 0, error: String(e && e.message || e) });
  }
}
