// Futbolcu bilgisi: Wikidata (ücretsiz, açık veri). Gemini'den çok daha hızlı.
// GET /api/wd?q=Alex  ->  { players:[{id,name,aliases,born,pos:[...],nat:[...],clubs:[{c,s,e}]}] }
const UA = 'KadroDuellosu/1.0 (football quiz game; https://kadroduellosu.vercel.app)';
const API = 'https://www.wikidata.org/w/api.php';
const SPARQL = 'https://query.wikidata.org/sparql';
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

async function details(ids) {
  const vals = ids.map(i => 'wd:' + i).join(' ');
  const q = `SELECT ?item ?k ?v ?vLabel ?s ?e WHERE { VALUES ?item { ${vals} }
 { ?item p:P54 ?st. ?st ps:P54 ?v. OPTIONAL{?st pq:P580 ?s} OPTIONAL{?st pq:P582 ?e} BIND("c" AS ?k) }
 UNION { ?item wdt:P413 ?v. BIND("p" AS ?k) }
 UNION { ?item wdt:P27 ?v. BIND("n" AS ?k) }
 UNION { ?item wdt:P1532 ?v. BIND("n" AS ?k) }
 UNION { ?item wdt:P569 ?s. BIND("b" AS ?k) }
 UNION { ?item rdfs:label ?v. FILTER(LANG(?v) IN ("tr","en")) BIND("l" AS ?k) }
 UNION { ?item skos:altLabel ?v. FILTER(LANG(?v) IN ("tr","en")) BIND("a" AS ?k) }
 SERVICE wikibase:label { bd:serviceParam wikibase:language "en,tr". } }`;
  const j = await getJSON(`${SPARQL}?format=json&query=${encodeURIComponent(q)}`, 6000);
  const by = {};
  ids.forEach((id, i) => by[id] = { id, rank: i, name: '', en: '', aliases: [], born: null, pos: [], nat: [], clubs: [] });
  const yr = x => x ? +String(x).slice(0, 4) : null;
  for (const b of (j.results && j.results.bindings) || []) {
    const id = b.item.value.split('/').pop(), P = by[id]; if (!P) continue;
    const v = b.v && b.v.value, lab = b.vLabel ? b.vLabel.value : v;
    if (b.k.value === 'c') P.clubs.push({ c: lab, s: yr(b.s && b.s.value), e: yr(b.e && b.e.value) });
    else if (b.k.value === 'p') { if (!P.pos.includes(lab)) P.pos.push(lab); }
    else if (b.k.value === 'n') { if (!P.nat.includes(lab)) P.nat.push(lab); }
    else if (b.k.value === 'b') P.born = yr(b.s.value);
    else if (b.k.value === 'l') { if (b.v['xml:lang'] === 'tr') P.name = v; else P.en = v; }
    else if (b.k.value === 'a') { if (P.aliases.length < 12 && !P.aliases.includes(v)) P.aliases.push(v); }
  }
  return Object.values(by).map(P => { P.name = P.name || P.en; delete P.en;
    P.clubs.sort((a, b) => (a.s || 0) - (b.s || 0)); return P; })
    .filter(P => P.name).sort((a, b) => a.rank - b.rank);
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
