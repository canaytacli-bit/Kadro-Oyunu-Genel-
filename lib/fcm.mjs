// TELEFON BİLDİRİMİ (Firebase Cloud Messaging): uygulama kapalıyken bile telefona "maç daveti" bildirimi gönderir.
// Google Cloud Run'da çalışırken ek anahtar gerekmez: sunucunun kendi Google hesabıyla izin alınır.
// Bunun için Google Cloud'da sunucu hesabına "Firebase Cloud Messaging API Admin" rolü verilmiş olmalı.
// FCM_PROJECT_ID verilmezse Cloud Run'ın kendi proje kimliği kullanılır (Firebase aynı projeye eklendiyse doğru olur).
const MD = 'http://metadata.google.internal/computeMetadata/v1/';
let TOK = null, TOK_EXP = 0, PID = null;

async function md(path) {
  const r = await fetch(MD + path, { headers: { 'Metadata-Flavor': 'Google' } });
  if (!r.ok) throw new Error('metadata ' + r.status);
  return r;
}
async function accessToken() {
  if (TOK && Date.now() < TOK_EXP - 60e3) return TOK;
  const r = await md('instance/service-accounts/default/token?scopes=https://www.googleapis.com/auth/firebase.messaging');
  const j = await r.json();
  TOK = j.access_token; TOK_EXP = Date.now() + (j.expires_in || 300) * 1000;
  return TOK;
}
async function projectId() {
  if (PID) return PID;
  PID = String(process.env.FCM_PROJECT_ID || '').trim() || (await (await md('project/project-id')).text()).trim();
  return PID;
}

// bir cihaza bildirim yollar. Dönüş: 'ok' | 'gone' (uygulama silinmiş, token geçersiz) | 'err'
export async function sendPush(token, title, body, data) {
  try {
    const [t, pid] = await Promise.all([accessToken(), projectId()]);
    const r = await fetch(`https://fcm.googleapis.com/v1/projects/${pid}/messages:send`, {
      method: 'POST', headers: { authorization: 'Bearer ' + t, 'content-type': 'application/json' },
      body: JSON.stringify({ message: {
        token, notification: { title, body }, data: data || {},
        android: { priority: 'high', notification: { channel_id: 'davet', sound: 'default', tag: (data && data.match) || undefined } }
      } })
    });
    if (r.ok) return 'ok';
    const txt = await r.text();
    if (r.status === 404 || /UNREGISTERED|registration-token-not-registered|INVALID_ARGUMENT.*token/i.test(txt)) return 'gone';
    console.error('FCM', r.status, txt.slice(0, 300));
    return 'err';
  } catch (e) { console.error('FCM', e && e.message); return 'err'; }
}
