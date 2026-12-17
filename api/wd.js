// Futbolcu bilgisi: Wikidata (ücretsiz, açık veri). Gemini'den çok daha hızlı.
// GET /api/wd?q=Alex  ->  { players:[{id,name,aliases,born,pos:[...],nat:[...],clubs:[{c,s,e}]}] }
import fs from 'node:fs';
import path from 'node:path';
// ---- hazır futbolcu veri tabanı (data/players.json, scripts/build-players.mjs ile üretilir)
// Önce burada aranır; bulunamazsa canlı Wikidata'ya gidilir.
let DB = null, DBERR = null;
const norm = s => String(s || '').toLocaleLowerCase('tr').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/ı/g, 'i').replace(/ø/g, 'o').replace(/ß/g, 'ss').replace(/[^a-z0-9 ]+/g, ' ').replace(/\s+/g, ' ').trim();
function loadDB() {
  if (DB || DBERR) return DB;
  try {
    const d = JSON.parse(fs.readFileSync(path.join(process.cwd(), 'data', 'players.json'), 'utf8'));
    const full = new Map(), tok = new Map();
    const add = (m, k, i) => { let a = m.get(k); if (!a) m.set(k, a = []); if (a[a.length - 1] !== i) a.push(i); };
    d.p.forEach((r, i) => {
      for (const n of [r[1], ...r[2]]) { const k = norm(n); if (!k) continue; add(full, k, i); for (const w of k.split(' ')) if (w.length >= 2) add(tok, w, i); }
    });
    // oyunun kendi puanları (scripts/puanla.py): id -> [genel, rol, taraf, hücum, savunma, tahmini]
    const rt = new Map();
    try { const R = JSON.parse(fs.readFileSync(path.join(process.cwd(), 'data', 'ratings.json'), 'utf8')); for (const x of R.r) rt.set(x[0], x.slice(1)); } catch (e) {}
    // kısıt etiketleri (scripts/etiketle.py): id -> [lig bitleri, ülke sayısı, ŞL kazandı, ŞL finali, Ajax, ülke bitleri, DK yılı, A milli]
    let tg = {};
    try { tg = JSON.parse(fs.readFileSync(path.join(process.cwd(), 'data', 'tags.json'), 'utf8')).t || {}; } catch (e) {}
    DB = { d, full, tok, rt, tg };
  } catch (e) { DBERR = String(e && e.message || e); }
  return DB;
}
function dbPlayer(r, rank) {
  const d = DB.d, clubs = [];
  for (let i = 0; i < r[6].length; i += 3) clubs.push({ c: d.clubs[r[6][i]], s: r[6][i + 1] || null, e: r[6][i + 2] || null });
  const x = DB.rt.get(r[0]);
  const rt = x && x[0] ? { g: x[0], r: x[1], sd: x[2], h: x[3], s: x[4], est: x[5] } : null;
  return { id: 'Q' + r[0], rank, f: r[7] || 0, tg: DB.tg[r[0]] || [0, 0, 0, 0, 0, 0, 0, 0], name: r[1], aliases: r[2], born: r[3], pos: r[4].map(i => d.pos[i]), nat: r[5].map(i => d.nat[i]), clubs, rt };
}
// harf hatalarına toleranslı arama: her kelime için 1-2 harf farkıyla eşleşen kelimeler
function lev(a, b) { if (Math.abs(a.length - b.length) > 2) return 9; const d = Array.from({ length: b.length + 1 }, (_, j) => j);
  for (let i = 1; i <= a.length; i++) { let p = d[0]; d[0] = i; for (let j = 1; j <= b.length; j++) { const t = d[j]; d[j] = Math.min(d[j] + 1, d[j - 1] + 1, p + (a[i - 1] === b[j - 1] ? 0 : 1)); p = t; } } return d[b.length]; }
