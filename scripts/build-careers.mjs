// İngilizce Vikipedi bilgi kutusundan kulüp kariyeri (clubsN / yearsN) çeker. Wikidata'daki kulüp geçmişi
// çoğu zaman eksik ya da eski kaldığı için (ör. son transferler) bununla tamamlanır.
// Çıktı: data/careers.json  { "Q335413": [["Q...", "Fenerbahçe S.K. (football)", 2018, 2020], ...] }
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
// bilgi kutusu alanı
function field(wt, name) {
  const m = wt.match(new RegExp('\\|\\s*' + name + '\\s*=([^\\n]*)', 'i'));
  return m ? m[1] : null;
}
const clean = v => v.replace(/<ref[^>]*\/>/g, '').replace(/<ref[\s\S]*?<\/ref>/g, '').replace(/<!--[\s\S]*?-->/g, '');
function years(v) {
  v = clean(v).replace(/\{\{\s*0\s*\}\}/g, '').replace(/&ndash;|–|—|-/g, '–').replace(/\{\{[^}]*\}\}/g, '');
  const m = v.match(/(\d{4})\s*(?:–\s*(\d{4})?)?/); if (!m) return null;
  const s = +m[1], open = /–\s*(?:\d{4})?/.test(v.slice(v.indexOf(m[1]))), e = m[2] ? +m[2] : (open ? 0 : s);
  return [s, e];
}
function club(v) {
  v = clean(v); const m = v.match(/\[\[([^\]|#]+)/); if (m) return m[1].trim();
  const t = v.replace(/\{\{[^}]*\}\}/g, '').replace(/\(loan\)|→|'''?/gi, '').trim(); return t || null;
}
function career(wt) {
  const out = [];
  for (let i = 1; i <= 40; i++) {
    const c = field(wt, 'clubs' + i), y = field(wt, 'years' + i);
    if (c == null) { if (i > 3) break; continue; }
    const cn = club(c), yy = y ? years(y) : null;
    if (cn && yy) out.push([cn, yy[0], yy[1]]);
  }
  return out;
}
const titles = [...title.keys()];
const out = {}; let done = 0, found = 0;
async function api(params) {
  const u = 'https://en.wikipedia.org/w/api.php?' + new URLSearchParams({ format: 'json', formatversion: '2', redirects: '1', maxlag: '5', ...params });
  for (let i = 0; i < 5; i++) {
    try { const r = await fetch(u, { headers: { 'user-agent': UA } }); if (!r.ok) throw new Error('' + r.status); const j = await r.json(); if (j.error) throw new Error(j.error.code); return j; }
    catch (e) { await new Promise(r => setTimeout(r, 5000 * (i + 1))); }
  }
  return null;
}
async function batch(ts) {
  const j = await api({ action: 'query', prop: 'revisions', rvprop: 'content', rvslots: 'main', titles: ts.join('|') });
  if (!j) { console.log('batch failed', ts[0]); return; }
  const red = new Map(); for (const x of [...(j.query.normalized || []), ...(j.query.redirects || [])]) red.set(x.to, x.from);
  for (const pg of j.query.pages || []) {
    let t = pg.title; while (!title.has(t) && red.has(t)) t = red.get(t);
    const q = title.get(t); const wt = pg.revisions && pg.revisions[0].slots.main.content;
    if (q && wt) { const c = career(wt); if (c.length) { out[q] = c; found++; } }
  }
}
const B = 50, C = 3; let k = 0;
async function worker(list, fn) { while (k < list.length) { const s = list.slice(k, k += B); await fn(s); done += s.length; if (done % 5000 < B) console.log(done, found); } }
await Promise.all(Array.from({ length: C }, () => worker(titles, batch)));
// kulüp sayfa adı -> Wikidata Q
const ct = [...new Set(Object.values(out).flatMap(c => c.map(x => x[0])))];
console.log('club titles', ct.length);
const cq = {};
async function cbatch(ts) {
  const j = await api({ action: 'query', prop: 'pageprops', ppprop: 'wikibase_item', titles: ts.join('|') });
  if (!j) return;
  const red = new Map(); for (const x of [...(j.query.normalized || []), ...(j.query.redirects || [])]) red.set(x.to, x.from);
  for (const pg of j.query.pages || []) {
    const q = pg.pageprops && pg.pageprops.wikibase_item; if (!q) continue;
    let t = pg.title; cq[t] = q; while (red.has(t)) { t = red.get(t); cq[t] = q; }
  }
}
k = 0; done = 0;
await Promise.all(Array.from({ length: C }, () => worker(ct, cbatch)));
const res = {};
for (const [q, c] of Object.entries(out)) res[q] = c.map(([t, s, e]) => [cq[t] || '', t, s, e]);
fs.writeFileSync('data/careers.json', JSON.stringify(res));
console.log('careers', found, 'of', titles.length, 'clubs mapped', Object.keys(cq).length);
