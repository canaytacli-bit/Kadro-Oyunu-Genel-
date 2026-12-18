// Kadro Düellosu: sadece bildirimler için. Dosyaları önbelleğe almaz.
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',e=>e.waitUntil(self.clients.claim()));
self.addEventListener('notificationclick',e=>{
  e.notification.close();
  const url=(e.notification.data&&e.notification.data.url)||'/';
  e.waitUntil(self.clients.matchAll({type:'window',includeUncontrolled:true}).then(list=>{
    for(const c of list){if('focus' in c){c.focus();if('navigate' in c)return c.navigate(url).catch(()=>{});return;}}
    return self.clients.openWindow(url);
  }));
});