let TOKL = null;
function fuzzy(ws) {
  if (!TOKL) { TOKL = new Map(); for (const k of DB.tok.keys()) { const l = k.length; if (!TOKL.has(l)) TOKL.set(l, []); TOKL.get(l).push(k); } }
  const lim = w => w.length <= 3 ? 0 : w.length <= 4 ? 1 : 2;
  const per = ws.map(w => { const m = new Map(), L = lim(w);
    if (DB.tok.has(w)) m.set(w, 0);
    if (L) for (let l = w.length - L; l <= w.length + L; l++) for (const k of TOKL.get(l) || []) { const d = lev(w, k); if (d <= L) m.set(k, Math.min(m.get(k) ?? 9, d)); }
    return m; });
  if (per.some(m => !m.size)) return [];
  const score = new Map();
  per.forEach((m, wi) => { const got = new Map();
    for (const [k, d] of m) for (const i of DB.tok.get(k)) if (!got.has(i) || got.get(i) > d) got.set(i, d);
    for (const [i, d] of got) { const s0 = score.get(i); if (wi === 0) score.set(i, [1, d]); else if (s0 && s0[0] === wi) score.set(i, [wi + 1, s0[1] + d]); } });
  return [...score].filter(([, v]) => v[0] === ws.length).sort((a, b) => a[1][1] - b[1][1] || a[0] - b[0]).slice(0, 5).map(x => x[0]);
}
function dbSearch(q) {
  if (!loadDB()) return null;
  const k = norm(q.replace(/[\(\[].*?[\)\]]/g, ' ')); if (!k) return null;
  // tam ad/takma ad eşleşmeleri + yazılan bütün kelimeleri içeren oyuncular; liste bilinirliğe göre sıralı (küçük sıra = daha bilinen)
  const set = new Set(DB.full.get(k) || []);
  const ws = k.split(' ').filter(w => w.length >= 2);
  if (ws.length) {
    const lists = ws.map(w => DB.tok.get(w) || []).sort((a, b) => a.length - b.length);
    const rest = lists.slice(1).map(l => new Set(l)); let n = 0;
    for (const i of lists[0]) { if (rest.every(s2 => s2.has(i))) { set.add(i); if (++n >= 15) break; } }
  }
  let fz = null;
  if (!set.size && ws.length) fz = fuzzy(ws); // yazım hatası: benzer isimler, en yakını önce ("Bunu mu demek istedin?")
  let ids = fz || [...set].sort((a, b) => a - b);
  // yazılan ad, çok daha ünlü bir oyuncunun asıl adında geçiyorsa, bu adı sadece lakap olarak taşıyan az bilinenleri çıkar
  // (ör. "Messi" -> Lionel Messi; "Messi" lakaplı başka bir oyuncuya kayılmasın)
  const inLabel = i => { const l = norm(DB.d.p[i][1]).split(' '); return ws.every(w => l.includes(w)); };
  const topLab = ids.filter(inLabel).reduce((m, i) => Math.max(m, DB.d.p[i][7] || 0), 0);
  if (topLab && !fz) ids = ids.filter(i => inLabel(i) || (DB.d.p[i][7] || 0) * 3 > topLab);
  const had = ids.length;
  ids = ids.filter(i => { const x = DB.rt.get(DB.d.p[i][0]); return !(x && x[0] === 0); }).slice(0, 20); // futbolcu olmayan / kadın futbolu kayıtları çıkar
  if (had && !ids.length) return 'x';
  return ids.map((i, n) => dbPlayer(DB.d.p[i], n));
}

