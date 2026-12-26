# Kalem denemesi

## Sonuç

Linux’ta yapay hızlı yazıda tükenmezin uç farkı 7,37 pikselden sıfıra indi, Doğal dolma kalemde yavaş çizginin pürüzü %81 azaldı. S Pen ve Windows tabletinde fiziksel gecikme ölçülmedi.

Kalem menüsünde **Akıcı yazım** başlangıçta açık. Ayar iki kalem için ortak. Flutter’ın kalem olarak tanıdığı girişte tükenmez kalem son konumu ve bitmiş çizgiyle aynı eğriyi hemen gösterir. Doğal dolma kalemde sabitleme açıksa kıvrım ve geri dönüşlerde yakın noktaları birleştirme eşiği 1,5 yerine 0,5 mantıksal piksel. Düz bölümlerde eski aralık korunur. Klasik dolma kalem, diğer araçlar, fare ve dokunma aynı kalır. Anahtarı kapatmak sonraki çizgide eski yöntemi kullanır. Tahmin, yeni kayıt alanı veya eşitleme değişikliği yok.

### Ölçüm

[Ölçümü](../test/fluid_replay.dart) tekrarlamak için `flutter test -r expanded test/fluid_replay.dart`. Linux x64, Flutter 3.50.3 test ortamı, 120 Hz yapay örnekler, kare başına iki hareket, ölçek 1, basınç 0,5. İlk ölçüm 8400ab1 tabanında yapıldı. Son turda kapalı kip eski geometrik sonuçları aynen verdi. Aşağıdaki değerler aynı çalıştırmada kapalı → açık. 10 tekrarın son 5’i süreye dahil.

| Örnek | Doğal elenen nokta | Doğal pürüz | Tükenmez uç farkı p95 (px) | Tükenmez kalkış (px) | Doğal / tükenmez kare hazırlığı p95 (µs) |
|---|---:|---:|---:|---:|---:|
| Hızlı | 0 → 0 | 0,1187 → 0,1187 | 7,37 → 0 | 7,17 → 0 | 205 → 73 / 56 → 60 |
| Yavaş | 120 → 10 | 0,0458 → 0,0089 | 0,47 → 0 | 0,42 → 0 | 63 → 92 / 55 → 66 |
| Küçük | 30 → 10 | 0,4770 → 0,4826 | 2,44 → 0 | 1,75 → 0 | 114 → 110 / 77 → 90 |
| Uzun | 0 → 0 | 0,0133 → 0,0133 | 2,23 → 0 | 2,22 → 0 | 81 → 67 / 270 → 419 |
| Dolu | 0 → 0 | 0,1187 → 0,1187 | 7,37 → 0 | 7,17 → 0 | 108 → 95 / 76 → 90 |

- Uzunda 1201, diğerlerinde 181 konum verildi. Elenen sayı, verilen konum ile çizgide kalan nokta sayısının farkı. Tükenmezde kayıp yok. Doğal uç farkı ve kalkış sıfır. Uç ölçüsü çizginin merkez ekseninin sonuyla son örnek arasındaki uzaklık, kalkış ise bitirme öncesi ve sonrası uçların uzaklığı.
- [Pürüz](../test/ink_quality_test.dart) iki yanda 2 piksel mesafedeki komşuların orta noktasından sapmanın kareli ortalamasının kökü. Gerçek kıvrımlar da sayılır. Küçük örnekte %1,2 arttı, daha düzgün olduğu söylenemez. Tükenmezde bitmiş pürüz değişmedi (sırayla 0,1163 / 0,0767 / 0,4827 / 0,0713 / 0,1163).
- Süre iki noktayı işleme ve çizim komutlarını kaydetmeyi kapsar. Dolu sayfa 500 çizgilik hazır katman kullanır. Ekrana sunum ve GPU dahil değil. Süreler değişken, uzun tükenmez çizgisinde ilave maliyet görüldü. Doğal sabitleme %0 iken aynı sırayla 73 / 89 / 100 / 394 / 89 µs ve yine sıfır uç farkı ölçüldü. Sabitleme nokta sayısını ve önbelleği de etkilediğinden salt filtre süresi ayrılamıyor.
- 0,75 piksel eşiğinde yavaş çizgide 75 nokta elendi, pürüz 0,0193 kaldı. 0,5 daha iyi sonuç verdi ancak ilk sürüm düz çizgide gereksiz noktalar tutuyordu. Düz çizgilerde eski aralığa dönmek mevcut kayıt testini koruyor. Yön tersine döndüğünde veya ara noktanın doğruya uzaklığı en az 0,05 piksel olduğunda ince hareketi tutuyoruz. Hesabı erken kesme denemesinde tutarlı süre kazancı görmedik. Bu değişiklik çıkarıldı.

