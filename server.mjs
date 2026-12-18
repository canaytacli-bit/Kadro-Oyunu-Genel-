// GOOGLE CLOUD RUN SUNUCUSU: Vercel'deki /api dosyalarını (isim kontrolü, sunucu hakemi) aynen çalıştırır.
// Cloudflare'deki oyun sayfası /api/... isteklerini buraya iletir (bkz. cloudflare/worker.js).
// Gerekli ortam değişkenleri: SUPABASE_URL, SUPABASE_ANON_KEY, JUDGE_SECRET. PORT'u Cloud Run kendisi verir.
import http from 'node:http';
import wd from './api/wd.js';
import judge from './api/judge.js';
import config from './api/config.js';
import geo from './api/geo.js';
import google from './api/google.js';
import push from './api/push.js';
import reklam from './api/reklam.js';

const ROUTES = { '/api/wd': wd, '/api/judge': judge, '/api/config': config, '/api/geo': geo, '/api/google': google, '/api/push': push, '/api/reklam': reklam };

// Vercel'in req/res biçimini taklit eden küçük yardımcı
function wrap(res) {
  let code = 200;
  const r = {
    setHeader(k, v) { res.setHeader(k, v); return r; },
    status(c) { code = c; return r; },
    json(b) { if (!res.headersSent) { res.statusCode = code; res.setHeader('content-type', 'application/json; charset=utf-8'); } res.end(JSON.stringify(b)); return r; }
  };
  return r;
}
function readBody(req) {
  return new Promise(ok => {
    let s = '', n = 0;
    req.on('data', c => { n += c.length; if (n < 200000) s += c; });
    req.on('end', () => { try { ok(s ? JSON.parse(s) : {}); } catch (e) { ok(s); } });
    req.on('error', () => ok({}));
  });
}

const server = http.createServer(async (req, res) => {
  const u = new URL(req.url, 'http://x');
  if (u.pathname === '/' || u.pathname === '/api/ping') { res.setHeader('cache-control', 'no-store'); res.end('ok'); return; }
  const h = ROUTES[u.pathname];
  if (!h) { res.statusCode = 404; res.end('yok'); return; }
  req.query = Object.fromEntries(u.searchParams);
  if (req.method === 'POST') req.body = await readBody(req);
  try { await h(req, wrap(res)); }
  catch (e) { if (!res.headersSent) { res.statusCode = 500; res.setHeader('content-type', 'application/json'); } res.end(JSON.stringify({ error: String(e && e.message || e) })); }
});
server.listen(Number(process.env.PORT) || 8080, () => {
  // açılışta veri tabanını belleğe al ki ilk oyuncunun isim kontrolü beklemesin
  const res = { setHeader() {}, status() { return res; }, json() { return res; } };
  Promise.resolve(wd({ query: { q: '__db' } }, res)).catch(() => {});
});
