// =====================================================================
// DİL / BÖLGE (i18n.js)
// Türkiye'deki kullanıcı Türkiye sürümünü, Türkiye dışındaki kullanıcı İngilizce + Premier Lig sürümünü görür.
// Kullanıcı ana menüdeki 🇹🇷/🇬🇧 düğmesiyle değiştirebilir (localStorage 'kd-lang').
// İngilizce modda ekrandaki Türkçe metinler i18n-en.js sözlüğüyle çalışırken çevrilir.
// Sözlükte olmayan metin Türkçe kalır: yeni bir metin eklerseniz i18n-en.js'e de ekleyin.
// =====================================================================
(function(){
  // Sürüm seçimi: 1) kullanıcının elle seçtiği (kd-lang) 2) ilk açılışta otomatik bulunan (kd-lang-auto).
  // Otomatik: Türkiye'de olan Türkiye sürümünü, Türkiye dışında olan İngiltere (Premier Lig) sürümünü görür.
  // Önce telefonun saat dilimine bakılır (anında), sonra IP ülkesi (/api/geo) ile doğrulanır; ikisi farklıysa
  // IP kazanır ve sayfa bir kez yenilenir. Karar kaydedilir, sonraki açılışlarda (yurt dışına çıksa da) değişmez.
  var KEY='kd-lang',AKEY='kd-lang-auto',ls=function(k,v){try{if(v===undefined)return localStorage.getItem(k);localStorage.setItem(k,v);}catch(e){}return null;};
  var q=/[?&]lang=(tr|en)\b/.exec(location.search);if(q)ls(KEY,q[1]);
  var man=ls(KEY),auto=ls(AKEY),lang;
  if(man==='tr'||man==='en')lang=man;
  else if(auto==='tr'||auto==='en')lang=auto;
  else{
    var tz='';try{tz=Intl.DateTimeFormat().resolvedOptions().timeZone||'';}catch(e){}
    lang=/^(Europe|Asia)\/Istanbul$/.test(tz)?'tr':'en';ls(AKEY,lang);
    try{fetch('/api/geo',{cache:'no-store'}).then(function(r){return r.json();}).then(function(j){
      var c=j&&j.country;if(!c||ls(KEY))return;var g=c==='TR'?'tr':'en';
      if(g!==lang){ls(AKEY,g);location.reload();}}).catch(function(){});}catch(e){}
  }
  window.KD_LANG=lang;window.KD_REGION=lang==='en'?'uk':'tr';
  window.kdSetLang=function(l){ls(KEY,l);location.reload();};
  if(lang!=='en'){window.kdT=function(s){return s;};return;}
  document.documentElement.lang='en';

  // ---- sözlüğü derle
  var exact=new Map(),tpls=[];
  var PH=/\{(\w+)\}|__(\w+)__/g;
  function esc(s){return s.replace(/[.*+?^${}()|[\]\\]/g,'\\$&');}
  (window.KD_EN_PAIRS||[]).forEach(function(p){
    var tr=p[0],en=p[1];if(!tr||en==null)return;
    PH.lastIndex=0;
    if(!PH.test(tr)){if(!exact.has(tr))exact.set(tr,en);return;}
    var re='',last=0,names=[],lits=[],m;PH.lastIndex=0;
    while((m=PH.exec(tr))){var lit=tr.slice(last,m.index);re+=esc(lit);lits.push(lit);names.push(m[1]||m[2]);re+='([\\s\\S]*?)';last=PH.lastIndex;}
    var tail=tr.slice(last);re+=esc(tail);lits.push(tail);
    var key=lits.reduce(function(a,b){return b.length>a.length?b:a;},'');
    var idx={};names.forEach(function(n,i){if(idx[n]==null)idx[n]=i+1;});
    tpls.push({re:new RegExp('^'+re+'$'),key:key,len:lits.join('').length,idx:idx,en:en.replace(/__(\w+)__/g,'{$1}')});
  });
  tpls.sort(function(a,b){return b.len-a.len;});
  var SUF=/'(?:n?[dt][ae]n?|y?[ae]|n?[ıiuü]n?|n?[ıiuü]n)$/;
  var cache=new Map();
  function core(c,depth){
    var e=exact.get(c);if(e!=null)return e;
    if(depth>3)return null;
    for(var i=0;i<tpls.length;i++){var t=tpls[i];if(t.key&&c.indexOf(t.key)<0)continue;var m=t.re.exec(c);if(!m)continue;
      return t.en.replace(/\{(\w+)(?::(\w+))?\}/g,function(x,n,f){var j=t.idx[n];if(j==null)return x;var v=m[j]||'';return f==='loc'?loc(v,depth+1):cap(v,depth+1);});}
    return null;}
  function cap(v,depth){var s=v.match(/^(\s*)([\s\S]*?)(\s*)$/);var c=s[2];var r=core(c,depth);if(r!=null)return s[1]+r+s[3];
    var b=c.replace(SUF,'');if(b!==c){r=core(b,depth);return s[1]+(r!=null?r:b)+s[3];}return v;}
  // "Arsenal'de" -> "for Arsenal", "La Liga'da" -> "in La Liga" (oynamış kalıplarında)
  var LIGLER={'Premier Lig':'in the Premier League','La Liga':'in La Liga','Serie A':'in Serie A','Süper Lig':'in the Turkish Süper Lig','Bundesliga':'in the Bundesliga','Ligue 1':'in Ligue 1'};
  function loc(v,depth){var c=v.trim().replace(SUF,'');if(LIGLER[c])return LIGLER[c];var r=core(c,depth);return 'for '+(r!=null?r:c);}
  function T(s){
    if(s==null)return s;s=String(s);
    if(!/[A-Za-zÇĞİÖŞÜçğıöşü]/.test(s))return s;
    var h=cache.get(s);if(h!==undefined)return h;
    var m=s.match(/^(\s*)([\s\S]*?)(\s*)$/),r=core(m[2].replace(/\s+/g,' '),0),out=r==null?s:m[1]+r+m[3];
    if(cache.size>8000)cache.clear();cache.set(s,out);return out;}
  window.kdT=T;

  // ---- DOM çevirisi
  var SKIP={SCRIPT:1,STYLE:1,TEXTAREA:1,NOSCRIPT:1};
  var ATTRS=['placeholder','title','aria-label'];
  function doText(n){var p=n.parentNode;if(!p||SKIP[p.nodeName]||(p.closest&&p.closest('[data-noi18n]')))return;var v=n.data,t=T(v);if(t!==v)n.data=t;}
  function doAttrs(el){for(var i=0;i<ATTRS.length;i++){var a=el.getAttribute&&el.getAttribute(ATTRS[i]);if(a){var t=T(a);if(t!==a)el.setAttribute(ATTRS[i],t);}}
    if(el.nodeName==='INPUT'&&(el.type==='button'||el.type==='submit')&&el.value){var tv=T(el.value);if(tv!==el.value)el.value=tv;}}
  function walk(root){
    if(root.nodeType===3){doText(root);return;}
    if(root.nodeType!==1&&root.nodeType!==9&&root.nodeType!==11)return;
    if(root.nodeType===1){if(SKIP[root.nodeName])return;doAttrs(root);}
    var w=document.createTreeWalker(root,5,null),n;
    while((n=w.nextNode())){if(n.nodeType===3)doText(n);else if(SKIP[n.nodeName]){/* alt düğümler doText'te elenir */}else doAttrs(n);}
  }
  var mo=new MutationObserver(function(recs){
    for(var i=0;i<recs.length;i++){var r=recs[i];
      if(r.type==='characterData')doText(r.target);
      else if(r.type==='attributes')doAttrs(r.target);
      else for(var j=0;j<r.addedNodes.length;j++)walk(r.addedNodes[j]);}
  });
  mo.observe(document.documentElement,{childList:true,subtree:true,characterData:true,attributes:true,attributeFilter:ATTRS});
  document.addEventListener('DOMContentLoaded',function(){walk(document.body);document.title=T(document.title);});

  // ---- tuval (canvas) yazıları, uyarı pencereleri, tarih biçimi
  var C=window.CanvasRenderingContext2D&&CanvasRenderingContext2D.prototype;
  if(C)['fillText','strokeText','measureText'].forEach(function(f){var o=C[f];C[f]=function(t){var a=[].slice.call(arguments);a[0]=T(t);return o.apply(this,a);};});
  ['alert','confirm','prompt'].forEach(function(f){var o=window[f];if(o)window[f]=function(t){var a=[].slice.call(arguments);a[0]=T(t);return o.apply(window,a);};});
  // WhatsApp paylaşım metni
  var wo=window.open;window.open=function(u){var a=[].slice.call(arguments);try{var m=/^(https:\/\/wa\.me\/\?text=)(.*)$/.exec(u||'');if(m)a[0]=m[1]+encodeURIComponent(T(decodeURIComponent(m[2])));}catch(e){}return wo.apply(window,a);};
  ['toLocaleString','toLocaleDateString','toLocaleTimeString'].forEach(function(f){var o=Date.prototype[f];Date.prototype[f]=function(l,opt){return o.call(this,l==='tr-TR'?'en-GB':l,opt);};});
})();