### Her cihazda beş dakika

Windows’ta önce sürücüde FW Notes için Windows Ink’i açın, varsa kalem kipini seçin. Tablette S Pen kullanın. Aynı yakınlaştırma ve kalınlıkta her cihazda şu sırayı izleyin.

1. Akıcı yazımı kapatın. Tükenmezle hızla “Bugün 8 küçük kuş uçtu” yazıp her kelimede ucu aniden kaldırın.
2. Açın, hemen altına tekrarlayın. Uca kalan boşluğu ve son harfin oynayıp oynamadığını karşılaştırın.
3. Doğal dolma kalemde %35 sabitlemeyle kapalı ve açık olarak küçük “minim 888” ve yavaş çapraz çizgiler çizin. Kıvrımlara ve titremeye bakın.
4. Dolu sayfada uzun dalga çizin, düz çizgide bekleyin, geri alın. Tablette avucunuzu dayayıp parmakla kaydırın. Windows’ta hafif ve sert bastırın, sağ tık halkasına bakın.
5. Kaydedip yeniden açın. Windows’ta ayrıca Ink kapalı denemeyi tekrarlayıp basınç kaybolursa Ink’i geri açın. Karşılaştırmayı bitirince tercih ettiğiniz anahtarı bırakın.

## Gecikme nerede oluşabilir?

