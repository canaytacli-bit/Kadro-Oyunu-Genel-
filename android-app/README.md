# Kadro Düellosu – Android uygulaması (Capacitor 9)

Uygulama oyunu internetten açar (`capacitor.config.json` > `server.url` = Cloudflare adresi).
Oyunda yapılan her değişiklik Cloudflare'e yüklenince uygulamaya da gelir; yeni APK sadece
simge, izin, eklenti gibi uygulama tarafı değişince gerekir (her seferinde `versionCode` artırılır).

- Paket adı: `com.kadroduellosu.app` (Play'e ilk yüklemeden sonra değiştirilemez)
- Google ile giriş: `@capgo/capacitor-social-login` (sayfa `Capacitor.nativePromise('SocialLogin', ...)` ile çağırır)
- Bildirim: `@capacitor/push-notifications` + Firebase (`android/app/google-services.json` gerekir; yoksa sürüm paketi derlenmez)
- Ödüllü reklam: `@capacitor-community/admob` (AdMob uygulama kimliği `AndroidManifest.xml` içinde). Sayfa `Capacitor.nativePromise('AdMob', ...)` ile çağırır; jetonu sunucu verir (`/api/reklam`, AdMob SSV). Deneme (debug) paketi Google'ın test reklamını gösterir.
- Tam ekran: `MainActivity.java` sistem çubuklarını gizler
- Simge ve açılış ekranı: `assets/` içindeki PNG'lerden `npm run icons` ile üretilir

## Derleme
Node 24+, JDK 21, Android SDK gerekir.
```
npm ci
npx cap sync android
cd android
# keystore.properties + upload-key.jks bu klasöre konur (GitHub'da yok, Proje dosyalarında: android/)
./gradlew assembleRelease bundleRelease
```
Çıktılar: `android/app/build/outputs/apk/release/app-release.apk` (telefona kurmak için),
`android/app/build/outputs/bundle/release/app-release.aab` (Google Play'e yüklemek için).
