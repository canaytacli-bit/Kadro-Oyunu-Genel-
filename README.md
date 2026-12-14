# Kadro Düellosu

Arkadaş grubuyla telefondan oynanan futbol kadro kurma oyunu. Her turda bir kısıt çıkar, oyuncular kısıta uyan futbolcuları 4-4-2, 4-3-3 ya da 4-5-1 dizilişine yazar, yapay zeka hakem maçı oynatır ve sonucu belirler.

## Parçalar
- `index.html`: oyunun kendisi (telefonda "Ana ekrana ekle" ile uygulama gibi açılır)
- `api/ai.js`: yapay zeka hakem (Google Gemini). Anahtar sadece sunucuda durur
- `api/config.js`: telefona Supabase adresini verir
- Canlı odalar: Supabase Realtime (tablo gerekmez)

## Vercel ortam değişkenleri
| Ad | Ne |
|---|---|
| `GEMINI_API_KEY` | Google AI Studio'dan alınan ücretsiz anahtar (gizli) |
| `SUPABASE_URL` | Supabase proje adresi |
| `SUPABASE_ANON_KEY` | Supabase "anon public" anahtarı (herkese açık olabilir) |
| `GEMINI_MODEL` | İsteğe bağlı. Varsayılan `gemini-flash-latest` |
