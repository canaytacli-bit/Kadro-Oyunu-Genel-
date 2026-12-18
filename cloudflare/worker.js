// CLOUDFLARE: oyun sayfası (index.html vb.) Cloudflare'den, ücretsiz ve hızlı verilir.
// /api/config ve /api/geo burada cevaplanır; isim kontrolü (/api/wd) ve sunucu hakemi (/api/judge)
// ağır olduğu için Google Cloud Run'daki sunucuya (API_URL) iletilir. Telefon tarafında hiçbir şey değişmez.
const pass = new Set(['/api/wd', '/api/judge', '/api/google', '/api/push']);
const json = (b, extra) => new Response(JSON.stringify(b), { headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', ...(extra || {}) } });
function base(u) { u = String(u || '').trim(); if (!u) return ''; try { return new URL(u.includes('://') ? u : 'https://' + u).origin; } catch (e) { return u.replace(/\/+$/, ''); } }

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const p = url.pathname.replace(/\/+$/, '') || '/';
    if (p === '/api/config') return json({ supabaseUrl: base(env.SUPABASE_URL), supabaseKey: String(env.SUPABASE_ANON_KEY || '').trim() });
    if (p === '/api/geo') return json({ country: String((request.cf && request.cf.country) || '').toUpperCase() });
    const api = base(env.API_URL);
    if (pass.has(p)) {
      if (!api) return json({ error: 'API_URL ayarlanmadı' }, {});
      const init = { method: request.method, headers: { 'content-type': request.headers.get('content-type') || 'application/json' } };
      if (request.method === 'POST') init.body = await request.text();
      const r = await fetch(api + p + url.search, init);
      return new Response(r.body, { status: r.status, headers: r.headers });
    }
    if (p.startsWith('/api/')) return json({ error: 'yok' });
    // ana sayfa açılınca Cloud Run sunucusunu uyandır (ilk isim kontrolü beklemesin)
    if ((p === '/' || p === '/index.html') && api) ctx.waitUntil(fetch(api + '/api/ping').catch(() => {}));
    return env.ASSETS.fetch(request);
  }
};
