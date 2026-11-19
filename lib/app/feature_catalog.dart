import 'package:flutter/material.dart';
import '../ui/core/app_icons.dart';

import '../domain/models.dart';

/// Bir özellik ekranının tanımı — route, başlık, açıklama, ikon, kategori.
/// Tek kaynak: Tüm Özellikler kataloğunu, placeholder ekranları ve router'ı
/// besler.
///
/// [description] alanları YAZILI ama uzun süre hiçbir ekranda gösterilmiyordu;
/// ana sayfa metin öncelikli satırlara geçince kullanılmaya başlandı.
@immutable
class FeatureDef {
  const FeatureDef({
    required this.route,
    required this.title,
    required this.description,
    required this.icon,
    required this.category,
  });

  final String route;
  final String title;
  final String description;
  final IconData icon;
  final FeatureCategory category;
}

/// 27 özelliğin tam kataloğu. Bölüm başlıklarındaki sayılar kayıt sayısıyla
/// BİREBİR eşleşir — eşleşmezse ya sayı ya kayıt yanlıştır (eskiden başlık 24,
/// gerçek 26; Kur'an 8 yazıp 10 tutuyordu).
const List<FeatureDef> kFeatures = [
  // ── İbadet & Günlük (8) ──
  FeatureDef(route: '/prayer', title: 'Namaz Vakitleri', description: 'Günlük vakitler, sıradaki vakte geri sayım, ezan bildirimi.', icon: PhosphorIconsRegular.clock, category: FeatureCategory.ibadet),
  FeatureDef(route: '/dhikr', title: 'Zikirmatik', description: 'Dijital tesbih, dairesel sayaç, günlük zikir hedefi.', icon: PhosphorIconsRegular.fingerprint, category: FeatureCategory.ibadet),
  FeatureDef(route: '/tasbihat', title: 'Tesbihat', description: 'Namaz sonrası 33-33-33 adımlı rehberli sayaç.', icon: PhosphorIconsRegular.repeat, category: FeatureCategory.ibadet),
  FeatureDef(route: '/dua', title: 'Dua Kitaplığı', description: 'Sebebine göre dualar: Şifa, Rızık, Yolculuk, Sınav, Koruma…', icon: PhosphorIconsRegular.handHeart, category: FeatureCategory.ibadet),
  FeatureDef(route: '/esma', title: 'Esmaü\'l-Hüsna', description: 'Allah\'ın 99 ismi, anlam + okunuş + ezber kartı.', icon: PhosphorIconsRegular.sparkle, category: FeatureCategory.ibadet),
  FeatureDef(route: '/fasting', title: 'Oruç & İmsakiye', description: 'İftar/sahur geri sayımı, Ramazan takvimi, kaza takibi.', icon: PhosphorIconsRegular.moon, category: FeatureCategory.ibadet),
  FeatureDef(route: '/holy-days', title: 'Dini Günler', description: 'Hicri takvim, kandil geri sayımı, yaklaşan özel günler.', icon: PhosphorIconsRegular.calendarBlank, category: FeatureCategory.ibadet),
  FeatureDef(route: '/qibla', title: 'Pusula (Kıble)', description: 'Sensörle Kâbe yönünü gösteren pusula.', icon: PhosphorIconsRegular.compass, category: FeatureCategory.ibadet),

  // ── Kur'an & Öğrenme (10) ──
  FeatureDef(route: '/quran', title: 'Kur\'an Okuma', description: 'Arapça metin, meal ve kısa açıklamalar; sesli okuma ve sepya mod.', icon: PhosphorIconsRegular.bookOpen, category: FeatureCategory.kuran),
  FeatureDef(route: '/daily-ayah', title: 'Günlük Ayet & Hadis', description: 'Her gün yeni ayet ve hadis, paylaşıma hazır.', icon: PhosphorIconsRegular.sun, category: FeatureCategory.kuran),
  FeatureDef(route: '/topical', title: 'Konuya Göre Ayet', description: 'Ruh haline göre (Sabır, Huzur, Umut…) ayet önerisi.', icon: PhosphorIconsRegular.brain, category: FeatureCategory.kuran),
  FeatureDef(route: '/miracles', title: "Kur'an Mucizeleri", description: 'Bilimsel, astronomi, embriyoloji, tarihi, sayısal kategoriler.', icon: PhosphorIconsRegular.flask, category: FeatureCategory.kuran),
  FeatureDef(route: '/memorize', title: 'Sure Ezberi', description: 'Hıfz takibi, ilerleme yüzdesi, tekrar planlayıcı.', icon: PhosphorIconsRegular.graduationCap, category: FeatureCategory.kuran),
  FeatureDef(route: '/juz-tracker', title: 'Cüz / Hizb Takip', description: 'Günlük okuma hedefi, 30 cüz haritası, okuma serisi.', icon: PhosphorIconsRegular.chartDonut, category: FeatureCategory.kuran),
  FeatureDef(route: '/stories', title: 'Peygamber Kıssaları', description: 'Kategorili, kısa okuma süreli anlatımlar, sesli seçenek.', icon: PhosphorIconsRegular.scroll, category: FeatureCategory.kuran),
  FeatureDef(route: '/tajweed', title: 'Tecvid Dersleri', description: 'Kurallar, Arapça örnek, sesli telaffuz, mini quiz.', icon: PhosphorIconsRegular.userSound, category: FeatureCategory.kuran),
  FeatureDef(route: '/quiz', title: 'Sure Quiz', description: 'Sure adları, ayet sayıları, iniş yerleri ve anlamlarını test eden 10 soruluk quiz.', icon: PhosphorIconsRegular.question, category: FeatureCategory.kuran),
  // Okuma istatistiği bir Kur'an ekranıdır — eskiden "İstatistikler (1)" diye
  // ayrı bir bölüm başlığı altındaydı ama böyle bir FeatureCategory yok;
  // hayalet başlık, kategori sayılarının tutmamasının sebebiydi.
  FeatureDef(route: '/progress', title: 'İstatistiklerim', description: 'Ömür boyu okuma istatistikleri, haftalık ayet grafiği.', icon: PhosphorIconsRegular.chartBar, category: FeatureCategory.kuran),

  // ── İçerik & Topluluk (5) ──
  FeatureDef(route: '/studio', title: 'Ayet Kartı Stüdyosu', description: 'Şablon + arka plan + metin ile paylaşılabilir ayet kartı.', icon: PhosphorIconsRegular.magicWand, category: FeatureCategory.icerik),
  FeatureDef(route: '/khatm', title: 'Hatim Halkaları', description: 'Grupça hatim, cüz dağıtımı, ortak ilerleme.', icon: PhosphorIconsRegular.usersThree, category: FeatureCategory.icerik),
  FeatureDef(route: '/collections', title: 'Koleksiyonlar', description: 'Ayetleri kaydet, listele, not al.', icon: PhosphorIconsRegular.bookmarkSimple, category: FeatureCategory.icerik),
  FeatureDef(route: '/ayah-finder', title: 'Ayet Bul', description: 'Görselden hangi ayet olduğunu bul (AI).', icon: PhosphorIconsRegular.scan, category: FeatureCategory.icerik),
  FeatureDef(route: '/meal-edit', title: 'Meal Düzenle', description: 'Videodaki tilaveti tanı, mealini zaman kodlu altyazı olarak izle ve Reels\'te paylaş.', icon: PhosphorIconsRegular.subtitles, category: FeatureCategory.icerik),

  // ── Araçlar (4) ──
  FeatureDef(route: '/zakat', title: 'Zekât Hesaplama', description: 'Nisab eşiği, altın/gümüş/nakit girişleri, %2,5 sonucu (canlı).', icon: PhosphorIconsRegular.calculator, category: FeatureCategory.araclar),
  FeatureDef(route: '/mosque', title: 'Cami Bul', description: 'Yakındaki camileri haritada bul, yol tarifi al.', icon: PhosphorIconsRegular.mosque, category: FeatureCategory.araclar),
  FeatureDef(route: '/donate', title: 'Bağış & Sadaka', description: 'Güvenilir kampanyalar, hızlı bağış, sadaka hatırlatıcısı.', icon: PhosphorIconsRegular.heart, category: FeatureCategory.araclar),
  FeatureDef(route: '/dream', title: 'Rüya Tabiri', description: 'Klasik kaynaklara dayalı, sözlük tabanlı sembol araması.', icon: PhosphorIconsRegular.moonStars, category: FeatureCategory.araclar),
];

