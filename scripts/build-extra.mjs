// Puanlama için ek ham veri: kulüp dönemlerindeki maç/gol sayıları, kulüplerin ligi/ülkesi/bilinirliği.
// Çıktı: data/raw-extra.json (sadece puan hesaplamak için; oyuna yüklenmez)
import fs from 'node:fs';
const EP = 'https://qlever.cs.uni-freiburg.de/api/wikidata';
const PFX = `PREFIX wd: <http://www.wikidata.org/entity/>
PREFIX wdt: <http://www.wikidata.org/prop/direct/>
PREFIX p: <http://www.wikidata.org/prop/>
PREFIX ps: <http://www.wikidata.org/prop/statement/>
PREFIX pq: <http://www.wikidata.org/prop/qualifier/>
PREFIX wikibase: <http://wikiba.se/ontology#>
PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
`;
const SEL = `?p p:P106/ps:P106 wd:Q937857 ; wikibase:sitelinks ?sl . OPTIONAL { ?p p:P569/ps:P569 ?b } FILTER(?sl >= 2 && (!BOUND(?b) || YEAR(?b) >= 1960))`;
async function q(name, body) {
  const t0 = Date.now();
  await new Promise(r => setTimeout(r, 3000));
  for (let i = 0; i < 6; i++) {
    try {
      const r = await fetch(EP, { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded', accept: 'text/tab-separated-values', 'user-agent': 'KadroDuellosu-build/1.0 (football quiz; https://kadroduellosu.vercel.app)' }, body: new URLSearchParams({ query: PFX + body }) });
      const t = await r.text();
      if (!r.ok) throw new Error(r.status + ' ' + t.slice(0, 300));
      const rows = t.split('\n').slice(1).filter(Boolean).map(l => l.split('\t').map(clean));
      console.log(name, rows.length, 'rows', Date.now() - t0, 'ms');
      return rows;
    } catch (e) { console.log(name, 'error', e.message.slice(0, 200)); await new Promise(r => setTimeout(r, 20000 * (i + 1))); }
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
const out = {};
out.stints = await q('stints', `SELECT ?p ?c ?s ?e ?a ?g WHERE { ${SEL} ?p p:P54 ?st . ?st ps:P54 ?c . OPTIONAL { ?st pq:P580 ?s } OPTIONAL { ?st pq:P582 ?e } OPTIONAL { ?st pq:P1350 ?a } OPTIONAL { ?st pq:P1351 ?g } }`);
out.clubs = await q('clubs', `SELECT ?c (SAMPLE(?l) AS ?lab) (MAX(?cs) AS ?csl) (SAMPLE(?co) AS ?cou) WHERE { { SELECT DISTINCT ?c WHERE { ${SEL} ?p wdt:P54 ?c } } ?c wikibase:sitelinks ?cs . OPTIONAL { ?c rdfs:label ?l FILTER(LANG(?l)="en") } OPTIONAL { ?c wdt:P17 ?co } } GROUP BY ?c`);
out.clubLeague = await q('clubLeague', `SELECT DISTINCT ?c ?lg WHERE { { SELECT DISTINCT ?c WHERE { ${SEL} ?p wdt:P54 ?c } } ?c wdt:P118 ?lg }`);
out.clubType = await q('clubType', `SELECT DISTINCT ?c ?t WHERE { { SELECT DISTINCT ?c WHERE { ${SEL} ?p wdt:P54 ?c } } ?c wdt:P31 ?t }`);
out.typeLabels = await q('typeLabels', `SELECT ?t (SAMPLE(?l) AS ?lab) (COUNT(DISTINCT ?c) AS ?n) WHERE { { SELECT DISTINCT ?c WHERE { ${SEL} ?p wdt:P54 ?c } } ?c wdt:P31 ?t . OPTIONAL { ?t rdfs:label ?l FILTER(LANG(?l)="en") } } GROUP BY ?t`);
out.leagues = await q('leagues', `SELECT ?lg (SAMPLE(?l) AS ?lab) (MAX(?s) AS ?lsl) (SAMPLE(?co) AS ?cou) (SAMPLE(?lv) AS ?lev) WHERE { { SELECT DISTINCT ?lg WHERE { ${SEL} ?p wdt:P54 ?c . ?c wdt:P118 ?lg } } ?lg wikibase:sitelinks ?s . OPTIONAL { ?lg rdfs:label ?l FILTER(LANG(?l)="en") } OPTIONAL { ?lg wdt:P17 ?co } OPTIONAL { ?lg wdt:P3983 ?lv } } GROUP BY ?lg`);
out.countries = await q('countries', `SELECT DISTINCT ?co ?l WHERE { { SELECT DISTINCT ?co WHERE { ${SEL} ?p wdt:P54 ?c . ?c wdt:P17 ?co } } ?co rdfs:label ?l FILTER(LANG(?l)="en") }`);
out.awards = await q('awards', `SELECT ?p ?aw (COUNT(*) AS ?n) WHERE { ${SEL} ?p wdt:P166 ?aw } GROUP BY ?p ?aw`);
out.awardLabels = await q('awardLabels', `SELECT ?aw (SAMPLE(?l) AS ?lab) (COUNT(DISTINCT ?p) AS ?n) WHERE { ${SEL} ?p wdt:P166 ?aw . OPTIONAL { ?aw rdfs:label ?l FILTER(LANG(?l)="en") } } GROUP BY ?aw`);
out.foot = await q('foot', `SELECT DISTINCT ?p ?f WHERE { ${SEL} ?p wdt:P552 ?f }`);
fs.mkdirSync('data', { recursive: true });
fs.writeFileSync('data/raw-extra.json', JSON.stringify(out));
console.log('size', fs.statSync('data/raw-extra.json').size);
