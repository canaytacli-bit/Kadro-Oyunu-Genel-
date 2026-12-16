import fs from 'node:fs';
const EP='https://dbpedia.org/sparql';
async function q(query){for(let i=0;i<3;i++){try{const r=await fetch(EP+'?'+new URLSearchParams({query,format:'application/sparql-results+json'}),{headers:{'user-agent':'KadroDuellosu-build/1.0'}});const t=await r.text();if(!r.ok)throw new Error(r.status+t.slice(0,200));return JSON.parse(t).results.bindings;}catch(e){console.log('err',e.message);await new Promise(r=>setTimeout(r,10000));}}return 'FAIL';}
const out={};
out.sample=await q(`PREFIX dbr:<http://dbpedia.org/resource/> SELECT ?p ?pr ?v WHERE { VALUES ?p { dbr:Lionel_Messi dbr:Gökhan_Gönül dbr:Sergio_Ramos dbr:Hakan_Şükür dbr:Dani_Alves } ?p ?pr ?v FILTER(CONTAINS(STR(?pr),"osition")) }`);
out.page=await q(`SELECT ?p ?x WHERE { ?p <http://dbpedia.org/property/position> ?x } LIMIT 300`);
fs.writeFileSync('data/probe.json',JSON.stringify(out,null,1));
