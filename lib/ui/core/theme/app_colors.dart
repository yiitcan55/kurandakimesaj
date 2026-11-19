import 'package:flutter/material.dart';

/// Kur'an'da ki Mesaj tasarım paleti — **beyaz + koyu yeşil** (2026-11-18).
///
/// Uygulama YALNIZ açık temada çalışır (kullanıcı kararı 2026-11-18; Ayarlar'da
/// tema seçimi yok). `_pick`'teki koyu değerler artık ulaşılmaz.
/// ponytail: koyu dal ölü kod — koyu tema geri gelmezse sonraki temizlikte sil.
///
/// ponytail: `gold*`/`emerald*`/`cream*` ADLARI tarihsel (eski zümrüt+altın
/// paletten). 300+ çağrı yeri dokunulmadan yeni renge geçsin diye adlar
/// korundu; DEĞERLERİ artık marka yeşili / beyaz / koyu yeşil-siyah:
/// * `gold` ailesi = vurgu yeşili (yüzey, buton, kenarlık, seçili chip).
/// * `goldInk` = yeşil METİN/İKON (AA).
/// * `onGold` = yeşil yüzey üstündeki metin (beyaz).
/// * `emerald950/900` = zemin/kart (beyaz), `cream*` = metin (koyu).
enum AppBrightness { dark, light }

abstract class AppColors {
  static AppBrightness _b = AppBrightness.light;

  /// Aktif paleti ayarlar. Material `Brightness`'tan eşlenir.
  static set brightness(Brightness b) =>
      _b = b == Brightness.light ? AppBrightness.light : AppBrightness.dark;

  /// Aktif palet. `buildAppTheme` global'i geçici değiştirip geri yüklemek
  /// için okur (bkz. app_theme.dart — global mutasyon yarışı düzeltmesi).
  static Brightness get brightness =>
      _light ? Brightness.light : Brightness.dark;
  static bool get _light => _b == AppBrightness.light;

  static Color _pick(Color dark, Color light) => _light ? light : dark;

  // ── Zemin & paneller ───────────────────────────────────────────────────
  static Color get emerald950 =>
      _pick(const Color(0xFF08201A), const Color(0xFFFFFFFF)); // scaffold
  static Color get emerald900 =>
      _pick(const Color(0xFF0D2A20), const Color(0xFFFFFFFF)); // panel / kart
  static Color get emerald850 =>
      _pick(const Color(0xFF0F2C22), const Color(0xFFF7FAF5)); // sheet
  static Color get emerald700 =>
      _pick(const Color(0xFF1E4D38), const Color(0xFFEEF5EA)); // hero üst / ton

  // ── Marka yeşili (SABİT; tarihsel adı "gold") ──────────────────────────
  static const Color gold = Color(0xFF2E7A17);
  static const Color goldBright = Color(0xFF52AE2E);
  static const Color goldSoft = Color(0xFF1F5E1A);

  /// Yeşil tonlu yüzey (ikon kutusu, seçili satır, hap). Opak — üst üste
  /// binen alfa birikmesin diye (`#2E7A17` @≈0.09 beyaz üstünde).
  static const Color goldFaint = Color(0xFFEDF4EA);

  /// Yeşil METİN/İKON (eyebrow, Arapça, sayılar). Beyaz zeminde 7.6:1.
  static Color get goldInk =>
      _pick(const Color(0xFFD4B25B), const Color(0xFF1F5E1A));

  /// Yeşil yüzey ÜSTÜNDEKİ metin/ikon (buton, seçili chip, FAB). `gold` üstünde
  /// 5.4:1, `goldSoft` üstünde 7.6:1.
  static const Color onGold = Color(0xFFFFFFFF);

  // ── Metin ──────────────────────────────────────────────────────────────
  static Color get cream =>
      _pick(const Color(0xFFF3EADB), const Color(0xFF14231A)); // birincil
  static Color get cream2 =>
      _pick(const Color(0xFFE6DCC8), const Color(0xFF3A4A40)); // gövde
  /// İkincil metin. Beyaz zeminde ≥4.5:1 (WCAG AA): 0.70 → ~6.6:1.
  static Color get muted => _pick(
    const Color(0xFFF3EADB),
    const Color(0xFF14231A),
  ).withValues(alpha: _light ? 0.70 : 0.62);

  /// Üçüncül metin — [muted]'tan DAHA SOLUK. 0.62 → ~5.2:1.
  static Color get muted2 => _pick(
    const Color(0xFFF3EADB),
    const Color(0xFF14231A),
  ).withValues(alpha: _light ? 0.62 : 0.55);

