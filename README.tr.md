<p align="center"><img src="docs/icon.png" width="112" alt="Zola Fresh"></p>

# Zola Fresh · Ücretsiz Mac temizleme ve video sıkıştırma

**[Mac için indir](https://github.com/galipcandmr/zola-fresh-mac-cleaner/releases/latest/download/Zola-Fresh-Apple-Silicon.zip)** · [Sürüm notları](https://github.com/galipcandmr/zola-fresh-mac-cleaner/releases/latest) · [English](README.md)

Apple Silicon işlemcili ve macOS 14 veya üzeri yüklü Mac’ler içindir. Ücretsizdir. Üyelik gerekmez. Videolar, tarama sonuçları ve dosyalar Mac’inde işlenir.

## Kurulum

ZIP dosyasını aç ve **Zola Fresh.app** dosyasını Uygulamalar’a taşı. FFmpeg ve FFprobe pakete dahildir. Bu sürüm ad hoc imzalıdır ve Apple tarafından noter onayı almamıştır. macOS açılışı engelleyebilir. Sürüm sayfasındaki SHA-256 değerini kontrol edebilir veya [kaynak kodundan derleyebilirsin](README.md#build-from-source).

## Mac’te yer açma

![Akıllı temizlik](docs/cleanup.png)

**Akıllı Temizlik → Mac’i tara** ile başla. İstersen taramaya video klasörünü ekle. Sonuçlarda temizlik seçimini, incelemeye ayrılan dosyaları ve tahmini video tasarrufunu ayrı ayrı görebilirsin.

**Büyük ve kopya dosyalar** ile aynı içerikleri karşılaştır. **Kurgu Diskleri** harici sürücülerdeki eski önizlemeleri ve render dosyalarını bulur. Önemli klasörlerini **Ayarlar → Koruma** bölümüne ekle.

## 4K videoları 1080p’ye küçültme

![Video kuyruğu](docs/video.png)
**Video sıkıştır** bölümüne bir klasör veya birden fazla video bırak. Zola Fresh alt klasörleri tarar. Boyutu artması beklenen videolar başlangıçta seçilmez. Turuncu tahminleri kontrol et. Kayıt konumunu seç ve Sıkıştır’a bas. Kuyruktaki paylaşım simgesi yerel dosya yollarını içeren bir JSON raporu kaydeder.

- **Hızlı** mod HEVC kodlayıcısına hız önceliği verir. **Klasik** mod Zola Compress 2.3’ün kalite ayarlarını kullanır. İkisi de Lanczos ile en boy oranını korur. Hedef 8 bit için 30, 10 bit için 40 Mbps. 49 fps ve üzerinde 5 Mbps eklenir.
- **Otomatik** mod 8 GB Mac’te tek video çalıştırır. En az 16 GB ve 10 çekirdekte iki, 48 GB ve 20 çekirdekte üç eşzamanlı işe izin verir. Bellek baskısı, yüksek sıcaklık veya düşük güç modunda sonraki işler için paralelliği düşürür.
- **Doğrulama** süreyi, yönü, boyutları, bilinen kare sayısını, kare hızını, ses biçimini, bit derinliğini ve mevcut renk etiketlerini kontrol eder. Hızlı kontrolde baş, orta ve sondan örnekler çözülür. Tam doğrulama tüm çıktıyı okur. Bu kontroller görsel eşdeğerliği garanti etmez.
- **Sınırlar** 1080p’ye geçiş kayıplıdır. Standart SDR 4:2:0 videolar hedeflenir. HDR, ProRes 4:2:2, alfa, gömülü altyazı, çoklu görüntü ve özel piksel oranlı kaynaklar atlanır. MOV içine kopyalanamayan sesler hata verir. Kamera verilerinin ve özel metadata kanallarının tamamı taşınmayabilir.
- **Orijinaller** otomatik olarak kaldırılmaz. Önce çıktıyı izle, yedeğini doğrula ve projelerde kaynak bağlantılarını kontrol et. Yalnızca doğrulanmış daha küçük çıktılar için ayrı onayla orijinali Çöp Kutusu’na taşıyabilirsin. Bu işlem proje bağlantılarını güncellemez. Çöp Kutusu boşaltılana kadar yer açılmaz.

**Akıllı Temizlik** içinde isteğe bağlı bir video klasörü seç ve Mac’i tara. Video tahmini mevcut kuyruktaki seçimi de içerir. En çok yer kaplayan kategorilerden dosya listesine geç. Yaş filtresi dosyanın veya listelenen klasörün kendi değişiklik tarihine bakar. Alt klasörlerdeki her dosyanın son kullanımını göstermez. Özel Temizlik’te seçimleri elle incele. Açık kurgu uygulamalarını önce kapat.

**Ayarlar → Koruma** içinden proje klasörlerini işaretle. Varsayılan temizlik işlemi Çöp Kutusu’na taşır. Kalıcı silmeyi açarsan bu işlem geri alınamaz. Bazı sistem konumları için Tam Disk Erişimi gerekebilir. Menü çubuğundaki otomatik analiz isteğe bağlıdır ve dosya kaldırmaz.

### Yapay Zekâ Araçları

Claude, Antigravity ve Codex için ayrı bir inceleme ekranı sunar. **Artıkları tara** ile tanınan Chromium web, kod ve grafik önbelleklerini ve varsayılan olarak 14 günden eski .log dosyalarını listele. Yaş sınırı yalnızca günlüklere uygulanır. Proje ve sohbet klasörleri, ayarlar, çalışma alanları ve oturum veritabanları bu taramanın dışında kalır.

Hiçbir öğe otomatik seçilmez. Uygulamayı kapat, Finder simgesiyle konumu incele, seçimini yap ve onayla. Dosya listesi, boyutu, kimliği veya değişiklik tarihi değişmişse işlem atlanır. Bu ekran yalnızca Çöp Kutusu’na taşır. Önbellek temizliği yeniden indirme gerektirebilir ve günlükler sorun giderme için değerli olabilir.


Zola Fresh işine yaradıysa [GitHub’da yıldız vererek](https://github.com/galipcandmr/zola-fresh-mac-cleaner) başka Mac kullanıcılarının da bulmasına yardımcı olabilirsin. Hata bildirirken dosya yollarını ve müşteri bilgilerini gizle.
