import fs from 'node:fs';
const EP='https://dbpedia.org/sparql';
async function q(query){const r=await fetch(EP+'?'+new URLSearchParams({query,format:'application/sparql-results+json'}),{headers:{'user-agent':'KadroDuellosu-build/1.0'}});const t=await r.text();if(!r.ok)throw new Error(r.status+t.slice(0,300));return JSON.parse(t).results.bindings;}
const out={};
out.sample=await q(`PREFIX dbr:<http://dbpedia.org/resource/> SELECT ?p ?pr ?v WHERE { VALUES ?p { dbr:Lionel_Messi dbr:Gökhan_Gönül dbr:Sergio_Ramos dbr:N'Golo_Kanté dbr:Hakan_Şükür dbr:Dani_Alves } ?p ?pr ?v FILTER(CONTAINS(STR(?pr),"osition")) }`);
out.count=await q(`SELECT (COUNT(DISTINCT ?p) AS ?n) WHERE { ?p a <http://dbpedia.org/ontology/SoccerPlayer> ; <http://dbpedia.org/property/position> ?x }`);
out.vals=await q(`SELECT ?x (COUNT(*) AS ?n) WHERE { ?p a <http://dbpedia.org/ontology/SoccerPlayer> ; <http://dbpedia.org/property/position> ?x } GROUP BY ?x ORDER BY DESC(?n) LIMIT 150`);
fs.writeFileSync('data/probe.json',JSON.stringify(out,null,1));
