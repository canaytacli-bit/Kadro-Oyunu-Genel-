// Yapay zeka hakem: Google Gemini (ücretsiz anahtar).
// Anahtar sadece burada, sunucuda durur; telefonlara hiç gitmez.
const KEY = process.env.GEMINI_API_KEY;
const MODEL = process.env.GEMINI_MODEL || 'gemini-flash-latest';
const QUICK = process.env.GEMINI_QUICK_MODEL || MODEL;

export default async function handler(req, res) {
  if (req.method !== 'POST') return res.status(405).json({ error: 'POST gerekli' });
  if (!KEY) return res.status(500).json({ error: 'Sunucuda GEMINI_API_KEY ayarlı değil.' });
  try {
    const body = typeof req.body === 'string' ? JSON.parse(req.body) : (req.body || {});
    const prompt = String(body.prompt || '');
    // Oyunun kendi istekleri dışında kullanılmasın diye basit sınırlar
    if (!prompt || prompt.length > 20000 || !/futbol/i.test(prompt)) return res.status(400).json({ error: 'Geçersiz istek' });
    const model = body.tier === 'quick' ? QUICK : MODEL;
    const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-goog-api-key': KEY },
      body: JSON.stringify({
        contents: [{ role: 'user', parts: [{ text: prompt }] }],
        generationConfig: { responseMimeType: 'application/json', temperature: 0.8 }
      })
    });
    const j = await r.json().catch(() => ({}));
    if (r.status === 429) return res.status(429).json({ error: 'rate_limited' });
    if (!r.ok) return res.status(502).json({ error: (j.error && j.error.message) || ('Gemini hatası ' + r.status) });
    const text = ((j.candidates && j.candidates[0] && j.candidates[0].content && j.candidates[0].content.parts) || []).map(p => p.text || '').join('');
    if (!text) return res.status(502).json({ error: 'Yapay zeka boş cevap verdi.' });
    res.status(200).json({ text });
  } catch (e) {
    res.status(500).json({ error: (e && e.message) || 'Hata' });
  }
}
