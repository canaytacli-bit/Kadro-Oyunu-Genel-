// Futbolcu veri tabanını Wikidata'dan (QLever sorgu sunucusu) toplu çeker ve data/players.json yazar.
// Çalıştırma: node scripts/build-players.mjs   (Node 20+, internet gerekir)
import fs from 'node:fs';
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
// meslek ve doğum tarihi tüm sıralamalardan okunur (ör. Messi'de 'tercih edilen' başka bir meslek olduğu için doğrudan bağlantı eksik kalıyordu)
const SEL = `?p p:P106/ps:P106 wd:Q937857 ; wikibase:sitelinks ?sl . OPTIONAL { ?p p:P569/ps:P569 ?b } FILTER(?sl >= 2 && (!BOUND(?b) || YEAR(?b) >= 1960))`;
async function q(name, body) {
  const t0 = Date.now();
  await new Promise(r => setTimeout(r, 3000)); // sunucuyu yormamak için sorgular arası kısa bekleme
  for (let i = 0; i < 6; i++) {
    try {
      const r = await fetch(EP, { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded', accept: 'text/tab-separated-values', 'user-agent': 'KadroDuellosu-build/1.0 (football quiz; https://kadroduellosu.vercel.app)' }, body: new URLSearchParams({ query: PFX + body }) });
      const t = await r.text();
      if (!r.ok) throw new Error(r.status + ' ' + t.slice(0, 300));
      const rows = t.split('\n').slice(1).filter(Boolean).map(l => l.split('\t').map(clean));
      console.log(name, rows.length, 'rows', Date.now() - t0, 'ms');
      return rows;
    } catch (e) { console.log(name, 'error', e.message.slice(0, 120)); await new Promise(r => setTimeout(r, 20000 * (i + 1))); }
  }
  throw new Error(name + ' failed');
}
function clean(v) {
  if (!v) return '';
  let m;
  if ((m = v.match(/^<http:\/\/www\.wikidata\.org\/entity\/(Q\d+)>$/))) return m[1];
  if ((m = v.match(/^"(.*)"(?:@[\w-]+|\^\^<[^>]+>)?$/s))) return m[1].replace(/\\"/g, '"').replace(/\\\\/g, '\\');
  return v;
}
const yr = v => { const m = String(v || '').match(/^"?(-?\d{4})/); return m ? +m[1] : null; };

const P = await q('players', `SELECT ?p (MAX(?sl) AS ?s) (MIN(YEAR(?b)) AS ?by) (MAX(?en) AS ?e) (MAX(?tr) AS ?t) (MAX(?mu) AS ?m) WHERE { ${SEL}
  OPTIONAL { ?p rdfs:label ?en FILTER(LANG(?en)="en") } OPTIONAL { ?p rdfs:label ?mu FILTER(LANG(?mu)="mul") } OPTIONAL { ?p rdfs:label ?tr FILTER(LANG(?tr)="tr") } } GROUP BY ?p`);
const A = await q('aliases', `SELECT DISTINCT ?p ?a WHERE { ${SEL} ?p skos:altLabel ?a FILTER(LANG(?a)="en" || LANG(?a)="tr" || LANG(?a)="mul") }`);
const C = await q('clubs', `SELECT DISTINCT ?p ?st ?c ?s ?e WHERE { ${SEL} ?p p:P54 ?st . ?st ps:P54 ?c . OPTIONAL { ?st pq:P580 ?s } OPTIONAL { ?st pq:P582 ?e } }`);
const CL = await q('clubLabels', `SELECT DISTINCT ?c ?l ?tr WHERE { ${SEL} ?p wdt:P54 ?c . ?c rdfs:label ?l FILTER(LANG(?l)="en" || LANG(?l)="mul") OPTIONAL { ?c wdt:P17 ?tr FILTER(?tr = wd:Q43) } }`);
const FE = await q('female', `SELECT DISTINCT ?p WHERE { ${SEL} ?p wdt:P21 wd:Q6581072 }`);
const PO = await q('positions', `SELECT DISTINCT ?p ?l WHERE { ${SEL} ?p wdt:P413 ?x . ?x rdfs:label ?l FILTER(LANG(?l)="en") }`);
const NA = await q('nationality', `SELECT DISTINCT ?p ?l WHERE { ${SEL} { ?p wdt:P27 ?x } UNION { ?p wdt:P1532 ?x } ?x rdfs:label ?l FILTER(LANG(?l)="en") }`);

const clubName = new Map(), turkClub = new Set();
for (const [c, l, tr] of CL) { if (!clubName.has(c)) clubName.set(c, l); if (tr) turkClub.add(c); }
const by = new Map();
for (const [p, sl, b, en0, tr, mu] of P) { const en = en0 || mu; by.set(p, { id: p, sl: +sl || 0, born: yr(b), name: tr || en || '', en: en || '', aliases: [], clubs: [], pos: [], nat: [] }); }
for (const [p, a] of A) { const x = by.get(p); if (x && x.aliases.length < 8 && a.length <= 40 && !x.aliases.includes(a)) x.aliases.push(a); }
for (const [p, st, c, s, e] of C) { const x = by.get(p); if (x && clubName.has(c)) x.clubs.push({ q: c, s: yr(s), e: yr(e) }); }
for (const [p, l] of PO) { const x = by.get(p); if (x && !x.pos.includes(l)) x.pos.push(l); }
for (const [p, l] of NA) { const x = by.get(p); if (x && !x.nat.includes(l)) x.nat.push(l); }

// kontrol: çok bilinen birkaç oyuncu her aşamada var mı
for (const id of ['Q615', 'Q11571', 'Q507815']) { const x = by.get(id); console.log('check', id, x ? JSON.stringify({ n: x.name, sl: x.sl, b: x.born, c: x.clubs.length }) : 'YOK', 'inP', P.some(r => r[0] === id), 'inC', C.some(r => r[0] === id)); }
// kadın futbolcular ayrı bir oyun; bu yarışma erkek futbolu kapsıyor
// 2000 sonrası aktif ve (yeterince bilinen ya da Türkiye'de oynamış) oyuncular
const now = new Date().getFullYear();
const active = x => x.clubs.some(c => { const e = c.e != null ? c.e : (c.s != null ? now : null); return e != null && e >= 2000; }) || (!x.clubs.length && x.born >= 1978);
const female = new Set(FE.map(r => r[0]));
const keep = [...by.values()].filter(x => x.name && !female.has(x.id) && active(x) && (x.sl >= 4 || x.clubs.some(c => turkClub.has(c.q))));
// sözlükler: kulüp/mevki/uyruk adları bir kez yazılır, oyuncular sıra numarasıyla gösterir
const dict = () => { const m = new Map(), a = []; return { a, i: s => { if (!m.has(s)) { m.set(s, a.length); a.push(s); } return m.get(s); } }; };
const DC = dict(), DP = dict(), DN = dict();
const out = keep.sort((a, b) => b.sl - a.sl).map(x => {
  if (x.en && x.en !== x.name && !x.aliases.includes(x.en)) x.aliases.unshift(x.en);
  return [+x.id.slice(1), x.name, x.aliases.slice(0, 8), x.born, x.pos.map(DP.i), x.nat.map(DN.i),
    x.clubs.sort((a, b) => (a.s || 0) - (b.s || 0)).flatMap(c => [DC.i(clubName.get(c.q)), c.s || 0, c.e || 0]), x.sl];
});
const data = { v: 1, built: new Date().toISOString().slice(0, 10), clubs: DC.a, pos: DP.a, nat: DN.a, p: out };
fs.mkdirSync('data', { recursive: true });
fs.writeFileSync('data/players.json', JSON.stringify(data));
console.log('kept', out.length, 'of', by.size, 'players;', DC.a.length, 'clubs; size', fs.statSync('data/players.json').size, 'bytes; turkish-club players', keep.filter(x => x.clubs.some(c => turkClub.has(c.q))).length);
