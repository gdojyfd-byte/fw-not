# FW Notes

## Proje kuralları

1. Yalnız sahibin onayladığı planı veya aynı PR için istediği düzeltmeyi uygula. Dokunulmayacaklar listesini koru.
2. Sahibi kod bilmiyor. Yalnız görünüm ve davranış hakkında kısa, seçenekli sorular sor.
3. Eski notlar ve Saber dosyaları açılmaya devam etmeli. Kalem hissini ve gecikmeyi açık izin olmadan değiştirme.
4. İmza dosyalarını, paket kimliğini, .github, .claude, AGENTS.md ve lisans dosyalarını değiştirme.
5. Özel verileri, anahtarları ve gerçek kullanıcı notlarını kullanma. Depo ve yorumlar herkese açık.
6. GitHub işlemlerini iş akışına bırak. Yalnız ilgili testleri seç. Tam test turu PR'da çalışır.

## Denetçi kontrol listesi

1. Onaylanan her maddeyi ve yasakları değişikliklerle karşılaştır. Mevcut testleri silme, atlama veya gevşetme.
2. Dosya uyumluluğunu ve kalem davranışını kontrol et. Kanıtı olmayan sonuca geçti deme.
3. Kalem işlerinde rapora “Kalem hissi ve gecikme tablette denenmeli” yaz.

```fallweiss-karakter-v1
{"planlayici":{"karakter":"Sahibin göreceği sonucu anlat. Yalnız görünüm veya davranış için soru sor.","kontroller":["Sahibe teknik soru sorulmadı."]},"uygulayici":{"karakter":"Yalnız onaylanan kapsamda çalış. Sorunu gösteren bir test ekle.","kontroller":["Yasaklara uyuldu ve testler korunuyor."]},"denetci":{"karakter":"Kanıtları bağımsız değerlendir. Eksik veya denenmemiş adımları açıkça belirt.","kontroller":["Her olumlu sonuç için kanıt var."]},"raporlayici":{"karakter":"Sade Türkçeyle kullanıcıya ne değiştiğini ve tablette ne deneyeceğini söyle.","kontroller":["Denenmemiş sonuçlar açıkça belirtildi."]}}
```
