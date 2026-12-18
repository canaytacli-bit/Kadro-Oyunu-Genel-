// SUNUCU HAKEMİ: maç sonucunu telefonda değil, sunucuda hesaplar (hile yapılamasın diye).
// Oyunun kendi kodu (index.html + uk.js) burada, ekransız bir "sanal tarayıcı" içinde çalıştırılır.
// Böylece isim kontrolü ve maç formülü telefondakiyle birebir aynı kalır; iki yerde ayrı kod tutulmaz.
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import wd from '../api/wd.js';

const ROOT = process.cwd();
// ekranla ilgili her şeyi yutan sahte nesne (document.getElementById(...).onclick = ... gibi satırlar hata vermesin)
function stub() {
  const f = function () { return P; };
  const P = new Proxy(f, {
    get(t, k) {
      if (k === Symbol.toPrimitive) return () => '';
      if (k === Symbol.iterator) return function* () {};
      if (k === 'then') return r => { if (typeof r === 'function') r(undefined); return P; };
      if (k === 'length') return 0;
      if (k === 'contains' || k === 'matches') return () => false;
      if (k === 'querySelectorAll' || k === 'getElementsByTagName' || k === 'getElementsByClassName') return () => [];
      if (k === 'getAttribute' || k === 'closest' || k === 'querySelector') return () => null;
      if (k === 'getContext') return () => null;
      if (k === 'value' || k === 'textContent' || k === 'innerHTML' || k === 'className') return '';
      if (k === 'style' || k === 'dataset' || k === 'classList') return P;
      return P;
    },
    set() { return true; },
    apply() { return P; },
    construct() { return P; }
  });
  return P;
}
// /api/wd isteklerini ağa çıkmadan doğrudan çağır
async function localFetch(url) {
  const u = new URL(String(url), 'http://x');
  if (u.pathname !== '/api/wd') return { ok: false, status: 404, json: async () => ({}) };
  const query = Object.fromEntries(u.searchParams);
  let code = 200, body = null;
  const res = { setHeader() {}, status(c) { code = c; return res; }, json(b) { body = b; return res; } };
  await wd({ query }, res);
  return { ok: code === 200, status: code, json: async () => body };
}
function mainScript() {
  const html = fs.readFileSync(path.join(ROOT, 'index.html'), 'utf8');
  const i = html.lastIndexOf('<script>'), j = html.indexOf('</script>', i);
  return html.slice(i + 8, j);
}
const ENG = {};
function engine(region) {
  region = region === 'uk' ? 'uk' : 'tr';
  if (ENG[region]) return ENG[region];
  const store = new Map();
  const S = stub();
  const win = {
    KD_REGION: region, KD_LANG: region === 'uk' ? 'en' : 'tr', kdT: s => s,
    localStorage: { getItem: k => (store.has(k) ? store.get(k) : null), setItem: (k, v) => { if (String(v).length < 200000) store.set(k, String(v)); }, removeItem: k => store.delete(k) },
    sessionStorage: { getItem: () => null, setItem() {}, removeItem() {} },
    location: { search: '', pathname: '/', origin: 'https://kadroduellosu.vercel.app', hostname: 'kadroduellosu.vercel.app', reload() {} },
    history: { replaceState() {}, pushState() {} },
    navigator: { userAgent: 'server', language: 'tr', vibrate() {}, clipboard: S },
    document: S, screen: S, matchMedia: () => ({ matches: false, addEventListener() {}, addListener() {} }),
    addEventListener() {}, removeEventListener() {}, open() {}, scrollTo() {}, getComputedStyle: () => S,
    requestAnimationFrame: () => 0, cancelAnimationFrame() {}, AudioContext: undefined, webkitAudioContext: undefined,
    Image: function () { return S; }, Audio: function () { return S; }, supabase: undefined, alert() {}, confirm: () => false,
    fetch: localFetch, setTimeout, clearTimeout, console: { log() {}, warn() {}, error() {}, info() {} },
    setInterval: () => 0, clearInterval() {}, AbortController, URL, URLSearchParams, Intl, TextEncoder, TextDecoder
  };
  win.window = win; win.self = win; win.globalThis = win;
  const ctx = vm.createContext(win);
  vm.runInContext(fs.readFileSync(path.join(ROOT, 'uk.js'), 'utf8'), ctx, { filename: 'uk.js' });
  vm.runInContext(mainScript(), ctx, { filename: 'index.html' });
  if (typeof win.KD_ENGINE !== 'function') throw new Error('KD_ENGINE yok');
  return (ENG[region] = win.KD_ENGINE());
}

// tek bir maçı hesaplar. m: {kisit, region, inviter_team, invitee_team, inviter_name, invitee_name}
// sıra önemli: aynı sanal tarayıcıda aynı anda tek maç çalışır
let queue = Promise.resolve();
export function hakem(m) {
  const run = queue.then(() => hakem1(m));
  queue = run.catch(() => {});
  return run;
}
async function hakem1(m) {
  const E = engine(m.region);
  return E.serverJudge(m);
}
