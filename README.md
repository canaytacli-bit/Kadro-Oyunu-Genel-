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

## İngilizce / Premier Lig sürümü
- `i18n.js`: Türkiye'de olan kullanıcı Türkiye sürümünü, Türkiye dışındaki kullanıcı İngilizce ve Premier Lig odaklı sürümü görür (ilk açılışta telefonun saat dilimi + `api/geo.js` ile IP ülkesi; karar kaydedilir). Uygulama içinde sürüm değiştirme düğmesi yok; test için `?lang=en` / `?lang=tr` (kaydedilmez).
- `i18n-en.js`: Türkçe → İngilizce sözlük. **Yeni bir ekran metni eklerseniz buraya da İngilizcesini ekleyin**, yoksa İngilizce sürümde Türkçe görünür.
- `uk.js`: İngiltere soru havuzu (5 büyük kulüp: Man Utd, Man City, Chelsea, Arsenal, Liverpool), kesin kontrolleri ve demo listeleri. Sorular veritabanına Türkçe yazılır, ekranda çevrilir.
- `supabase/bolge-kurulum.sql`: Tek Kişilik eşleşmesini bölgeye göre ayırır (Supabase'de bir kez çalıştırılır).