// ---- DORUK (bot) için aday havuzu: kısıttaki kulüp/milli takım/harf/yıla göre kaba süzme, en güçlüler önce.
// Kesin karar istemcide, oyuncunun isim kontrolüyle aynı kurallarla verilir.
const BIG4 = ['galatasaray', 'fenerbahce', 'besiktas', 'trabzonspor'];
const TRK = [...BIG4, 'bursaspor', 'kayserispor', 'sivasspor', 'konyaspor', 'antalyaspor', 'alanyaspor', 'kasimpasa', 'basaksehir', 'goztepe', 'rizespor', 'eskisehirspor', 'genclerbirligi', 'ankaragucu', 'denizlispor', 'samsunspor', 'kocaelispor', 'malatyaspor', 'gaziantep', 'hatayspor', 'adana demirspor', 'istanbulspor', 'karagumruk', 'pendikspor', 'giresunspor', 'erzurumspor', 'manisaspor', 'orduspor', 'mersin idman', 'akhisar', 'elazigspor', 'karabukspor', 'adanaspor', 'altay', 'sakaryaspor', 'diyarbakirspor', 'umraniyespor', 'bodrumspor', 'eyupspor', 'istanbul buyuksehir', 'kardemir'];
const KEYS = [...TRK, 'real madrid', 'barcelona', 'ajax'];
const BADT = /castilla|atletic|under|\bu ?\d\d|youth|women|kadin|reserve|\bb\b|\bii\b|a2|olympic|basket|volley/;
const POOLC = new Map();
function pool(k) {
  if (!loadDB()) return null;
  const nk = norm(k);
  if (POOLC.has(nk)) return POOLC.get(nk);
  const d = DB.d, NOW = new Date().getFullYear();
  const y = +((k.match(/(\d{4})/) || [])[1] || 2000);
  const letter = norm((k.match(/(\S) harfiyle/) || [])[1] || '');
  const none = /hiçbirinde oynamamış/.test(k);
  let keys = KEYS.filter(c => nk.includes(c)), nat = null, noBig = false;
  if (/Süper Lig/.test(k) && none) { keys = TRK.filter(c => !BIG4.includes(c)); noBig = true; }
  else if (/Süper Lig/.test(k) && !keys.length) keys = TRK;
  if (/Türkiye A Milli/.test(k)) { nat = ['turkey']; keys = []; noBig = none; }
  if (/Fransa, İspanya veya Portekiz milli/.test(k)) { nat = ['france', 'spain', 'portugal']; keys = []; }
  if (none && !noBig && !nat) keys = keys.slice(0, 1); // "X'te oynamış, X dışında 4 büyüklerden hiçbirinde"
  const out = [];
  for (const r of d.p) {
    const x = DB.rt.get(r[0]); if (!x || !x[0]) continue;
    const cl = []; for (let i = 0; i < r[6].length; i += 3) cl.push([norm(d.clubs[r[6][i]]), r[6][i + 1] || null, r[6][i + 2] || null]);
    const end = c => c[2] != null ? c[2] : (c[1] != null ? NOW : null);
    if (!cl.some(c => { const e = end(c); return e != null && e >= y; })) continue;
    const clubAfter = key => cl.some(c => c[0].includes(key) && !BADT.test(c[0]) && !/national/.test(c[0]) && (end(c) || 0) >= 2000);
    if (keys.length && !keys.some(clubAfter)) continue;
    if (noBig && BIG4.some(clubAfter)) continue;
    if (nat && !cl.some(c => /national/.test(c[0]) && !BADT.test(c[0]) && nat.some(n => c[0].includes(n)) && (c[2] != null ? c[2] : NOW) >= 2000)) continue;
    if (letter && ![r[1], ...r[2].slice(0, 4)].some(n => { const w = norm(n).split(' ').filter(Boolean); return w.length && (w[0].startsWith(letter) || w[w.length - 1].startsWith(letter)); })) continue;
    out.push([x[0], r]);
  }
  out.sort((a, b) => b[0] - a[0]);
  const pick = out.slice(0, 260), seen = new Set(pick.map(z => z[1][0])), per = {};
  for (const z of out) { const role = (DB.rt.get(z[1][0]) || [])[1] || ''; per[role] = (per[role] || 0) + 1; if (per[role] <= 14 && !seen.has(z[1][0])) { pick.push(z); seen.add(z[1][0]); } }
  const res = pick.map((z, n) => dbPlayer(z[1], n));
  POOLC.set(nk, res); if (POOLC.size > 200) POOLC.delete(POOLC.keys().next().value);
  return res;
}
// ---- JOKER: boş mevkiye konacak oyuncu için aday havuzu (o mevkide oynayan, soruya kaba olarak uyan en güçlüler).
// Kesin karar istemcide, isim kontrolüyle aynı kurallarla (wdRule) verilir.
const UKC = ['manchester united', 'manchester city', 'chelsea', 'arsenal', 'liverpool', 'tottenham hotspur', 'everton', 'newcastle united', 'aston villa', 'west ham united', 'leicester city'];
const JKEYS = [...KEYS, ...UKC];
const SIDE = (sd, L, R) => sd === 'L' ? L : sd === 'R' ? R : L.concat(R);
function roleCodes(r, sd) { switch (r) {
  case 'KL': return ['KL']; case 'STP': return ['STP'];
  case 'BK': case 'DBK': return SIDE(sd, ['SLB'], ['SĞB']); case 'OBK': return SIDE(sd, ['SLB', 'SLO'], ['SĞB', 'SĞO']);
  case 'ÖL': return ['DOS', 'MO']; case 'BB': return ['MO', 'DOS', 'OOS', 'SLO', 'SĞO']; case 'OK': return ['MO', 'DOS', 'OOS']; case '10': return ['OOS', 'MO'];
  case 'YOS': return SIDE(sd, ['SLO', 'SLK'], ['SĞO', 'SĞK']).concat(['OOS']); case 'KNT': return SIDE(sd, ['SLK', 'SLO'], ['SĞK', 'SĞO']);
  case 'FVK': return ['FV', 'SLK', 'SĞK']; case 'FV': return ['FV']; } return null; }
