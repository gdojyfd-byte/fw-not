# Tablet kaydı

Yeni PR testleri istendiğinde ana dalın `fw-visuals.yml` akışı çalışır. Daha önce açılmış bir PR için Actions → FW Notes visuals → Run workflow bölümünde `main` seçilip PR numarası girilir. Yalnız bu depodan main’e açılmış güncel PR kabul edilir.

`capture.py` ortak atayı ve PR ucunu ayrı Linux derlemelerinde hazırlar. İki derleme de ana dalın Flutter sürümünü ve `replay.dart` girişini kullanır. Kaynak arşivi derleyiciye verilir. Ağsız oynatıcıya yalnız derlenmiş uygulama, Flutter motoru ve boş çıktı alanı bağlanır. Gerçek editör sanal Flutter ekranında açılır. Uygulama başlatıcısı ve fiziksel kalem sürücüsü sınanmaz.

Değişen Dart dosyalarına göre en çok iki senaryo çalışır. Sanal saat, basınç örnekleri ve boş not iki tarafta aynıdır. Her yön ve tema için son görünür fark tercih edilir. Bir renk kanalında en az 3 basamak değişmiş en az 4 piksel gerekir. Hiçbir eşleşme veya fark yoksa yalnız açıklama yayımlanır.

- `fallweiss-gorsel-kontrol-pr-<numara>-<tam uç>` içinde sekiz `not--<light|dark>--<800|1440>--<before|after>.png` veya tek `visual-failure.txt` bulunur.
- `fallweiss-denetci-video` içinde `deneme.webm`, `steps.json` ve `status.json` bulunur. Video iki sürümü yan yana, kalem hareketini yavaşlatarak gösterir. Görüntüler ve video üç gün saklanır.

Python 3 ve Pillow ile `python3 -B -m unittest discover .github/visuals` seçim ve güvenlik kurallarını sınar. Bu testler cihaz performansını ölçmez. Kalem hissi ve gecikme tablette denenmeli.
