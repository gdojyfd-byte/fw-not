# Saber Deneme kurulumu

Bu akış yalnızca [gdojyfd-byte/fw-not](https://github.com/gdojyfd-byte/fw-not) içindir. Android uygulaması `com.adilhanney.saber.deneme` kimliğiyle Saber'ın yanına kurulur. Windows ZIP'i normal Saber'ın veri dizinini kullanabilir. Windows'ta ayrı bir kullanıcı hesabında deneyin.

## 1. Actions'ı açmadan önce

Actions'ı açmak geçmiş olayları yeniden çalıştırmaz. Fork'larda zamanlanmış akışlar varsayılan olarak kapalıdır. Etkinleştirilen akışlar sonraki uygun olaylarda çalışabilir. [Actions](https://github.com/gdojyfd-byte/fw-not/actions) sayfasında istemediğiniz akışı seçip sağ üstteki üç nokta menüsünden **Disable workflow** seçebilirsiniz. Özellikle mağaza akışlarını ve `test-image.yml` akışını kapalı tutmanızı öneririm.

| Mevcut akış | Otomatik tetikleyici ve etkisi |
| --- | --- |
| tests.yml | PR açılışı, güncellemesi, yeniden açılması ve main'e gönderim. Test sonuçlarını ve kapsamı Codecov'a göndermeyi dener. |
| onyxsdk_pen_tests.yml | Onyx paketini veya bu akışı değiştiren PR ve gönderimler. Test ve analiz yapar. |
| android.yml | Kendi akış dosyası değiştiğinde gönderim veya herhangi bir etiket gönderimi. Etikette GitHub Releases ve Google Play **production** yayını dener. |
| ios.yml, macos.yml | Her biri kendi akış dosyasına gönderimde veya her etikette çalışır. Sentry'ye kaynak içeren hata ayıklama dosyaları gönderebilir. Etikette App Store'a, iOS ayrıca GitHub Releases'a yayın dener. |
| snap.yml | Kendi dosyasına veya snap/snapcraft.yaml dosyasına gönderimde ve tüm etiketlerde çalışır. Yetki varsa etikette stable, diğer çalıştırmalarda (elle dahil) edge kanalına Snap Store yayını yapar. |
| windows.yml, linux.yml | Kendi akış dosyasına gönderimde ve tüm etiketlerde çalışır. Windows ayrıca Inno Setup betiği değiştiğinde çalışır. Etikette GitHub Releases'a dosya yükler. |
| test-image.yml | Çarşamba 01.17 UTC, her etiket veya main'de .github/docker/Dockerfile, lib/data/version.dart ya da akışın kendisi değiştiğinde çalışır. GitHub token'ıyla GHCR'ye saber_test_env imajı yükler. Ayrı mağaza sırrı gerekmez. |
| check-flutter-submodule.yml, top-issues.yml, update-landing-page.yml | Sırasıyla iki günde bir ve Flutter alt modülü değişiminde, günlük, etiket gönderiminde tetiklenebilirler. Kendi akış dosyalarına gönderimler de tetikler. İşler yalnızca saber-notes/saber deposunda çalışır, fork'ta atlanır. |

Bu altyapı PR'ında mevcut akışlardan yalnızca tests.yml eşleşir. Ana projenin sırları fork'a kopyalanmaz. Mağaza erişim bilgilerini eklemeyin. Deneme yayını için elle etiket göndermeyin. Akışın kendi GITHUB_TOKEN ile oluşturduğu etiket diğer push akışlarını başlatmaz. Kişisel erişim belirteciyle değiştirmeyin.

## 2. Windows PowerShell ile bir kez imza anahtarı oluşturun

Kendi bilgisayarınızda, aynı PowerShell penceresinde ilerleyin. Parolayı komuta, sohbete veya depoya yazmayın.

1. JDK'nın anahtar aracının bulunduğunu doğrulayın.

   ```powershell
   Get-Command keytool.exe
   ```

   Bulunamazsa aşağıdaki komutla Microsoft JDK 21'i kurun. Yeni PowerShell açıp ilk kontrolü tekrarlayın.

   ```powershell
   winget install --id Microsoft.OpenJDK.21 -e
   ```

2. İlk komut kullanıcı klasörünüzde bir yol belirler. İkincisi klasörü oluşturur. Üçüncüsü dosya yolunu belirler. Son satır mevcut bir anahtar varsa sizi uyarır. Uyarı alırsanız yeniden üretmeden 4. adıma geçin.

   ```powershell
   $klasor = Join-Path $HOME 'SaberDenemeImza'
   New-Item -ItemType Directory -Path $klasor -Force
   $anahtar = Join-Path $klasor 'deneme.p12'
   if (Test-Path $anahtar) { Write-Warning 'Dosya mevcut. 3. adımı atlayın.' }
   ```

3. Bu komut 3072 bit RSA anahtarını ve yaklaşık 27 yıllık sertifikayı PKCS12 dosyasına kaydeder. İstendiğinde parola yöneticinizde ürettiğiniz uzun, benzersiz parolayı iki kez girin. Yazarken ekranda görünmez. Bu biçimde anahtar ve depo aynı parolayı kullanır.

   ```powershell
   keytool.exe -genkeypair -keystore "$anahtar" -storetype PKCS12 -alias deneme -keyalg RSA -keysize 3072 -validity 10000 -dname "CN=Saber Deneme"
   ```

4. Dosyayı ve sertifikayı doğrulayın. Bu komut parolayı sorar ve sertifikanın SHA-256 parmak izini gösterir. Parmak izini ilk derlemenin imza çıktısıyla karşılaştırabilirsiniz.

   ```powershell
   keytool.exe -list -v -keystore "$anahtar" -alias deneme
   ```

   Dosyayı şifreli bir yedekte, parolayı parola yöneticinizde saklayın. Kaybolmaları halinde kurulu APK'nın üzerine güncelleme yapamayabilirsiniz.

## 3. GitHub Secrets

1. [Fork'un Actions secrets sayfasını](https://github.com/gdojyfd-byte/fw-not/settings/secrets/actions) açın. Menü yolu **Settings → Secrets and variables → Actions**.
2. **New repository secret** seçin. Ad olarak `DENEME_KEYSTORE_BASE64` yazın.
3. Windows pano geçmişini ve cihazlar arası pano eşitlemesini kapatın. Aşağıdaki komut dosyanın baytlarını Base64 metnine çevirir ve ekrana yazmadan panoya alır. Base64 şifreleme sağlamaz.

   ```powershell
   [Convert]::ToBase64String([IO.File]::ReadAllBytes($anahtar)) | Set-Clipboard
   ```

4. **Secret** alanına yapıştırıp **Add secret** seçin. Sonra aşağıdaki komutla panonun mevcut içeriğini temizleyin.

   ```powershell
   Set-Clipboard -Value ' '
   ```

5. **New repository secret** ve **Add secret** adımlarını her satır için tekrarlayın.

   | Ad | Değer |
   | --- | --- |
   | DENEME_KEY_ALIAS | deneme |
   | DENEME_STORE_PASSWORD | keytool'a girdiğiniz parola |
   | DENEME_KEY_PASSWORD | Aynı parola |

6. Yalnızca dört adın göründüğünü kontrol edin. Değerleri paylaşmayın. Depoda yazma izni olan kişiler akışları değiştirerek depo sırlarına erişebilir. Yalnızca güvendiğiniz kişilere yazma izni verin.

## 4. Derleme ve tablet

1. Altyapı PR'ını inceleyip main'e birleştirin. Fork'ta Actions kapalıysa **Actions** sekmesinden etkinleştirin. Önce yukarıdaki yayın risklerini gözden geçirin.
2. [Saber Deneme](https://github.com/gdojyfd-byte/fw-not/actions/workflows/deneme.yml) → **Run workflow** → **main** → **Run workflow** seçin. İleride aynı depodaki `feature/hold-line` dalından main'e açılan PR açıldığında, tekrar açıldığında veya güncellendiğinde bu işlem otomatik yapılır.
3. **publish** işi başarılı olunca tablette [ön sürümleri](https://github.com/gdojyfd-byte/fw-not/releases) açın. En yüksek numaralı başarılı deneme sürümünün **Assets** bölümünden **Saber-Deneme.apk** indirin. Actions'taki intermediate-apk yalnızca derleme ara dosyasıdır. Kurmayın.
4. APK'yı açın. Android isterse kullandığınız tarayıcı veya dosya yöneticisine bu kaynaktan yükleme izni verin. Kurulumdan sonra izni kapatın.
5. Uygulama menüsünde **Saber** ve **Saber Deneme** simgelerini kontrol edin. Deneme'de eşitleme açmadan geçici bir not oluşturup kapatın ve yeniden açın. Bu sürümde yeni kalem davranışı henüz yok.
6. Güncellemeyi sınamak için yeni bir **Run workflow** başlatın. Yeni APK'yı eskisini silmeden yükleyin. **Güncelle** seçeneğini ve geçici notun korunduğunu kontrol edin. Her yeni çalıştırmada sürüm kodu artar. **Re-run jobs** aynı sürümü tekrar derler.
7. Windows işi başarılı olursa aynı ön sürüme **Saber-Deneme-Windows.zip** eklenir. Tamamını çıkarıp saber.exe dosyasını çalıştırın. Gerekirse Microsoft Visual C++ x64 Redistributable kurun. ZIP imzalı bir Windows yükleyicisi değildir.
