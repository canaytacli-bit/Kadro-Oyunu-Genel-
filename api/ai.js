// Yapay zeka hakem: Google Gemini (ücretsiz anahtar).
// Anahtar sadece burada, sunucuda durur; telefonlara hiç gitmez.
const KEY = process.env.GEMINI_API_KEY;
const PREF = process.env.GEMINI_MODEL;
// Ücretsiz katmanda en çok kullanılan modeller; ilki çalışmazsa sıradakine geçilir
const MODELS = [PREF, 'gemini-flash-latest', 'gemini-2.5-flash', 'gemini-flash-lite-latest', 'gemini-2.5-flash-lite'].filter(Boolean);
let good = null; // çalıştığı görülen model

async function gemini(model, prompt, ms) {
  const ac = new AbortController(); const to = setTimeout(() => ac.abort(), ms || 25000);
  let r;
  try { r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-goog-api-key': KEY },
    body: JSON.stringify({
      contents: [{ role: 'user', parts: [{ text: prompt }] }],
      generationConfig: { responseMimeType: 'application/json', temperature: 0.8 }
    }),
    signal: ac.signal
  }); } catch (e) { clearTimeout(to); return { status: 504, text: '', error: model + ' zaman aşımı' }; }
  clearTimeout(to);
  const j = await r.json().catch(() => ({}));
  const text = ((j.candidates && j.candidates[0] && j.candidates[0].content && j.candidates[0].content.parts) || []).map(p => p.text || '').join('');
  return { status: r.status, text, error: j.error && j.error.message };
}

// İsim kontrolü: futbol bilgisi daha iyi olan model önce, hızlı "lite" model yedek
const QUICK = [process.env.GEMINI_QUICK_MODEL, 'gemini-flash-latest', 'gemini-2.5-flash', 'gemini-flash-lite-latest', 'gemini-2.5-flash-lite'].filter(Boolean);
let goodQuick = null;
async function ask(prompt, tier) {
  const quick = tier === 'quick';
  const base = quick ? QUICK : MODELS, g = quick ? goodQuick : good;
  const list = g ? [g, ...base.filter(m => m !== g)] : base;
  let last = null;
  for (const m of list) {
    const out = await gemini(m, prompt, quick ? 25000 : 50000);
    if (out.status === 200 && out.text) { if (quick) goodQuick = m; else good = m; return { ...out, model: m }; }
    last = { ...out, model: m };
    // Anahtar hatası ya da kota dolduysa başka modeli denemenin anlamı yok
    if (out.status === 401 || out.status === 403 || (out.status === 400 && /api key/i.test(out.error || ''))) break;
  }
  return last;
}

export default async function handler(req, res) {
  if (!KEY) return res.status(500).json({ error: 'Sunucuda GEMINI_API_KEY ayarlı değil.' });
  try {
    if (req.method === 'GET') { // sağlık kontrolü: /api/ai adresini tarayıcıda açınca çalışıp çalışmadığını gösterir
      const out = await ask('Bir futbol testi. Sadece şu JSON\'u döndür: {"ok":true}', 'quick');
      return res.status(200).json({ ok: !!(out && out.status === 200), model: out && out.model, status: out && out.status, error: out && out.error });
    }
    if (req.method !== 'POST') return res.status(405).json({ error: 'POST gerekli' });
    const body = typeof req.body === 'string' ? JSON.parse(req.body) : (req.body || {});
    const prompt = String(body.prompt || '');
    if (!prompt || prompt.length > 20000 || !/futbol/i.test(prompt)) return res.status(400).json({ error: 'Geçersiz istek' });
    const out = await ask(prompt, body.tier);
    if (out && out.status === 200 && out.text) return res.status(200).json({ text: out.text });
    if (out && out.status === 429) return res.status(429).json({ error: 'rate_limited' });
    return res.status(502).json({ error: (out && out.error) || ('Gemini hatası ' + (out && out.status)) });
  } catch (e) {
    res.status(500).json({ error: (e && e.message) || 'Hata' });
  }
}