const JMIRROR = { SLB: 'SĞB', 'SĞB': 'SLB', SLO: 'SĞO', 'SĞO': 'SLO', SLK: 'SĞK', 'SĞK': 'SLK' };
const SAMN = ['argentina', 'bolivia', 'brazil', 'chile', 'colombia', 'ecuador', 'paraguay', 'peru', 'uruguay', 'venezuela'];
const AFRN = ['algeria', 'angola', 'benin', 'botswana', 'burkina faso', 'burundi', 'cameroon', 'cape verde', 'central african republic', 'chad', 'comoros', 'republic of the congo', 'democratic republic of the congo', 'djibouti', 'egypt', 'equatorial guinea', 'eritrea', 'eswatini', 'ethiopia', 'gabon', 'the gambia', 'gambia', 'ghana', 'guinea', 'guinea bissau', 'ivory coast', 'kenya', 'lesotho', 'liberia', 'libya', 'madagascar', 'malawi', 'mali', 'mauritania', 'mauritius', 'morocco', 'mozambique', 'namibia', 'niger', 'nigeria', 'rwanda', 'sao tome and principe', 'senegal', 'seychelles', 'sierra leone', 'somalia', 'south africa', 'south sudan', 'sudan', 'tanzania', 'togo', 'tunisia', 'uganda', 'zambia', 'zimbabwe'];
const DEMONYM = [['brezilyali', ['brazil']], ['arjantinli', ['argentina']], ['fransiz', ['france']], ['ispanyol', ['spain']], ['alman', ['germany']], ['italyan', ['italy']],
  ['portekizli', ['portugal']], ['hollandali', ['netherlands', 'kingdom of the netherlands']], ['ingiliz', ['england']], ['belcikali', ['belgium']], ['senegalli', ['senegal']],
  ['nijeryali', ['nigeria']], ['kamerunlu', ['cameroon']], ['guney amerikali', SAMN], ['afrikali', AFRN], ['turk', ['turkey', 'turkiye']]];
