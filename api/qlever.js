// GEÇİCİ: futbolcu veri tabanını bir kez hazırlamak için Wikidata (QLever) sorgularını çalıştırır.
// Sadece sabit sorgular; kullanıcıdan sorgu metni alınmaz. Veri tabanı hazırlanınca silinecek.
const EP = 'https://qlever.cs.uni-freiburg.de/api/wikidata';
const PFX = `PREFIX wd: <http://www.wikidata.org/entity/>
PREFIX wdt: <http://www.wikidata.org/prop/direct/>
PREFIX p: <http://www.wikidata.org/prop/>
PREFIX ps: <http://www.wikidata.org/prop/statement/>
PREFIX pq: <http://www.wikidata.org/prop/qualifier/>
PREFIX wikibase: <http://wikiba.se/ontology#>
PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
PREFIX skos: <http://www.w3.org/2004/02/skos/core#>
`;
const SEL = `?p wdt:P106 wd:Q937857 ; wikibase:sitelinks ?sl ; wdt:P569 ?b . FILTER(YEAR(?b) >= 1960 && ?sl >= 2)`;
const Q = {
  players: `SELECT ?p (MAX(?sl) AS ?s) (MIN(YEAR(?b)) AS ?by) (SAMPLE(?en) AS ?e) (SAMPLE(?tr) AS ?t) WHERE { ${SEL} OPTIONAL { ?p rdfs:label ?en FILTER(LANG(?en)="en") } OPTIONAL { ?p rdfs:label ?tr FILTER(LANG(?tr)="tr") } } GROUP BY ?p`,
  aliases: `SELECT DISTINCT ?p ?a WHERE { ${SEL} ?p skos:altLabel ?a FILTER(LANG(?a)="en" || LANG(?a)="tr") }`,
  clubs: `SELECT ?p ?c ?s ?e WHERE { ${SEL} ?p p:P54 ?st . ?st ps:P54 ?c . OPTIONAL { ?st pq:P580 ?s } OPTIONAL { ?st pq:P582 ?e } }`,
  clubLabels: `SELECT DISTINCT ?c ?l ?tr WHERE { ${SEL} ?p wdt:P54 ?c . ?c rdfs:label ?l FILTER(LANG(?l)="en") OPTIONAL { ?c wdt:P17 ?tr FILTER(?tr = wd:Q43) } }`,
  positions: `SELECT DISTINCT ?p ?l WHERE { ${SEL} ?p wdt:P413 ?x . ?x rdfs:label ?l FILTER(LANG(?l)="en") }`,
  nationality: `SELECT DISTINCT ?p ?l WHERE { ${SEL} { ?p wdt:P27 ?x } UNION { ?p wdt:P1532 ?x } ?x rdfs:label ?l FILTER(LANG(?l)="en") }`
};
export default async function handler(req, res) {
  const part = String((req.query && req.query.part) || '');
  if (!Q[part]) return res.status(400).json({ error: 'part', parts: Object.keys(Q) });
  const off = Math.max(0, parseInt(req.query.off) || 0), lim = Math.min(30000, Math.max(1, parseInt(req.query.lim) || 30000));
  const query = PFX + Q[part] + ` ORDER BY ?${part === 'clubLabels' ? 'c' : 'p'} LIMIT ${lim} OFFSET ${off}`;
  const t0 = Date.now();
  try {
    const r = await fetch(EP, { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded', accept: 'text/tab-separated-values', 'user-agent': 'KadroDuellosu-build/1.0 (football quiz; https://kadroduellosu.vercel.app)' }, body: new URLSearchParams({ query }) });
    const t = await r.text();
    res.setHeader('x-ms', String(Date.now() - t0));
    res.setHeader('content-type', 'text/plain; charset=utf-8');
    return res.status(r.status).send(t);
  } catch (e) { return res.status(502).json({ error: String(e && e.message || e), ms: Date.now() - t0 }); }
}
