// Yapay zeka hakem: Google Gemini (ücretsiz anahtar).
// Anahtar sadece burada, sunucuda durur; telefonlara hiç gitmez.
const KEY = process.env.GEMINI_API_KEY;
const BASE = 'https://generativelanguage.googleapis.com/v1beta';
const DEADLINE = 55000; // Vercel 60 sn'de keser; ondan önce bitir

// Google modelleri sık değiştiriyor. Bu yüzden anahtarın kullanabildiği modeller
// Google'dan sorulur ve en uygunları seçilir. Liste 30 dakikada bir yenilenir.
let cache = { at: 0, list: null };
async function available() {
  if (cache.list && Date.now() - cache.at < 30 * 60 * 1000) return cache.list;
  try {
    const r = await fetch(`${BASE}/models?pageSize=200`, { headers: { 'x-goog-api-key': KEY } });
    const j = await r.json();
    const names = (j.models || [])
      .filter(m => (m.supportedGenerationMethods || []).includes('generateContent'))
      .map(m => String(m.name || '').replace(/^models\//, ''))
      .filter(n => /^gemini-/.test(n) && /flash/.test(n) && !/(image|tts|audio|live|embedding|exp|preview|thinking)/.test(n));
    if (names.length) cache = { at: Date.now(), list: names };
  } catch (e) {}
  return cache.list || [];
}
const ver = n => { const m = n.match(/gemini-(\d+(?:\.\d+)?)/); return m ? parseFloat(m[1]) : 0; };
async function modelOrder(quick) {
  const av = await available();
  const lite = av.filter(n => /lite/.test(n)).sort((a, b) => ver(b) - ver(a));
  const full = av.filter(n => !/lite/.test(n)).sort((a, b) => ver(b) - ver(a));
  const alias = ['gemini-flash-latest', 'gemini-flash-lite-latest'];
  const pref = [quick ? process.env.GEMINI_QUICK_MODEL : process.env.GEMINI_MODEL];
  const F = ['gemini-flash-latest', ...full.filter(n => !alias.includes(n))];
  const L = ['gemini-flash-lite-latest', ...lite.filter(n => !alias.includes(n))];
  // isim kontrolü çok sık yapılır: ücretsiz kotası geniş "flash-lite" önce; hakem kararı: "flash" önce
  // her gruptan birkaç model, böylece biri kota dolunca diğerine geçilir
  const order = quick ? [...pref, ...L.slice(0, 3), ...F.slice(0, 3)] : [...pref, L[0], F[0], ...L.slice(1, 3), ...F.slice(1, 3)]; // hakem de ucuz ve hızlı lite ile başlar (kota geniş, ~5 sn); takılırsa flash
  const out = [];
  for (const m of order) if (m && !out.includes(m) && (!av.length || av.includes(m) || alias.includes(m) || pref.includes(m))) out.push(m);
  // kotası dolmuş modelleri bir süre atla
  const now = Date.now(), ok = out.filter(m => !(cool[m] > now));
  return ok.length ? ok : out;
}

async function gemini(model, prompt, ms, search) {
  // daha hızlı cevap için düşünmeyi azalt; model bunu desteklemezse ayarsız tekrar dene
  const t0 = Date.now();
  if (search && !(noSearchUntil > Date.now())) {
    // internette arama (Google Search) ile doğrulama; ücretsiz kotada yoksa/desteklenmezse aramasız dene
    const o = await gemini1(model, prompt, ms, !noThink.has(model), true);
    if (o.status === 200) return o;
    if (o.status === 429) noSearchUntil = Date.now() + 3600e3;
    if (/thinking/i.test(o.error || '')) noThink.add(model);
    if (o.status !== 400 && o.status !== 429) return o;
  }
  if (noThink.has(model)) return gemini1(model, prompt, ms, false);
  const out = await gemini1(model, prompt, ms, true);
  if (out.status === 400 && /thinking/i.test(out.error || '')) { noThink.add(model); return gemini1(model, prompt, Math.max(3000, ms - (Date.now() - t0)), false); }
  return out;
}
async function gemini1(model, prompt, ms, fast, search) {
  const ac = new AbortController(); const to = setTimeout(() => ac.abort(), ms);
  let r;
  try {
    r = await fetch(`${BASE}/models/${encodeURIComponent(model)}:generateContent`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-goog-api-key': KEY },
      body: JSON.stringify(Object.assign({
        contents: [{ role: 'user', parts: [{ text: prompt }] }],
        generationConfig: Object.assign(search ? { temperature: 0.3 } : { responseMimeType: 'application/json', temperature: 0.8 }, fast ? { thinkingConfig: { thinkingLevel: 'low' } } : {})
      }, search ? { tools: [{ google_search: {} }] } : {})),
      signal: ac.signal
    });
  } catch (e) { clearTimeout(to); return { status: 504, text: '', error: model + ': zaman aşımı' }; }
  clearTimeout(to);
  const j = await r.json().catch(() => ({}));
  const text = ((j.candidates && j.candidates[0] && j.candidates[0].content && j.candidates[0].content.parts) || []).map(p => p.text || '').join('');
  return { status: r.status, text, error: j.error && (model + ': ' + j.error.message) };
}

const good = {};
const slowUntil = {}; // 'iş:model' -> bu zamana kadar yavaş sayılır (zaman aşımı)
const cool = {}; // model -> bu zamana kadar deneme (kota doldu)
let noSearchUntil = 0; // arama kotası yoksa bir saat aramasız
const noThink = new Set(); // düşünme ayarını desteklemeyen modeller
async function ask(prompt, tier, skip) {
  const quick = tier === 'quick', verify = tier === 'verify', t0 = Date.now();
  let list = await modelOrder(quick);
  if (good[tier]) list = [good[tier], ...list.filter(m => m !== good[tier])];
  // yakın zamanda bu işte zaman aşımına uğrayan (ya da istemcinin atla dediği) modeller sona
  const now0 = Date.now(), slow = m => (slowUntil[tier + ':' + m] > now0) || (skip || []).includes(m);
  list = [...list.filter(m => !slow(m)), ...list.filter(m => slow(m))];
  const errors = [];
  for (let i = 0; i < list.length; i++) {
    const left = DEADLINE - (Date.now() - t0);
    if (left < 4000) break;
    // ilk modele zamanın çoğunu ver, yedeklere kalanı
    // hakem kararı uzun bir cevap: ilk model takılırsa yedeğe yeterli süre kalsın
    const ms = Math.min(left, i === 0 ? (quick ? 20000 : 26000) : i < list.length - 1 ? 22000 : left);
    const m = list[i], out = await gemini(m, prompt, ms, verify);
    if (out.status === 200 && out.text) { good[tier] = m; return { ...out, model: m, errors }; }
    errors.push({ model: m, status: out.status, error: out.error || ('boş cevap ' + out.status) });
    if (out.status === 504) { slowUntil[tier + ':' + m] = Date.now() + 10 * 60e3; if (good[tier] === m) delete good[tier]; }
    if (out.status === 429) cool[m] = Date.now() + (/limit: 0\b|per day|PerDay/i.test(out.error || '') ? 3600e3 : /quota/i.test(out.error || '') ? 15 * 60e3 : 60e3);
    if (out.status === 503 || out.status === 500) cool[m] = Date.now() + 30e3; // Google yoğun: bu modeli kısa süre atla
    if (out.status === 400 && /api key/i.test(out.error || '')) break; // anahtar hatalı: diğer modeller de olmaz
    if (good[tier] === m) delete good[tier];
  }
  // kullanıcıya en anlamlı hatayı göster ("artık yok" türü model hatalarını değil)
  const best = errors.find(e => e.status === 429) || errors.find(e => !/no longer available|not found|is not supported/i.test(e.error)) || errors[0];
  return { status: best ? best.status : 500, text: '', error: best ? best.error : 'Uygun model bulunamadı', errors };
}

export default async function handler(req, res) {
  if (!KEY) return res.status(500).json({ error: 'Sunucuda GEMINI_API_KEY ayarlı değil.' });
  try {
    if (req.method === 'GET') { // sağlık kontrolü: /api/ai adresini tarayıcıda açınca çalışıp çalışmadığını gösterir
      const t0 = Date.now();
      const out = await ask('Bir futbol testi. Sadece şu JSON\'u döndür: {"ok":true}', 'quick');
      return res.status(200).json({ ok: out.status === 200, model: out.model, ms: Date.now() - t0, models: { quick: await modelOrder(true), judge: await modelOrder(false) }, errors: out.errors });
    }
    if (req.method !== 'POST') return res.status(405).json({ error: 'POST gerekli' });
    const body = typeof req.body === 'string' ? JSON.parse(req.body) : (req.body || {});
    const prompt = String(body.prompt || '');
    if (!prompt || prompt.length > 20000 || !/futbol/i.test(prompt)) return res.status(400).json({ error: 'Geçersiz istek' });
    const skip = Array.isArray(body.skip) ? body.skip.map(String).slice(0, 6) : [];
    const out = await ask(prompt, ['quick', 'verify'].includes(body.tier) ? body.tier : 'judge', skip);
    if (out.status === 200 && out.text) return res.status(200).json({ text: out.text, model: out.model });
    if (out.status === 429) return res.status(429).json({ error: 'rate_limited', detail: (out.errors || []).map(e => e.model + ' ' + e.status + ' ' + String(e.error).slice(0, 160)) });
    return res.status(502).json({ error: out.error || ('Gemini hatası ' + out.status), timeout: (out.errors || []).filter(e => e.status === 504).map(e => e.model), detail: (out.errors || []).map(e => e.model + ' ' + e.status + ' ' + String(e.error).slice(0, 160)) });
  } catch (e) {
    res.status(500).json({ error: (e && e.message) || 'Hata' });
  }
}