const JOKC = new Map();
function jokerPool(k, code) {
  if (!loadDB()) return null;
  const nk = norm(k), ck = nk + '|' + code;
  if (JOKC.has(ck)) return JOKC.get(ck);
  const d = DB.d, NOW = new Date().getFullYear();
  const y = +((k.match(/(\d{4})/) || [])[1] || 2000);
  const letter = norm((k.match(/(\S) harfiyle/) || [])[1] || '');
  const neg = /hiçbirinde oynamamış|hiç oynamamış/.test(k), bigLg = /büyük lig/.test(k);
  let keys = JKEYS.filter(c => new RegExp('\\b' + c + '\\b').test(nk));
  if (neg) keys = /dışında/.test(k) ? keys.slice(0, 1) : (/Süper Lig/.test(k) && !bigLg ? TRK.filter(c => !BIG4.includes(c)) : []);
  else if (/Süper Lig/.test(k) && !bigLg && !keys.length) keys = TRK;
  let nt = null;
  if (/Türkiye A Milli/.test(k)) nt = ['turkey'];
  else if (/İngiltere A Milli/.test(k)) nt = ['england'];
  else if (/Fransa, İspanya veya Portekiz milli/.test(k)) nt = ['france', 'spain', 'portugal'];
  if (nt) keys = keys.filter(c => !neg);
  let nat = null;
  if (!/olmayan|yabancı|ya da Portekiz/.test(k)) { const hit = DEMONYM.filter(([w]) => new RegExp('\\b' + w + '\\b').test(nk.replace(/\bturkiye\b/g, ''))); if (hit.length) nat = new Set(hit.flatMap(h => h[1])); }
  let lb = 0;
  if (!bigLg) [["Premier Lig'de", 1], ["La Liga'da", 2], ["Serie A'da", 4], ["Bundesliga'da", 8], ["Ligue 1'de", 16]].forEach(([w, b]) => { if (k.includes(w)) lb |= b; });
  const out = [];
  for (const r of d.p) {
    const x = DB.rt.get(r[0]); if (!x || !x[0]) continue;
    if (lb && !keys.length) { const t = DB.tg[r[0]]; if (!t || !((t[0] | t[5]) & lb)) continue; }
    const cs = roleCodes(x[1], x[2]); if (!cs || !(cs.includes(code) || (JMIRROR[code] && cs.includes(JMIRROR[code])))) continue;
    const cl = []; for (let i = 0; i < r[6].length; i += 3) cl.push([norm(d.clubs[r[6][i]]), r[6][i + 1] || null, r[6][i + 2] || null]);
    const end = c => c[2] != null ? c[2] : (c[1] != null ? NOW : null);
    if (!cl.some(c => { const e = end(c); return e != null && e >= y; })) continue;
    const clubAfter = key => cl.some(c => c[0].includes(key) && !BADT.test(c[0]) && !/national/.test(c[0]) && (end(c) || 0) >= 2000);
    if (keys.length && !keys.some(clubAfter)) continue;
    if (nt && !cl.some(c => /national/.test(c[0]) && !BADT.test(c[0]) && nt.some(n => c[0].startsWith(n)) && (c[2] != null ? c[2] : NOW) >= 2000)) continue;
    if (nat && !r[5].some(i => nat.has(norm(d.nat[i])))) continue;
    if (letter && ![r[1], ...r[2].slice(0, 4)].some(n => { const w = norm(n).split(' ').filter(Boolean); return w.length && (w[0].startsWith(letter) || w[w.length - 1].startsWith(letter)); })) continue;
    out.push([x[0], r]);
  }
  out.sort((a, b) => b[0] - a[0]);
  const res = out.slice(0, 150).map((z, n) => dbPlayer(z[1], n));
  JOKC.set(ck, res); if (JOKC.size > 300) JOKC.delete(JOKC.keys().next().value);
  return res;
}
const UA = 'KadroDuellosu/1.0 (football quiz game; https://kadroduellosu.vercel.app)';
const API = 'https://www.wikidata.org/w/api.php';
const mem = new Map(); // sıcak sunucuda kısa süreli önbellek
const TTL = 6 * 60 * 60 * 1000;

async function getJSON(url, ms) {
  const ac = new AbortController(); const t = setTimeout(() => ac.abort(), ms);
  try {
    const r = await fetch(url, { headers: { 'user-agent': UA, accept: 'application/sparql-results+json, application/json' }, signal: ac.signal });
    if (!r.ok) throw new Error('http ' + r.status);
    return await r.json();
  } finally { clearTimeout(t); }
}

// isimle futbolcu ara (yalnızca mesleği "futbolcu" olanlar)
async function search(q) {
  const u = `${API}?action=query&list=search&format=json&srlimit=6&srprop=&srsearch=${encodeURIComponent(q + ' haswbstatement:P106=Q937857')}`;
  const j = await getJSON(u, 4000);
  return ((j.query && j.query.search) || []).map(x => x.title).filter(t => /^Q\d+$/.test(t));
}

