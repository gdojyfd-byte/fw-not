# FW · Seçim ve araç panelleri

Flutter testlerinde Türkçe Android arayüzü, açık uygulama modu ve varsayılan FW vurgusu kullanıldı. Önceki görüntüler PR’ın 4551e12e sürümünden alındı. Silgi için mevcut düğme, araç çubuğuna bağlı olmayan boyut seçici için bileşenin kendisi gösteriliyor.

Ek görünüm testlerini `flutter test test/fw_panel_screenshots.dart` komutuyla çalıştırabilirsiniz. Görüntüler `build/fw-panels/` altına yazılır. Testler açık ve koyu mod, varsayılan ve özel vurgu, 360 × 480 ve 1000 × 820 pencere ile dört çubuk konumunu kapsar.

| Ekran | Önce | Sonra |
|---|---|---|
| Hızlı silme | ![Hızlı silme · Önce](before/slash.png) | ![Hızlı silme · Sonra](after/slash.png) |
| Üçgenin içine yazarken | ![Üçgenin içine yazarken · Önce](before/triangle.png) | ![Üçgenin içine yazarken · Sonra](after/triangle.png) |
| Seçim ve döndürme | ![Seçim ve döndürme · Önce](before/selection.png) | ![Seçim ve döndürme · Sonra](after/selection.png) |
| Köşeden boyutlandırma | ![Köşeden boyutlandırma · Önce](before/resize.png) | ![Köşeden boyutlandırma · Sonra](after/resize.png) |
| Diğer işlemler | ![Diğer işlemler · Önce](before/more.png) | ![Diğer işlemler · Sonra](after/more.png) |
| Seçim rengi | ![Seçim rengi · Önce](before/selection-color.png) | ![Seçim rengi · Sonra](after/selection-color.png) |
| Seçim kalınlığı | ![Seçim kalınlığı · Önce](before/width.png) | ![Seçim kalınlığı · Sonra](after/width.png) |
| Seçim açısı | ![Seçim açısı · Önce](before/angle.png) | ![Seçim açısı · Sonra](after/angle.png) |
| Kementi çizerken | ![Kementi çizerken · Önce](before/closure.png) | ![Kementi çizerken · Sonra](after/closure.png) |
| Kement ayarları | ![Kement ayarları · Önce](before/lasso.png) | ![Kement ayarları · Sonra](after/lasso.png) |
| Dolma kalem | ![Dolma kalem · Önce](before/fountain.png) | ![Dolma kalem · Sonra](after/fountain.png) |
| Tükenmez kalem | ![Tükenmez kalem · Önce](before/ballpoint.png) | ![Tükenmez kalem · Sonra](after/ballpoint.png) |
| Şekil kalemi | ![Şekil kalemi · Önce](before/shape.png) | ![Şekil kalemi · Sonra](after/shape.png) |
| Kurşun kalem | ![Kurşun kalem · Önce](before/pencil.png) | ![Kurşun kalem · Sonra](after/pencil.png) |
| Fosforlu kalem | ![Fosforlu kalem · Önce](before/marker.png) | ![Fosforlu kalem · Sonra](after/marker.png) |
| İmleç önizlemesi | ![İmleç önizlemesi · Önce](before/cursor.png) | ![İmleç önizlemesi · Sonra](after/cursor.png) |
| Renk | ![Renk · Önce](before/color.png) | ![Renk · Sonra](after/color.png) |
| Boyut bileşeni | ![Boyut bileşeni · Önce](before/size.png) | ![Boyut bileşeni · Sonra](after/size.png) |
| Metin | ![Metin · Önce](before/text.png) | ![Metin · Sonra](after/text.png) |
| Silgi düğmesi | ![Silgi düğmesi · Önce](before/eraser.png) | ![Silgi düğmesi · Sonra](after/eraser.png) |
| Dışa aktarma | ![Dışa aktarma · Önce](before/export.png) | ![Dışa aktarma · Sonra](after/export.png) |