  // ── Medya üstü metin (SABİT) ───────────────────────────────────────────
  /// Daima koyu kalan yüzeylerin (Reels videosu, stüdyo önizlemesi) üstündeki
  /// metin. Tema DÖNMEZ — yoksa açık temada koyu üstüne koyu yazılır.
  static const Color onMedia = Color(0xFFF3EADB);
  static final Color onMediaMuted = onMedia.withValues(alpha: 0.72);

  /// Medya letterbox / video arkası dolgu. Tema dönmez.
  static const Color mediaLetterbox = Color(0xFF08201A);

  // ── Durum ──────────────────────────────────────────────────────────────
  // METİN/İKON (ön plan) rolleri. ZEMİN olarak kullanma; dolgulu buton
  // gerekiyorsa `*Surface` + `on*` çifti.

  /// Olumlu durum METNİ/İKONU. Açık 5.6:1.
  static Color get success =>
      _pick(const Color(0xFF5ED27D), const Color(0xFF186B33));

  /// Vurgu / ikincil eylem METNİ/İKONU. Açık 5.7:1.
  static Color get accent =>
      _pick(const Color(0xFFC9856A), const Color(0xFF8C4A2F));

  /// Bilgi METNİ/İKONU. Açık 6.0:1.
  static Color get info =>
      _pick(const Color(0xFF5AA9D6), const Color(0xFF1A5F82));

  /// Yıkıcı eylem METNİ/İKONU. Açık 6.5:1.
  static Color get danger =>
      _pick(const Color(0xFFE8836F), const Color(0xFFA02216));

  /// Uyarı METNİ/İKONU. Açık 5.1:1.
  static Color get warning =>
      _pick(const Color(0xFFE8B54A), const Color(0xFF8A5A00));

  /// Quiz geri bildirimi — [success]/[danger] ile aynı.
  static Color get correct => success;
  static Color get incorrect => danger;

  // ── Durum ZEMİNLERİ (SABİT) + üstlerindeki metin ───────────────────────
  static const Color successSurface = Color(0xFF5ED27D);
  static const Color onSuccess = Color(0xFF08201A); // 8.9:1
  static const Color accentSurface = Color(0xFFC9856A);
  static const Color onAccent = Color(0xFF08201A); // 5.7:1
  static const Color dangerSurface = Color(0xFFA02216);
  static const Color onDanger = Color(0xFFFFF5F3); // 7.2:1

  // ── Hairline / kenarlık ────────────────────────────────────────────────
  /// Kart kenarlığı: soluk yeşil (mockup'taki ince yeşil çerçeve).
  static Color get line =>
      _light ? const Color(0xFFDCE9D6) : gold.withValues(alpha: 0.18);
  static Color get lineSoft => _pick(
    const Color(0xFFF3EADB),
    const Color(0xFF14231A),
  ).withValues(alpha: _light ? 0.08 : 0.07);

  /// Kartların çok hafif yeşil gölgesi (beyaz zeminde derinlik).
  static const List<BoxShadow> cardShadow = [
    BoxShadow(color: Color(0x0F1F5E1A), blurRadius: 18, offset: Offset(0, 6)),
  ];

  // ── Hero / kart gradyanları ────────────────────────────────────────────
  static LinearGradient get heroGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: _light
        ? const [Color(0xFFFFFFFF), Color(0xFFF3F8F0)]
        : const [Color(0xFF1E4D38), Color(0xFF08201A)],
  );

  static LinearGradient get cardGradient => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: _light
        ? const [Color(0xFFFFFFFF), Color(0xFFFFFFFF)]
        : const [Color(0xFF102C22), Color(0xFF0D2A20)],
  );

  // Basılı/etkin kart gradyanı.
  static LinearGradient get cardGradientActive => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: _light
        ? const [Color(0xFFF3F8F0), Color(0xFFEDF4EA)]
        : const [Color(0xFF1B4334), Color(0xFF123528)],
  );

  // Alt menü + Reels vurgu yeşili — marka yeşiliyle AYNI aile.
  static Color get leaf => _pick(const Color(0xFF6CCB45), gold);
  // Video/medya üstünde SABİT (zemin her zaman koyu) — parlak yeşil.
  static const Color leafOnMedia = Color(0xFF6CCB45);
  static const LinearGradient leafGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF3F9324), goldSoft],
  );

  // FAB / birincil dolgu degradesi.
  static const LinearGradient fabGradient = leafGradient;
}
