// İngiltere sürümü Uzman soruları için hangi baş harflerin yeterli cevabı olduğunu hesaplar.
// Kullanım: node scripts/uk-harfler.mjs   (çıktıyı uk.js içindeki UK_HARF'a yapıştırın)
import fs from 'fs';
const html=fs.readFileSync('index.html','utf8');
const grab=re=>{const m=html.match(re);if(!m)throw new Error('bulunamadı: '+re);return m[0];};
const ctx={};
new Function('ctx',grab(/const LG_STOP=[^\n]*/)+'\n'+grab(/function lgKey[\s\S]*?\n  return [^\n]*\}/)+'\n'+grab(/const LG_CLUBS=\{[\s\S]*?\n\};/)+'\n'+grab(/const SAM=[^\n]*/)+'\n'+grab(/const AFR=[^\n]*/)+
  '\nObject.keys(LG_CLUBS).forEach(k=>LG_CLUBS[k]=new Set(LG_CLUBS[k].split("|")));ctx.lgKey=lgKey;ctx.LG=LG_CLUBS;ctx.SAM=SAM;ctx.AFR=AFR;')(ctx);
function normN(x){return String(x||'').toLocaleLowerCase('tr').normalize('NFD').replace(/[\u0300-\u036f]/g,'').replace(/ı/g,'i').replace(/ø/g,'o').replace(/ß/g,'ss').replace(/[^a-z0-9 ]/g,' ').trim();}
globalThis.normN=normN;
const d=JSON.parse(fs.readFileSync('data/players.json','utf8'));
const R=new Map(JSON.parse(fs.readFileSync('data/ratings.json','utf8')).r.map(x=>[x[0],x[1]]));
const B5=['manchester united','manchester city','chelsea','arsenal','liverpool'];
const P=d.p.map(r=>{const clubs=[];for(let i=0;i<r[6].length;i+=3)clubs.push({c:d.clubs[r[6][i]],s:r[6][i+1],e:r[6][i+2]});return {name:r[1],aliases:r[2],nat:r[5].map(i=>normN(d.nat[i])),clubs,g:R.get(r[0])||0};});
const end=c=>c.e!=null?c.e:(c.s!=null?2026:null);
const inSet=(p,set)=>p.clubs.some(c=>set.has(ctx.lgKey(c.c))&&end(c)>=2000);
const lg=(p,b)=>inSet(p,ctx.LG[b]);
const b5=p=>p.clubs.some(c=>B5.includes(ctx.lgKey(c.c))&&!/futbol|^a f c/.test(normN(c.c))&&end(c)>=2000);
const nat=(p,k)=>p.nat.includes(k)||(k==='netherlands'&&p.nat.includes('kingdom of the netherlands'));
const T={PLSA:[p=>lg(p,1),p=>p.nat.some(n=>ctx.SAM.has(n))],PLAF:[p=>lg(p,1),p=>p.nat.some(n=>ctx.AFR.has(n))],PLFR:[p=>lg(p,1),p=>nat(p,'france')],
  PLES:[p=>lg(p,1),p=>nat(p,'spain')],PLNL:[p=>lg(p,1),p=>nat(p,'netherlands')],LLBA:[p=>lg(p,2),p=>nat(p,'brazil')||nat(p,'argentina')],
  SABA:[p=>lg(p,4),p=>nat(p,'brazil')||nat(p,'argentina')],LLFR:[p=>lg(p,2),p=>nat(p,'france')],
  L3BR:[p=>[1,2,4].filter(b=>lg(p,b)).length>=2,p=>nat(p,'brazil')],B5FR:[b5,p=>nat(p,'france')],B5SA:[b5,p=>p.nat.some(n=>ctx.SAM.has(n))],B5AF:[b5,p=>p.nat.some(n=>ctx.AFR.has(n))]};
const out={};
for(const [k,[a,b]] of Object.entries(T)){const L=P.filter(p=>p.g>=70&&a(p)&&b(p));const cnt={};
  for(const p of L){const s=new Set();for(const n of [p.name,...p.aliases.slice(0,4)]){const w=normN(n.replace(/\(.*?\)/g,'')).split(/\s+/).filter(Boolean);if(!w.length)continue;s.add(w[0][0].toUpperCase());s.add(w[w.length-1][0].toUpperCase());}
    s.forEach(x=>cnt[x]=(cnt[x]||0)+1);}
  out[k]=Object.keys(cnt).filter(x=>/[A-Z]/.test(x)&&cnt[x]>=12).sort().join('');console.error(k,L.length,out[k]);}
console.log(JSON.stringify(out));
