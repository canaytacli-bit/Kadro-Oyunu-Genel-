// Kullanıcının bulunduğu ülke (Vercel, IP'den bulup x-vercel-ip-country başlığıyla verir).
// İlk açılışta Türkiye / İngiltere sürümünü seçmek için kullanılır (bkz. i18n.js).
export default function handler(req, res) {
  res.setHeader('cache-control', 'no-store');
  res.status(200).json({ country: String(req.headers['x-vercel-ip-country'] || '').toUpperCase() });
}
