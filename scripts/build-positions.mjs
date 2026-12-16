// İngilizce Vikipedi bilgi kutusundan ayrıntılı mevki (sağ bek, stoper, ön libero, kanat...) çeker.
// Çıktı: data/positions.json  { "Q615": "Forward / Right winger", ... }
import fs from 'node:fs';
const QL = 'https://qlever.cs.uni-freiburg.de/api/wikidata';
const UA = 'KadroDuellosu-build/1.0 (football quiz; https://kadroduellosu.vercel.app)';
const db = JSON.parse(fs.readFileSync('data/players.json', 'utf8'));
const want = new Set(db.p.map(r => 'Q' + r[0]));
const body = `PREFIX wd: <http://www.wikidata.org/entity/>
PREFIX wdt: <http://www.wikidata.org/prop/direct/>
PREFIX p: <http://www.wikidata.org/prop/>
PREFIX ps: <http://www.wikidata.org/prop/statement/>
PREFIX wikibase: <http://wikiba.se/ontology#>
PREFIX schema: <http://schema.org/>
SELECT ?p ?t WHERE { ?p p:P106/ps:P106 wd:Q937857 ; wikibase:sitelinks ?sl . FILTER(?sl >= 2) ?a schema:about ?p ; schema:isPartOf <https://en.wikipedia.org/> ; schema:name ?t }`;
let rows;
for (let i = 0; i < 5; i++) {
  try {
    const r = await fetch(QL, { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded', accept: 'text/tab-separated-values', 'user-agent': UA }, body: new URLSearchParams({ query: body }) });
    const t = await r.text(); if (!r.ok) throw new Error(r.status + t.slice(0, 200));
    rows = t.split('\n').slice(1).filter(Boolean).map(l => l.split('\t'));
    break;
  } catch (e) { console.log('ql', e.message); await new Promise(r => setTimeout(r, 15000)); }
}
const title = new Map();
for (const [p, t] of rows) {
  const q = (p.match(/(Q\d+)>/) || [])[1]; const tt = (t.match(/^"(.*)"@en$/) || [])[1];
  if (q && tt && want.has(q)) title.set(tt.replace(/\\"/g, '"'), q);
}
console.log('titles', title.size);
// bilgi kutusundaki position= alanını sadeleştir
function posOf(wt) {
  const m = wt.match(/\|\s*position\s*=\s*([^\n]*(?:\n(?![\s]*\|)[^\n]*)*)/i);
  if (!m) return null;
  let v = m[1];
  v = v.replace(/<ref[^>]*\/>/g, '').replace(/<ref[\s\S]*?<\/ref>/g, '').replace(/\{\{\s*(?:nowrap|nobr)\s*\|([^}]*)\}\}/gi, '$1')
    .replace(/\{\{[^}]*\}\}/g, '').replace(/\[\[[^\]|]*\|([^\]]*)\]\]/g, '$1').replace(/\[\[([^\]]*)\]\]/g, '$1')
    .replace(/<br\s*\/?>/gi, ' / ').replace(/<[^>]+>/g, '').replace(/'''?/g, '').replace(/\s+/g, ' ').trim();
  return v.slice(0, 120) || null;
}
const titles = [...title.keys()];
const out = {}; let done = 0, found = 0;
async function batch(ts) {
  const u = 'https://en.wikipedia.org/w/api.php?' + new URLSearchParams({ action: 'query', prop: 'revisions', rvprop: 'content', rvslots: 'main', format: 'json', formatversion: '2', redirects: '1', maxlag: '5', titles: ts.join('|') });
  for (let i = 0; i < 5; i++) {
    try {
      const r = await fetch(u, { headers: { 'user-agent': UA } });
      if (!r.ok) throw new Error('' + r.status);
      const j = await r.json(); if (j.error) throw new Error(j.error.code);
      const red = new Map(); for (const x of [...(j.query.normalized || []), ...(j.query.redirects || [])]) red.set(x.to, x.from);
      for (const pg of j.query.pages || []) {
        let t = pg.title; while (!title.has(t) && red.has(t)) t = red.get(t);
        const q = title.get(t); const wt = pg.revisions && pg.revisions[0].slots.main.content;
        if (q && wt) { const p = posOf(wt); if (p) { out[q] = p; found++; } }
      }
      return;
    } catch (e) { await new Promise(r => setTimeout(r, 5000 * (i + 1))); }
  }
  console.log('batch failed', ts[0]);
}
const B = 50, C = 3; let k = 0;
async function worker() { while (k < titles.length) { const s = titles.slice(k, k += B); await batch(s); done += s.length; if (done % 5000 < B) console.log(done, found); } }
await Promise.all(Array.from({ length: C }, worker));
fs.writeFileSync('data/positions.json', JSON.stringify(out));
console.log('positions', found, 'of', titles.length);