1. Kalem ve sürücü konumu örnekler. İşletim sistemi birden fazla konumu tek olayda toplayabilir. Flutter’a gelmeden önceki kaybı [uygulamanın kayıt aracı](../lib/data/tools/drawing_recorder.dart) sayamaz. Bu araç sadece çizime teslim edilen konumu, göreli zamanı ve basıncı görür.
2. [Girdi katmanı](../lib/components/canvas/canvas_gesture_detector.dart) avuç içini eler ve bildirilen aralığa göre basıncı ölçekler. [Editör](../lib/pages/editor/editor.dart) hareketi kabul ettikten sonra sayfaya çevirir, varsa son kaldırma konumunu da işler. [Kalem](../lib/data/tools/pen_feel.dart) ham izi ayrı tutar. Sabitleme açıkken 1,5 mantıksal pikselden yakın geçici örnekler değişebilir.
3. [Çizim](../lib/components/canvas/_stroke.dart) noktaları bir dış hat haline getirir. [Uzun çizgi önbelleği](../lib/components/canvas/live_ink_chunks.dart) yalnız uygun düz bölümleri yeniden kullanır. [Flutter](https://github.com/flutter/flutter/blob/493b58a7/packages/flutter/lib/src/widgets/binding.dart#L1494-L1544) kareyi hazırladıktan sonra piksellerin çizilmesi, işletim sisteminin katmanları birleştirmesi ve ekran taraması da zaman alır. 60 Hz’de bir dönem 16,67 ms, 90 Hz’de 11,11 ms. Bunlar gecikme ölçümü değildir.

## Android

[Android](https://github.com/aosp-mirror/platform_frameworks_base/blob/master/core/java/android/view/MotionEvent.java#L97-L134) geçmiş konum, zaman ve basıncı sunar. [Flutter 3.50.3](https://github.com/flutter/flutter/blob/493b58a7/engine/src/flutter/shell/platform/android/io/flutter/embedding/android/AndroidTouchProcessor.java#L170-L221) hareket başına her işaretçinin güncel örneğini yollar. Geçmişi dolaşmaz. [Basınç ve zaman](https://github.com/flutter/flutter/blob/493b58a7/engine/src/flutter/shell/platform/android/io/flutter/embedding/android/AndroidTouchProcessor.java#L370-L417) güncel basınç ile milisaniyenin 1000 katıdır. Aynı zamanı taşıyan örnekler mümkün.

- [Tamponsuz iletim](https://github.com/aosp-mirror/platform_frameworks_base/blob/master/core/java/android/view/View.java#L18385-L18430) yerel görünümde istenebilir. Android kaydırmada titreme ve gecikme artışı konusunda uyarıyor. İkinci bir olay akışını mevcut hareketlerle birleştirmek de çift nokta riski taşır.
- [Tahmin](https://github.com/androidx/androidx/blob/androidx-main/input/input-motionprediction/src/main/java/androidx/input/motionprediction/MotionEventPredictor.java) boş dönebilir. [Ön tampon](https://github.com/androidx/androidx/blob/androidx-main/graphics/graphics-core/src/main/java/androidx/graphics/lowlatency/CanvasFrontBufferedRenderer.kt#L40-L70) API 29 ve üzerinde yırtılma riski taşır. [Önceki deney](https://github.com/gdojyfd-byte/fw-not/tree/7a5d1ac/scripts/ink_probe) Flutter ile birlikte çalıştı. [API 29](https://github.com/gdojyfd-byte/fw-not/actions/runs/51806598656/job/160161731613) 661 örnek ve 545 tahmin, [API 35](https://github.com/gdojyfd-byte/fw-not/actions/runs/51806598656/job/160161732048) 143 ve 47 verdi. İki emülatörde de devir sırasında boşluk veya kayma denetimi başarısız. Bunlar kayıp oranı değil. Deneyi yinelemedik.
- [Yenileme isteği](https://github.com/aosp-mirror/platform_frameworks_base/blob/master/core/java/android/view/Surface.java#L1245-L1263) sistemin kararına bağlı. S9 FE ve One UI üzerinde etkin hız, güç tasarrufunun etkisi ve kalemden ekrana süre bilinmiyor. Bu nedenle hız zorlanmadı, yerel girdi ve tahmin eklenmedi.

## Windows

[Flutter](https://github.com/flutter/flutter/blob/493b58a7/engine/src/flutter/shell/platform/windows/flutter_window.cc#L613-L675) WM_POINTER ve PT_PEN için GetPointerPenInfo kullanıyor. [Birleştirilmiş geçmişi](https://github.com/MicrosoftDocs/sdk-api/blob/docs/sdk-api-src/content/winuser/nf-winuser-getpointerpeninfohistory.md#L95-L108) okumuyor. [Basınç aralığı](https://github.com/flutter/flutter/blob/493b58a7/engine/src/flutter/shell/platform/windows/flutter_windows_view.cc#L702-L721) 0–1024, zaman ise gönderim anı. Örneklerin cihazda ne zaman alındığı buradan çıkarılamaz.

[Windows Ink ve Wintab](https://docs.krita.org/en/reference_manual/preferences/tablet_settings.html) ayrı giriş yolları. Bu Flutter yolunda doğrudan Wintab okuyucusu yok. Ink açıkken sürücü PT_PEN verirse kalem basıncı kullanılabilir. Kapalıyken yalnız fare olayları gelirse basınç alınmaz. Sonuç sürücüye bağlı. [Basılı tutarak sağ tıklama ve kalem hareketleri](https://github.com/MicrosoftDocs/win32/blob/docs/desktop-src/tablet/wm-tablet-querysystemgesturestatus-message.md#L99-L108) ayrı sistem seçenekleri. Halkanın, beklemenin veya hareketlerin bu tablette çizimi geciktirdiğine dair ölçüm yok. Sistem ayarlarına ve ekran eşitlemesine dokunulmadı.

[Xournal++](https://github.com/xournalpp/xournalpp/blob/master/src/core/control/tools/StrokeStabilizer.cpp#L18-L58) aritmetik ortalama ve hıza bağlı Gauss filtresi sunuyor. [Krita](https://github.com/KDE/krita/blob/master/libs/ui/tool/kis_tool_freehand_helper.cpp#L477) hızla değişen ağırlıklı yumuşatma ve kuyruklu sabitleme kullanıyor. [Saber türevindeki mevcut kitaplık](https://pub.dev/packages/perfect_freehand/versions/2.5.2+1) son noktayı çizgi tamamlandığında doğrudan kullanıyor. Haricî kod alınmadı.
