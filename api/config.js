// Tarayıcıya sadece herkese açık olabilecek ayarları verir.
// SUPABASE_URL yanlışlıkla ".../rest/v1/" gibi bir yolla girilmişse sadece ana adresi kullan.
function baseUrl(u) {
  u = String(u || '').trim();
  if (!u) return '';
  try { return new URL(u.includes('://') ? u : 'https://' + u).origin; } catch (e) { return u.replace(/\/+$/, ''); }
}
export default function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  res.status(200).json({
    supabaseUrl: baseUrl(process.env.SUPABASE_URL),
    supabaseKey: String(process.env.SUPABASE_ANON_KEY || '').trim()
  });
}
