// =====================================================================
// İNGİLTERE (PREMIER LİG) SÜRÜMÜ — uk.js
// Ana oyundan (index.html) sonra yüklenir. Telefonun dili Türkçe değilse KD_REGION='uk' olur
// (bkz. i18n.js) ve sorular Premier Lig odaklı havuzdan gelir; Süper Lig sorusu çıkmaz.
// Sorular veritabanına TÜRKÇE yazılır (her iki sürüm de aynı metni kontrol edebilsin);
// İngilizce oyuncu ekranda i18n-en.js'teki karşılığını görür.
// 5 büyük kulüp (kullanıcı kuralı): 2000 sonrası en az 2 kez Premier Lig şampiyonu olanlar.
// =====================================================================
// index.html'deki ana kod bir { } bloğunun içinde olduğundan değişkenlerine dışarıdan erişilemez.
// Bu yüzden aşağıdaki fonksiyon, ana bloğun sonunda eval ile o bloğun İÇİNDE çalıştırılır.
window.KD_UK_INIT=function(){
window.KD_DBG=()=>({S,SORU_HAVUZU,DEMO_QS,levelKisit,randKisit,wdRuleLv,wdGet});
(function(){
const B5=[{n:'Manchester United',loc:"Manchester United'da",k:'manchester united'},{n:'Manchester City',loc:"Manchester City'de",k:'manchester city'},
  {n:'Chelsea',loc:"Chelsea'de",k:'chelsea'},{n:'Arsenal',loc:"Arsenal'de",k:'arsenal'},{n:'Liverpool',loc:"Liverpool'da",k:'liverpool'}];
const PL_DIGER=[{n:'Tottenham Hotspur',loc:"Tottenham Hotspur'da",k:'tottenham hotspur'},{n:'Everton',loc:"Everton'da",k:'everton'},{n:'Newcastle United',loc:"Newcastle United'da",k:'newcastle united'},
  {n:'Aston Villa',loc:"Aston Villa'da",k:'aston villa'},{n:'West Ham United',loc:"West Ham United'da",k:'west ham united'},{n:'Leicester City',loc:"Leicester City'de",k:'leicester city'}];
const B5_TXT='(Manchester United, Manchester City, Chelsea, Arsenal, Liverpool)';
const PL_ULKE=[["Fransız","france"],["Brezilyalı","brazil"],["Arjantinli","argentina"],["İspanyol","spain"],["Hollandalı","netherlands"],["Portekizli","portugal"],["Alman","germany"],["Belçikalı","belgium"]];
const BRIT=new Set(['england','united kingdom','wales','scotland','northern ireland','united kingdom of great britain and ireland']);
// kulüp eşleşmesi: lig anahtarı aynı olmalı (Arsenal Tula, Arsenal de Sarandí, Liverpool Montevideo sayılmaz)
function ukPlayed(P,key,y){return P.clubs.some(c=>{if(lgKey(c.c)!==key||/futbol|^a f c/.test(normN(c.c)))return false;const e=c.e!=null?c.e:(c.s!=null?YEAR_NOW:null);return e!=null&&e>=y;});}
function b5Count(P){return B5.filter(c=>ukPlayed(P,c.k,2000)).length;}
function engNT(P){return P.clubs.some(c=>{const n=clubN(c.c);if(!/^england/.test(n)||!/national/.test(n)||BAD_TEAM.test(n)||/\bc\b|semi|amateur/.test(n))return false;const e=c.e!=null?c.e:YEAR_NOW;return e>=2000;});}
function brit(P){if(!P.nat.length)return null;return P.nat.some(n=>BRIT.has(normN(n)));}
const plP=P=>lgPlayed(P,1);
function lg3Count(P){return [lgPlayed(P,1),lgPlayed(P,2),lgPlayed(P,4)].filter(Boolean).length;}
const GRUP={'Brezilyalı':P=>natIs(P,'brazil'),'Arjantinli':P=>natIs(P,'argentina'),'Brezilyalı ya da Arjantinli':P=>natIs(P,'brazil')||natIs(P,'argentina'),
  'Güney Amerikalı':P=>!!wdNatIn(P,SAM),'Afrikalı':P=>!!wdNatIn(P,AFR),'Fransız':P=>natIs(P,'france'),'İspanyol':P=>natIs(P,'spain'),'Hollandalı':P=>natIs(P,'netherlands'),
  'İngiliz':P=>natIs(P,'england')};
const LG3='en az 2 büyük ligde (Premier Lig, La Liga, Serie A)';
function scope(x){
  if(x===LG3)return P=>lg3Count(P)>=2;
  if(x==='5 büyük kulüpte '+B5_TXT)return P=>b5Count(P)>0;
  if(x==="Premier Lig'de")return plP;if(x==="La Liga'da")return P=>lgPlayed(P,2);if(x==="Serie A'da")return P=>lgPlayed(P,4);
  const c=B5.concat(PL_DIGER).find(c=>c.loc===x);if(c)return P=>ukPlayed(P,c.k,2000);
  return null;}
// ---- kısıt kontrolü (her iki sürümde de çalışır: Türk oyuncu da İngiliz sorusu alan maça davet edilebilir)
function wdRuleUK(P,typed){const k=S.kisit;let m;
  if(!/Manchester|Chelsea|Arsenal|Liverpool|Tottenham|Everton|Newcastle|Aston Villa|West Ham|Leicester|İngiltere|İngiliz|Britanyalı|Premier Lig|La Liga|Serie A/.test(k))return undefined;
  if((m=k.match(/^2000 sonrası (.+?) oynamış, adı ya da soyadı (\S) harfiyle başlayan (.+?) futbolcular$/))){const sc=scope(m[1]),gr=GRUP[m[3]];
    if(sc&&gr){if(!wdLetter(P,typed,m[2])||!sc(P))return false;if(!P.nat.length)return null;return gr(P);}}
  if((m=k.match(/^2000 sonrası (.+?) oynamış, adı ya da soyadı (\S) harfiyle başlayan futbolcular$/))){const sc=scope(m[1]);if(sc)return wdLetter(P,typed,m[2])&&sc(P);}
  if((m=k.match(/^2000 sonrası (.+?) oynamış futbolcular$/))){const c=B5.concat(PL_DIGER).find(c=>c.loc===m[1]);if(c)return ukPlayed(P,c.k,2000);}
  if((m=k.match(/^2000 sonrası (.+?) oynamış, Britanyalı olmayan futbolcular$/))){const c=B5.find(c=>c.loc===m[1]);if(c){if(!ukPlayed(P,c.k,2000))return false;const b=brit(P);return b===null?null:!b;}}
  if((m=k.match(/^2000 sonrası (.+?) oynamış İngiliz futbolcular$/))){const c=B5.find(c=>c.loc===m[1]);if(c){if(!ukPlayed(P,c.k,2000))return false;if(!P.nat.length)return null;return natIs(P,'england');}}
  if((m=k.match(/^2000 sonrası 5 büyük kulüpten \(.*?\) en az (ikisinde|üçünde) oynamış futbolcular$/)))return b5Count(P)>=(m[1]==='ikisinde'?2:3);
  if(/^2000 sonrası İngiltere A Milli Takımı'nda oynamış futbolcular$/.test(k))return engNT(P);
  if((m=k.match(/^2000 sonrası İngiltere A Milli Takımı'nda oynamış, adı ya da soyadı (\S) harfiyle başlayan futbolcular$/)))return wdLetter(P,typed,m[1])&&engNT(P);
  if(/^2000 sonrası İngiltere A Milli Takımı'nda oynamış ama 5 büyük kulüpten \(.*?\) hiçbirinde oynamamış futbolcular$/.test(k))return b5Count(P)>0?false:engNT(P);
  if(/^2000 sonrası Premier Lig'de oynamış, 5 büyük kulüpte \(.*?\) hiç oynamamış futbolcular$/.test(k))return b5Count(P)>0?false:plP(P);
  if((m=k.match(/^2000 sonrası Premier Lig'de oynamış (\S+) futbolcular$/))){const u=PL_ULKE.find(x=>x[0]===m[1]);if(u){if(!plP(P))return false;if(!P.nat.length)return null;return natIs(P,u[1]);}}
  if((m=k.match(/^2000 sonrası hem Premier Lig'de hem (La Liga'da|Serie A'da) oynamış futbolcular$/)))return plP(P)&&lgPlayed(P,LGBIT[m[1]]);
  if(/^2000 sonrası 5 büyük kulüpte \(.*?\) oynamış, Şampiyonlar Ligi kazanmış futbolcular$/.test(k))return b5Count(P)>0&&!!(P.tg&&P.tg[2]);
  if((m=k.match(/^2000 sonrası hem (.+?) hem (.+?) oynamış futbolcular$/))){const a=B5.find(c=>c.n===m[1]),b=B5.find(c=>c.loc===m[2]);if(a&&b)return ukPlayed(P,a.k,2000)&&ukPlayed(P,b.k,2000);}
  return undefined;}
const _wdRuleLv=wdRuleLv;
wdRuleLv=function(P,typed){const r=wdRuleUK(P,typed);return r!==undefined?r:_wdRuleLv(P,typed);};

if(window.KD_REGION!=='uk')return;
// =====================================================================
// Buradan sonrası yalnızca İngiltere sürümünde çalışır
// =====================================================================
const UK_HAVUZ={
  kolay:[
    "2000 sonrası {b5} oynamış futbolcular",
    "2000 sonrası {b5} oynamış futbolcular",
    "2000 sonrası {b5} oynamış futbolcular",
    "2000 sonrası {b5} oynamış, Britanyalı olmayan futbolcular",
    "2000 sonrası {b5} oynamış İngiliz futbolcular",
    "2000 sonrası 5 büyük kulüpten "+B5_TXT+" en az ikisinde oynamış futbolcular",
    "2000 sonrası 5 büyük kulüpten "+B5_TXT+" en az ikisinde oynamış futbolcular",
    "2000 sonrası İngiltere A Milli Takımı'nda oynamış futbolcular",
    "2000 sonrası İngiltere A Milli Takımı'nda oynamış, adı ya da soyadı {harf} harfiyle başlayan futbolcular",
    "2000 sonrası Premier Lig'de oynamış, adı ya da soyadı {harf} harfiyle başlayan futbolcular",
    "2000 sonrası Premier Lig'de oynamış, adı ya da soyadı {harf} harfiyle başlayan futbolcular",
    "2000 sonrası Premier Lig'de oynamış, 5 büyük kulüpte "+B5_TXT+" hiç oynamamış futbolcular",
    "2000 sonrası Premier Lig'de oynamış {ulkePL} futbolcular",
    "2000 sonrası Premier Lig'de oynamış {ulkePL} futbolcular",
    "2000 sonrası {lig2} oynamış futbolcular",
    "2000 sonrası Premier Lig'de oynamış Afrikalı futbolcular",
  ],
  orta:[
    "2000 sonrası hem {b5Ad} hem {b52} oynamış futbolcular",
    "2000 sonrası hem {b5Ad} hem {b52} oynamış futbolcular",
    "2000 sonrası {b5} oynamış, adı ya da soyadı {harf} harfiyle başlayan futbolcular",
    "2000 sonrası {b5} oynamış, adı ya da soyadı {harf} harfiyle başlayan futbolcular",
    "2000 sonrası hem Premier Lig'de hem {lig2} oynamış futbolcular",
    "2000 sonrası 5 büyük kulüpten "+B5_TXT+" en az üçünde oynamış futbolcular",
    "2000 sonrası 5 büyük kulüpte "+B5_TXT+" oynamış, Şampiyonlar Ligi kazanmış futbolcular",
    "2000 sonrası {pld} oynamış futbolcular",
    "2000 sonrası İngiltere A Milli Takımı'nda oynamış ama 5 büyük kulüpten "+B5_TXT+" hiçbirinde oynamamış futbolcular",
    "2000 sonrası aktif oynamış, hiç Dünya Kupası kazanmamış futbolcular",
    "2000 sonrası aktif oynamış, hiç Şampiyonlar Ligi kazanmamış futbolcular",
    "{donem}, adı ya da soyadı {harf} harfiyle başlayan futbolcular",
    "2000 sonrası {lig2} oynamış, adı ya da soyadı {harf} harfiyle başlayan futbolcular",
    "2000 sonrası Premier Lig'de oynamış Güney Amerikalı futbolcular",
  ],
  uzman:[
    {t:"2000 sonrası Premier Lig'de oynamış, adı ya da soyadı {harf} harfiyle başlayan Güney Amerikalı futbolcular",h:"@PLSA"},
    {t:"2000 sonrası Premier Lig'de oynamış, adı ya da soyadı {harf} harfiyle başlayan Afrikalı futbolcular",h:"@PLAF"},
    {t:"2000 sonrası Premier Lig'de oynamış, adı ya da soyadı {harf} harfiyle başlayan Fransız futbolcular",h:"@PLFR"},
    {t:"2000 sonrası Premier Lig'de oynamış, adı ya da soyadı {harf} harfiyle başlayan İspanyol futbolcular",h:"@PLES"},
    {t:"2000 sonrası Premier Lig'de oynamış, adı ya da soyadı {harf} harfiyle başlayan Hollandalı futbolcular",h:"@PLNL"},
    {t:"2000 sonrası La Liga'da oynamış, adı ya da soyadı {harf} harfiyle başlayan Brezilyalı ya da Arjantinli futbolcular",h:"@LLBA"},
    {t:"2000 sonrası Serie A'da oynamış, adı ya da soyadı {harf} harfiyle başlayan Brezilyalı ya da Arjantinli futbolcular",h:"@SABA"},
    {t:"2000 sonrası La Liga'da oynamış, adı ya da soyadı {harf} harfiyle başlayan Fransız futbolcular",h:"@LLFR"},
    {t:"2000 sonrası "+LG3+" oynamış, adı ya da soyadı {harf} harfiyle başlayan Brezilyalı futbolcular",h:"@L3BR"},
    {t:"2000 sonrası 5 büyük kulüpte "+B5_TXT+" oynamış, adı ya da soyadı {harf} harfiyle başlayan Fransız futbolcular",h:"@B5FR"},
    {t:"2000 sonrası 5 büyük kulüpte "+B5_TXT+" oynamış, adı ya da soyadı {harf} harfiyle başlayan Güney Amerikalı futbolcular",h:"@B5SA"},
    {t:"2000 sonrası 5 büyük kulüpte "+B5_TXT+" oynamış, adı ya da soyadı {harf} harfiyle başlayan Afrikalı futbolcular",h:"@B5AF"},
    "2000 sonrası hem Premier Lig'de hem La Liga'da hem Serie A'da oynamış futbolcular",
  ]
};
// her uzman sorusu için veritabanında yeterli cevabı olan harfler (scripts/uk-harfler.mjs ile hesaplandı)
const UK_HARF={"PLSA":"ABCDEFGHJLMNPRSTV","PLAF":"ABCDEFGHIJKLMNOPRSTVWY","PLFR":"ABCDEFGHIJKLMNOPRSTWY","PLES":"ABCDEFGIJLMNOPRSTV","PLNL":"ABDEGJKLMRW","LLBA":"ABCDEFGHIJLMNOPRSTVW","SABA":"ABCDEFGHJLMNPRSTV","LLFR":"ABCDEFGHJKLMNPRSTY","L3BR":"ACFJLMPRS","B5FR":"ABCDGMS","B5SA":"ACDEFGJLMPRS","B5AF":"ABCDEGKMNST"};
UK_HAVUZ.uzman.forEach(e=>{if(e.h&&e.h[0]==='@')e.h=UK_HARF[e.h.slice(1)]||'ABCDMS';});
window.UK_HAVUZ=UK_HAVUZ;
// Türk havuzunun yerine İngiltere havuzu (SORU_HAVUZU sabit nesne, içi değiştirilebilir)
Object.keys(UK_HAVUZ).forEach(k=>{SORU_HAVUZU[k]=UK_HAVUZ[k];});
function fill(tpl,hs){const a=pick(B5),b=pick(B5.filter(x=>x!==a));
  return tpl.replace('{b5Ad}',a.n).replace('{b5}',a.loc).replace('{b52}',b.loc).replace('{pld}',pick(PL_DIGER).loc)
    .replace('{harf}',pick(hs)).replace('{donem}',pick(ERAS)).replace('{lig2}',pick(["La Liga'da","Serie A'da"])).replace('{ulkePL}',pick(PL_ULKE)[0]);}
levelKisit=function(lv){const L=UK_HAVUZ[lv];if(!L)return randKisit();const e0=pick(L),tpl=typeof e0==='string'?e0:e0.t,hs=e0&&e0.h?e0.h.split(''):LETTERS;return fill(tpl,hs);};
// Karışık ve Tek Kişilik: Kolay + Normal karışık (Uzman puanla açılır, buraya girmez)
randKisit=function(){return fill(pick(Math.random()<.5?UK_HAVUZ.kolay:UK_HAVUZ.orta),LETTERS);};
bigKisit=randKisit;
// ---- Demo: hep aynı 4 kulüp sorusu, yerleşik oyuncu listesiyle (yapay zekâ yok)
const UK_DEMO={
  "Arsenal":"Mesut Özil|A|88;Thierry Henry|F|92;Robin van Persie|F|89;Lukas Podolski|F|87;Olivier Giroud|F|89;Cesc Fàbregas|M|90;Dennis Bergkamp|A|88;Raheem Sterling|W|88;Alexis Sánchez|F|89;Petr Čech|G|88;Henrih Mhitaryan|M|87;Ashley Cole|L|88;David Luiz|C|86;Pierre-Emerick Aubameyang|F|88;Patrick Vieira|D|89;Wojciech Szczęsny|G|87;Aaron Ramsey|M|86;Bukayo Saka|W|86;Mikel Arteta|M|82;Emmanuel Adebayor|F|86;Andrey Arşavin|W|84;Kai Havertz|A|86;Theo Walcott|F|83;Jens Lehmann|G|86;Per Mertesacker|C|86;Fredrik Ljungberg|MW|85;Davor Šuker|F|88;Samir Nasri|A|84;Declan Rice|D|87;Shkodran Mustafi|C|82;Martin Ødegaard|A|85;Thomas Vermaelen|C|85;Santi Cazorla|M|86;Danny Welbeck|F|83;Bacary Sagna|R|87;Emiliano Martínez|G|84;Willian Borges da Silva|W|86;Nicklas Bendtner|F|82;Jack Wilshere|M|83;Tomáš Rosický|A|84;Kepa Arrizabalaga|G|81;Granit Xhaka|D|87;Kolo Touré|C|87;Gabriel Jesus|F|87;Takuma Asano|F|79;Giovanni van Bronckhorst|L|88;Robert Pires|W|87;Carlos Vela|F|81;William Gallas|C|88;David Ospina|G|82;Viktor Gyökeres|F|84;Serge Gnabry|W|87;Mikel Merino|F|82;Alex Oxlade-Chamberlain|M|83;Jun'ichi Inamoto|M|80;Nacho Monreal|C|84;Héctor Bellerín|R|81;Gervinho|F|84;Łukasz Fabiański|G|80;Alexandre Lacazette|F|85;Laurent Koscielny|C|85;Sokratis Papastathopoulos|C|84;Stephan Lichtsteiner|R|87;José Antonio Reyes|W|83;Gilberto Silva|D|87;Sol Campbell|C|86;Emmanuel Petit|D|86;Bernd Leno|G|83;Ryo Miyaichi|W|64;Jorginho|D|86;Gabriel Martinelli|F|83;Norberto Murara Neto|G|79;Sead Kolašinac|C|82;Gaël Clichy|L|83;Oleksandr Zinçenko|L|83;David Raya|G|83;Alex Iwobi|M|85;Takehiro Tomiyasu|C|81;Kieran Gibbs|L|79;Nwankwo Kanu|F|84;Manuel Almunia|G|81;Dani Ceballos|M|82;Eduardo da Silva|F|80;Philippe Senderos|C|80;Aliaksandr Hleb|A|83;Alexandre Song|D|83;Mathieu Debuchy|R|79;David Seaman|G|87;William Saliba|C|82;Noni Madueke|W|82;Lucas Torreira|D|81;Marc Overmars|W|87;Tony Adams|C|87;Leandro Trossard|F|83;Thomas Partey|D|84;Abou Diaby|M|81;Sylvain Wiltord|W|87;Eberechi Eze|A|82;Sebastian Larsson|M|84;Denis Suárez|M|80;Lassana Diarra|D|85;Bruno Guimarães|M|81;Folarin Balogun|F|75;Yosi Benayun|M|85;Mathieu Flamini|M|82;Nicolas Pépé|F|81;Cédric Soares|LR|77;Martín Zubimendi|D|81;Matthew Upson|C|79;Kim Källström|M|82",
  "Chelsea":"Muhammed Salah|W|90;Frank Lampard|M|89;George Weah|F|88;Kevin De Bruyne|A|87;Eden Hazard|W|88;Arjen Robben|W|89;Didier Drogba|F|88;Fernando Torres|F|89;Samuel Eto'o|F|90;Olivier Giroud|F|89;Romelu Lukaku|F|88;Andriy Şevçenko|F|91;Thibaut Courtois|G|90;Cesc Fàbregas|M|90;Michael Ballack|M|88;John Terry|C|88;Didier Deschamps|D|87;Hernán Crespo|F|85;N'Golo Kanté|D|86;Jordan Henderson|M|89;Raheem Sterling|W|88;Gonzalo Higuaín|F|90;Juan Mata|A|85;Thiago Emiliano da Silva|C|89;Petr Čech|G|88;Ashley Cole|L|88;David Luiz|C|86;Pierre-Emerick Aubameyang|F|88;Diego Costa|F|84;Álvaro Morata|F|88;Deco|M|88;Nicolas Anelka|F|88;André Schürrle|F|83;Radamel Falcao|F|86;Kai Havertz|A|86;Mikel John Obi|D|86;César Azpilicueta|LR|86;Antonio Rüdiger|C|90;Michael Essien|M|84;Branislav Ivanović|LR|87;Ricardo Quaresma|W|86;Cole Palmer|A|84;Danny Welbeck|F|83;Emiliano Martínez|G|84;Ricardo Carvalho|C|86;Willian Borges da Silva|W|86;Marcel Desailly|C|88;Timo Werner|F|85;Mateo Kovačić|M|88;Oscar dos Santos Emboaba Junior|A|85;João Félix|A|84;Kepa Arrizabalaga|G|81;Alexandre Pato|F|83;Jadon Sancho|W|82;Hakim Ziyech|W|82;Enzo Fernández|M|86;Pedro Rodríguez Ledesma|W|88;Claude Makelélé|D|89;Gary Cahill|C|86;Raul Meireles|M|84;Florent Malouda|W|85;Marc Cucurella|L|85;Daniel Sturridge|F|83;Christian Pulisic|W|87;Yuriy Jirkov|L|80;William Gallas|C|88;Andreas Christensen|C|85;Salomon Kalou|F|86;Filipe Luís Kasmirski|L|84;Mason Mount|M|83;Marko Marin|A|78;Glen Johnson|R|85;Nemanja Matić|D|86;Reece James|R|82;Juan Sebastián Verón|M|85;Juan Guillermo Cuadrado|W|86;Claudio Pizarro|F|88;Paulo Ferreira|LR|83;Joe Cole|A|84;Ross Barkley|M|80;Mark Schwarzer|G|84;Eiður Guðjohnsen|F|87;Emmanuel Petit|D|86;Victor Moses|W|80;Kalidou Koulibaly|C|85;Jorginho|D|86;Adrian Mutu|A|84;Denis Zakaria|D|80;Mario Pašalić|M|84;Christian Panucci|R|87;Ben Chilwell|L|79;Michy Batshuayi|F|81;Noni Madueke|W|82;Gianfranco Zola|A|85;Khalid Boulahrouz|C|77;Robert Green|G|79;Kurt Zouma|C|80;Thorgan Hazard|A|80;Saúl Ñíguez|M|82;Nathan Aké|C|84;Ramires|D|85;Wayne Bridge|L|82;Marcos Alonso Mendoza|C|83;Scott Parker|M|81;Christopher Nkunku|M|82;Asmir Begović|G|82;Lassana Diarra|D|85;Yosi Benayun|M|85;Shaun Wright-Phillips|W|83;Roberto Di Matteo|M|83",
  "Liverpool":"Luis Suárez|F|93;Muhammed Salah|W|90;Steven Gerrard|M|89;Sadio Mané|W|88;Mario Balotelli|F|84;Fernando Torres|F|89;Xabi Alonso|M|91;Michael Owen|F|91;Jordan Henderson|M|89;Philippe Coutinho|A|87;Raheem Sterling|W|88;Pepe Reina|G|86;Virgil van Dijk|C|88;Alisson|G|88;Javier Mascherano|C|89;Diogo Jota|F|85;Roberto Firmino|A|87;Álvaro Arbeloa|LR|86;Xherdan Shaqiri|W|84;Nicolas Anelka|F|88;Dejan Lovren|C|85;Takumi Minamino|A|81;Wataru Endō|D|82;Dirk Kuyt|MW|88;Jamie Carragher|C|87;Thiago Alcántara|M|86;Robbie Keane|F|86;Divock Origi|F|81;Trent Alexander-Arnold|R|86;James Milner|LR|87;Maxi Rodríguez|W|85;Cody Gakpo|F|86;Kolo Touré|C|87;Alexander Isak|F|83;Emre Can|D|85;Federico Chiesa|F|84;Luis Díaz|W|87;Raul Meireles|M|84;Milan Baroš|F|84;Daniel Sturridge|F|83;Ryan Babel|W|84;Jari Litmanen|A|83;Alexis Mac Allister|M|86;Nuri Şahin|M|82;Florian Wirtz|A|83;Simon Mignolet|G|84;Peter Crouch|F|87;John Arne Riise|L|87;Alex Oxlade-Chamberlain|M|83;Ibrahima Konaté|C|83;Georginio Wijnaldum|M|88;Daniel Agger|C|85;Glen Johnson|R|85;Andrew Robertson|L|87;Joe Cole|A|84;Martin Škrtel|C|87;Iago Aspas|F|83;Dominik Szoboszlai|M|86;Fábio Tavares|D|85;Emile Heskey|F|86;Djibril Cissé|F|82;Victor Moses|W|80;Adam Lallana|A|82;Bradley Barcola|F|82;Andy Carroll|F|79;Darwin Núñez|F|85;Jerzy Dudek|G|84;Alberto Aquilani|M|82;Sami Hyypiä|C|87;Ryan Gravenberch|D|85;Ronald Araújo|C|84;Loris Karius|G|78;Arthur Melo|M|81;Alberto Moreno|L|80;Joe Gomez|C|81;Harry Kewell|F|83;Joël Matip|C|82;Craig Bellamy|F|84;Stewart Downing|W|81;Christian Benteke|F|83;Naby Keïta|M|82;Yosi Benayun|M|85;Lucas Leiva|D|83;Mamadou Sakho|C|82;Joe Allen|M|83;Fernando Morientes|F|86;Suso|A|81;Nathaniel Clyne|R|81;Christian Poulsen|D|83;Sebastián Coates|C|80;Péter Gulácsi|G|81;Robbie Fowler|F|86;Albert Riera|W|79;Brad Friedel|G|82;Fabio Borini|A|80;Boudewijn Zenden|M|84;Abel Hernández|F|79;Jeremie Frimpong|R|80;Alex Manninger|G|79;Andriy Voronin|F|82;Steve Finnan|R|85;José Enrique Sánchez|L|80;Martin Kelly|C|77;Scott Carson|G|75;Rickie Lambert|F|76;Harvey Elliott|A|77;El-Hadji Diouf|F|82;Giorgi Mamardaşvili|G|81;Hugo Ekitike|F|78;Christian Ziege|MW|87",
  "Manchester United":"Cristiano Ronaldo|F|96;David Beckham|MW|89;Zlatan Ibrahimović|F|91;Wayne Rooney|F|89;Robin van Persie|F|89;Paul Pogba|M|88;Gerard Piqué|C|91;Romelu Lukaku|F|88;Ryan Giggs|MW|87;Marcus Rashford|F|88;Diego Forlán|F|89;Edinson Cavani|F|88;Ángel Di María|W|89;David de Gea|G|87;Michael Owen|F|91;Casemiro|D|89;Nemanja Vidić|C|86;Edwin van der Sar|G|88;Raphaël Varane|C|89;Bastian Schweinsteiger|M|89;Ruud van Nistelrooy|F|89;Carlos Tévez|F|88;Juan Mata|A|85;Alexis Sánchez|F|89;Rio Ferdinand|C|87;Henrih Mhitaryan|M|87;Víctor Valdés|G|88;Nani|W|85;Harry Maguire|C|85;Paul Scholes|M|88;Bruno Fernandes|A|88;Ashley Young|W|83;Michael Carrick|M|85;Shinji Kagawa|A|84;Javier Hernández Balcázar|F|87;Memphis Depay|F|86;Patrice Évra|L|88;Christian Eriksen|A|86;Park Ji-Sung|MW|85;Radamel Falcao|F|86;Ole Gunnar Solskjær|F|85;Luke Shaw|L|83;Antonio Valencia|W|85;Gary Neville|R|89;Danny Welbeck|F|83;Sergio Romero|G|79;Roy Keane|D|86;Fabien Barthez|G|88;Phil Jones|D|81;Marouane Fellaini|M|85;Dimitar Berbatov|F|87;Chris Smalling|C|83;Jadon Sancho|W|82;Marcos Rojo|C|81;Daley Blind|C|85;Henrik Larsson|F|84;Laurent Blanc|C|87;Tim Howard|G|83;Anthony Martial|F|83;Matthijs de Ligt|C|86;John O'Shea|D|86;Mason Mount|M|83;Jesse Lingard|A|81;Youri Tielemans|M|83;Darren Fletcher|M|84;Nemanja Matić|D|86;Juan Sebastián Verón|M|85;Ander Herrera|M|83;Owen Hargreaves|D|84;Rafael Pereira da Silva|R|80;André Onana|G|84;Teddy Sheringham|F|86;Jonny Evans|C|83;Scott McTominay|M|86;Lisandro Martínez|C|82;Matteo Darmian|LR|85;Tomasz Kuszczak|G|80;Anderson Luís de Abreu Oliveira|M|80;Wes Brown|C|83;Tom Cleverley|M|78;Ben Foster|G|75;Kobbie Mainoo|M|81;Andrew Cole|F|85;Wout Weghorst|F|80;Matheus Cunha|A|81;Victor Lindelöf|C|85;Louis Saha|F|82;Gabriel Heinze|C|84;Sofyan Amrabat|D|80;Dwight Yorke|F|84;Noussair Mazraoui|C|78;Diogo Dalot|LR|83;Mason Greenwood|F|80;Jaap Stam|C|85;Phil Neville|LR|85;Darron Gibson|M|77;Marcel Sabitzer|A|84;Antony Matheus dos Santos|W|80;Benjamin Šeško|F|82;Ron-Robert Zieler|G|75;Amad Diallo|W|82;Alejandro Garnacho|W|82;Morgan Schneiderlin|D|78;Adnan Januzaj|W|78;Fábio Pereira da Silva|LR|74;Anders Lindegaard|G|64;Wilfried Zaha|W|82;Fred|M|84;Mikaël Silvestre|C|85;Eric Bailly|C|80"
};
DEMO_QS.splice(0,DEMO_QS.length,...Object.keys(UK_DEMO).map(c=>"2000 sonrası "+B5.find(x=>x.n===c).loc+" oynamış futbolcular"));
Object.entries(UK_DEMO).forEach(([c,raw])=>{DEMO_SETS[c]=raw.split(';').map(x=>{const [n,g,r]=x.trim().split('|');let codes=[...new Set(g.split('').flatMap(c=>DEMO_POS[c]))];if(pivList(n,PIVOT_L)&&!pivList(n,WIDEFW_L))codes=codes.filter(c=>c!=='SLK'&&c!=='SĞK');return {n,r:+r,codes,g};});});
// Türk kulüplerinin demo listeleri İngiltere sürümünde aranmasın
['Galatasaray','Fenerbahçe','Beşiktaş','Trabzonspor'].forEach(c=>{delete DEMO_SETS[c];});
demoList=function(){const c=Object.keys(DEMO_SETS).find(x=>String(S.kisit).includes(x));return DEMO_SETS[c||'Arsenal'];};
try{if(S.mode==='bot'&&!DEMO_QS.includes(S.kisit)){S.kisit=pick(DEMO_QS);}S.example=randKisit();if(typeof renderSetup==='function')renderSetup();}catch(e){}
// ---- Tek Kişilik eşleşme bölgesi: sunucuya bölgeni bildir (SQL kurulmadıysa sessizce geçer)
})();


// ---- İngilizce: varsayılan takım adları
if(window.KD_LANG==='en'){[['nameA','Benim Takımım','My Team'],['nameB','Arkadaşım FC','My Mate FC']].forEach(([id,a,b])=>{const e=document.getElementById(id);if(e&&e.value===a){e.value=b;e.defaultValue=b;}});}
// ---- dil düğmesi (her iki sürümde): ses düğmesinin yanında
(function(){
  const snd=document.getElementById('sndTop');if(!snd)return;
  const w=document.createElement('div');w.style.cssText='display:flex;gap:6px;align-items:center;flex:none';
  snd.parentNode.insertBefore(w,snd);w.appendChild(snd);
  const b=document.createElement('button');b.className='sndTop';b.id='langTop';b.setAttribute('data-noi18n','');
  b.textContent=window.KD_LANG==='en'?'🇹🇷 Türkçe':'🇬🇧 English';
  b.title=window.KD_LANG==='en'?'Türkiye sürümüne geç (Süper Lig soruları)':'Switch to English (Premier League questions)';
  b.onclick=()=>kdSetLang(window.KD_LANG==='en'?'tr':'en');
  w.appendChild(b);
})();
// ---- bölgeyi sunucuya bildir (oturumdaki ilk istekte): Türkiye ve İngiltere sürümleri birbiriyle eşleşmez
(function(){
  if(typeof rpc!=='function')return;
  const _rpc=rpc;let sent='';
  rpc=async function(fn,args){
    if(fn!=='kd_set_region'&&args&&args.p_token&&sent!==args.p_token){sent=args.p_token;try{await _rpc('kd_set_region',{p_token:args.p_token,p_region:window.KD_REGION||'tr'});}catch(e){}}
    return _rpc(fn,args);};
})();
};