/// Ana sayfanın "Keşfet" bölümündeki metin öncelikli kısayol satırları.
///
/// Seçim ölçütü (27 özellikten neden bu 4'ü): **sayfanın üstüyle mükerrer
/// olmayanlar**. Eski 8'li ızgara `/prayer`, `/dhikr`, `/qibla`, `/daily-ayah`'ı
/// da içeriyordu; oysa aynı dört hedef sayfanın en üstünde zaten namaz şeridi,
/// istatistik kartı, Kıble/Cami satırı ve Günün Ayeti hero'su olarak duruyor —
/// kısayol onları keşfedilebilir yapmıyor, yalnızca tekrar ediyordu.
/// Kalan dört rota dört modülü de temsil eder ve ana sayfada başka hiçbir
/// yerden tek dokunuşla açılmaz:
///  • /quran        → "Anla" adımının ana girişi (Kur'an & Öğrenme)
///  • /esma, /dua   → kısa, sık açılan referans ekranları (İbadet & Günlük)
///  • /zakat        → tek "Araçlar" temsilcisi (yüksek niyet, mevsimsel)
/// Geri kalan 23 özelliğe "Tüm Özellikler" kataloğundan erişilir.
///
/// Sunum artık ikon-kutusu ızgarası DEĞİL, [FeatureDef.description] gösteren
/// metin öncelikli satırlardır (DESIGN.md: "ikon-daire ızgarası yok"). Sabit
/// hücre yüksekliği de kalmadı: satırlar içeriğe uyar, yazı ölçeği büyüyünce
/// taşmaz. Personalizasyon bilinçli ertelendi — sabit set kas hafızasını korur.
const List<String> kQuickActionRoutes = ['/quran', '/esma', '/dua', '/zakat'];