// Wikidata API ile oyuncu ayrıntıları (kulüpler + yıllar, mevki, uyruk, doğum yılı)
const ent = (ids, props, langs) => getJSON(`${API}?action=wbgetentities&format=json&ids=${ids.join('|')}&props=${props}&languages=${langs}`, 5000).then(j => j.entities || {});
const labelMem = new Map();
async function labels(qids) {
  const need = [...new Set(qids)].filter(q => !labelMem.has(q));
  const chunks = []; for (let i = 0; i < need.length; i += 50) chunks.push(need.slice(i, i + 50));
  await Promise.all(chunks.map(async c => { const e = await ent(c, 'labels', 'en|tr');
    for (const q of c) { const L = e[q] && e[q].labels || {}; labelMem.set(q, (L.en || L.tr || {}).value || q); } }));
  if (labelMem.size > 20000) labelMem.clear();
}
const yr = v => { const t = v && v.datavalue && v.datavalue.value && v.datavalue.value.time; return t ? +t.slice(1, 5) : null; };
const qid = sn => sn && sn.datavalue && sn.datavalue.value && sn.datavalue.value.id;
async function details(ids) {
  const E = await ent(ids, 'labels|aliases|claims', 'tr|en');
  const ps = ids.map((id, rank) => {
    const e = E[id]; if (!e || !e.claims) return null; const C = e.claims, L = e.labels || {};
    const P = { id, rank, name: (L.tr || L.en || {}).value || '', aliases: [], born: null, pos: [], nat: [], clubs: [] };
    for (const l of ['tr', 'en']) for (const a of (e.aliases && e.aliases[l]) || []) if (P.aliases.length < 12 && !P.aliases.includes(a.value)) P.aliases.push(a.value);
    P.born = yr((C.P569 || [])[0] && C.P569[0].mainsnak);
    P.clubs = (C.P54 || []).map(st => ({ q: qid(st.mainsnak), s: yr(((st.qualifiers || {}).P580 || [])[0]), e: yr(((st.qualifiers || {}).P582 || [])[0]) })).filter(x => x.q);
    P.pos = (C.P413 || []).map(st => qid(st.mainsnak)).filter(Boolean);
    P.nat = [...(C.P27 || []), ...(C.P1532 || [])].map(st => qid(st.mainsnak)).filter(Boolean);
    return P;
  }).filter(P => P && P.name);
  await labels(ps.flatMap(P => [...P.clubs.map(c => c.q), ...P.pos, ...P.nat]));
  const lb = q => labelMem.get(q) || q;
  return ps.map(P => ({ ...P, pos: [...new Set(P.pos.map(lb))], nat: [...new Set(P.nat.map(lb))],
    clubs: P.clubs.map(c => ({ c: lb(c.q), s: c.s, e: c.e })).sort((a, b) => (a.s || 0) - (b.s || 0)) }));
}

export default async function handler(req, res) {
  res.setHeader('cache-control', 'public, max-age=3600, s-maxage=86400');
  const pk = String((req.query && req.query.pool) || '').trim().slice(0, 400);
  const jk = String((req.query && req.query.jk) || '').trim().slice(0, 400), jp = String((req.query && req.query.pos) || '').trim().slice(0, 4);
  if (jk && jp) { const L = jokerPool(jk, jp); return L ? res.status(200).json({ players: L }) : res.status(500).json({ error: DBERR || 'db' }); }
  if (pk) { const L = pool(pk); return L ? res.status(200).json({ players: L }) : res.status(500).json({ error: DBERR || 'db' }); }
  const q = String((req.query && req.query.q) || '').trim().slice(0, 60);
  if (q.length < 2) return res.status(400).json({ error: 'q' });
  const key = q.toLowerCase();
  const hit = mem.get(key);
  if (hit && Date.now() - hit.at < TTL) return res.status(200).json({ players: hit.players, cached: true });
  const t0 = Date.now();
  const local = dbSearch(q);
  if (local === 'x') return res.status(200).json({ players: [], src: 'db' });
  if (local && local.length) return res.status(200).json({ players: local, ms: Date.now() - t0, src: 'db' });
  if (q === '__db') return res.status(200).json({ db: DB ? { built: DB.d.built, players: DB.d.p.length } : null, err: DBERR });
  try {
    const ids = await search(q);
    const players = ids.length ? await details(ids) : [];
    mem.set(key, { at: Date.now(), players });
    if (mem.size > 2000) mem.delete(mem.keys().next().value);
    return res.status(200).json({ players, ms: Date.now() - t0 });
  } catch (e) {
    return res.status(502).json({ error: String(e && e.message || e), ms: Date.now() - t0 });
  }
}
