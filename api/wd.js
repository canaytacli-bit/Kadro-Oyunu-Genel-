// Futbolcu bilgisi: Wikidata (ücretsiz, açık veri). Gemini'den çok daha hızlı.
// GET /api/wd?q=Alex  ->  { players:[{id,name,aliases,born,pos:[...],nat:[...],clubs:[{c,s,e}]}] }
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
  const q = String((req.query && req.query.q) || '').trim().slice(0, 60);
  if (q.length < 2) return res.status(400).json({ error: 'q' });
  const key = q.toLowerCase();
  const hit = mem.get(key);
  if (hit && Date.now() - hit.at < TTL) return res.status(200).json({ players: hit.players, cached: true });
  const t0 = Date.now();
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
