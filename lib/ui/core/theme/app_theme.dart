import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

/// Köşe yarıçapı token'ları — 3 katman (Flutter Planı.html §04).
abstract class AppRadii {
  static const double sm = 12.0;
  static const double md = 18.0;
  static const double lg = 28.0;

  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius sheetTop = BorderRadius.vertical(
    top: Radius.circular(lg),
  );

  // Sohbet baloncuğu — Mesajlar ve AI asistan tek dili paylaşır.
  static const double bubble = 16.0;
  static const double bubbleTail = 4.0;

  /// Sohbet baloncuğu köşe yarıçapı. Üst köşeler yumuşak; gönderen tarafında
  /// (`mine`) sağ-alt kuyruk, karşı tarafta sol-alt kuyruk sivrilir.
  static BorderRadius chatBubble({required bool mine}) => BorderRadius.only(
    topLeft: const Radius.circular(bubble),
    topRight: const Radius.circular(bubble),
    bottomLeft: Radius.circular(mine ? bubble : bubbleTail),
    bottomRight: Radius.circular(mine ? bubbleTail : bubble),
  );
}

/// Animasyon süre + eğri token'ları. Bol animasyonun tutarlı temposu için
/// tüm geçiş/giriş animasyonları bu değerleri kullanır.
abstract class AppDurations {
  static const Duration fast = Duration(milliseconds: 180);
  static const Duration normal = Duration(milliseconds: 320);
  static const Duration slow = Duration(milliseconds: 520);
  static const Duration entrance = Duration(milliseconds: 650);
  static const Duration stagger = Duration(milliseconds: 60);

  static const Curve easeOut = Curves.easeOutCubic;
  static const Curve emphasized = Curves.easeOutQuart;
  static const Curve spring = Curves.elasticOut;
}

/// Tipografi yardımcıları — Cormorant Garamond (başlık), DM Sans (gövde),
/// Amiri Quran (Arapça). google_fonts ile çalışma zamanında çekilir.
abstract class AppTypography {
  static TextStyle display({
    double size = 34,
    FontWeight weight = FontWeight.w700,
    Color? color,
  }) => GoogleFonts.cormorantGaramond(
    fontSize: size,
    fontWeight: weight,
    height: 1.05,
    letterSpacing: -0.5,
    color: color ?? AppColors.cream,
    // Cormorant varsayılanı eski tarz rakam ("1" → "I" gibi, "7" taşar);
    // sure numaraları / sayaçlar için düz (lining) rakam.
    fontFeatures: const [FontFeature.liningFigures()],
  );

  static TextStyle body({
    double size = 15.5,
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) => GoogleFonts.dmSans(
    fontSize: size,
    fontWeight: weight,
    height: 1.5,
    color: color ?? AppColors.cream2,
  );

  static TextStyle eyebrow() => GoogleFonts.dmSans(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 2.4,
    color: AppColors.goldInk,
  );
}

/// Arapça hat metni için ortak stil (RTL, Amiri Quran).
TextStyle arabicStyle({double size = 26, Color? color}) =>
    GoogleFonts.amiriQuran(
      fontSize: size,
      height: 1.9,
      color: color ?? AppColors.goldInk,
    );

/// Material 3 tema — seed = marka yeşili, yüzey = beyaz (yalnız açık tema).
/// [brightness] aktif paleti belirler; `AppColors` getter'ları buna göre döner.
ThemeData buildAppTheme(Brightness brightness) {
  // ThemeData içindeki AppColors getter'larının doğru paleti döndürmesi için
  // global brightness'ı bu tema kurulmadan ÖNCE ayarla. Renkler ThemeData'ya
  // somut değer olarak gömülür, dolayısıyla sonraki tema kurulumu bunu bozmaz.
  //
  // SAFLIK: global'i KALICI değiştirmiyoruz. `theme:` ve `darkTheme:` arka
  // arkaya değerlendirildiği için eskiden global her zaman son çağrıda
  // (dark) kalıyordu; `MaterialApp.builder` alt-ağacının DIŞINDA renk okuyan
  // her yer (route inşası, showModalBottomSheet/showDialog argümanları,
  // ScaffoldMessenger) yanlış paleti alıyordu. Çıkışta geri yükle.
  final previous = AppColors.brightness;
  try {
    return _buildAppTheme(brightness);
  } finally {
    AppColors.brightness = previous;
  }
}

ThemeData _buildAppTheme(Brightness brightness) {
  AppColors.brightness = brightness;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.gold,
        brightness: brightness,
        surface: AppColors.emerald900,
      ).copyWith(
        primary: AppColors.gold,
        secondary: AppColors.goldBright,
        onPrimary: AppColors.onGold,
        onSurface: AppColors.cream,
        surfaceContainerHighest: AppColors.emerald850,
      );

  final baseText = GoogleFonts.dmSansTextTheme(
    (brightness == Brightness.dark ? ThemeData.dark() : ThemeData.light())
        .textTheme,
  );
  final textTheme = baseText.copyWith(
    displayLarge: AppTypography.display(size: 56, color: AppColors.cream),
    displayMedium: AppTypography.display(size: 44, color: AppColors.cream),
    headlineMedium: AppTypography.display(size: 30, color: AppColors.cream),
    headlineSmall: AppTypography.display(size: 24, color: AppColors.cream),
    titleLarge: AppTypography.display(size: 22, color: AppColors.cream),
    bodyLarge: AppTypography.body(size: 16, color: AppColors.cream2),
    bodyMedium: AppTypography.body(size: 14.5, color: AppColors.cream2),
    labelLarge: AppTypography.body(
      size: 14,
      weight: FontWeight.w600,
      color: AppColors.cream,
    ),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: AppColors.emerald950,
    colorScheme: scheme,
    textTheme: textTheme,
    splashColor: AppColors.goldFaint,
    highlightColor: AppColors.goldFaint,
    // İkon = ön plan → goldInk.
    iconTheme: IconThemeData(color: AppColors.goldInk),
    dividerColor: AppColors.lineSoft,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      foregroundColor: AppColors.cream,
    ),
    // AppCard ile AYNI dil (radius 22, line kenarlık, soluk yeşil gölge) →
    // kalan ham `Card` kullanımları (dua/dini günler hatırlatıcıları) uyar.
    cardTheme: CardThemeData(
      color: AppColors.emerald900,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shadowColor: const Color(0x331F5E1A),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        side: BorderSide(color: AppColors.line, width: 1.2),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: AppColors.goldInk,
      titleTextStyle: AppTypography.body(
        size: 15,
        weight: FontWeight.w600,
        color: AppColors.cream,
      ),
      subtitleTextStyle: AppTypography.body(size: 12.5, color: AppColors.muted),
      leadingAndTrailingTextStyle: AppTypography.body(
        size: 14,
        weight: FontWeight.w600,
        color: AppColors.goldInk,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: AppColors.emerald850,
      modalBackgroundColor: AppColors.emerald850,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.sheetTop),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.emerald900,
      hintStyle: AppTypography.display(
        size: 18,
        weight: FontWeight.w500,
        color: AppColors.muted,
      ),
      prefixIconColor: AppColors.goldInk,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      enabledBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        borderSide: BorderSide(color: AppColors.line, width: 1.4),
      ),
      border: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        borderSide: BorderSide(color: AppColors.line, width: 1.4),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
        borderSide: BorderSide(color: AppColors.gold, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.gold,
        foregroundColor: AppColors.onGold,
        // Minimal: 44 px yükseklik (dokunma hedefi tabanı), iri dolgu yok.
        textStyle: AppTypography.body(size: 14, weight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 20),
        minimumSize: const Size(64, 44),
        iconSize: 18,
        shape: const StadiumBorder(),
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.goldInk,
        side: BorderSide(color: AppColors.line, width: 1.4),
        textStyle: AppTypography.body(size: 14, weight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 20),
        minimumSize: const Size(64, 44),
        iconSize: 18,
        shape: const StadiumBorder(),
      ),
    ),
    // Tüm Sureler / Favoriler tarzı: seçili = dolu koyu yeşil + beyaz + check.
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        side: WidgetStatePropertyAll(
          BorderSide(color: AppColors.line, width: 1.4),
        ),
        textStyle: WidgetStatePropertyAll(
          AppTypography.display(size: 16, weight: FontWeight.w700),
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? AppColors.goldSoft
              : AppColors.emerald900,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? AppColors.onGold
              : AppColors.cream,
        ),
        iconColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? AppColors.onGold
              : AppColors.goldInk,
        ),
      ),
    ),
    // M3 varsayılanı: mor-gri yüzey tonu + 28 radius → tema dışı duruyordu.
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.emerald900,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.lgAll),
      titleTextStyle: AppTypography.display(size: 22),
      contentTextStyle: AppTypography.body(size: 14.5),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.cream,
      contentTextStyle: AppTypography.body(size: 14, color: Colors.white),
      actionTextColor: AppColors.leafOnMedia,
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.smAll),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: AppColors.gold,
      linearTrackColor: AppColors.goldFaint,
      circularTrackColor: Colors.transparent,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppColors.gold
            : Colors.transparent,
      ),
      checkColor: const WidgetStatePropertyAll(AppColors.onGold),
      side: BorderSide(color: AppColors.goldInk, width: 1.6),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(5)),
      ),
    ),
    // Kapalı anahtar gri-siyah değil: soluk yeşil ray + beyaz top.
    switchTheme: SwitchThemeData(
      // Kapalıyken beyaz top soluk rayda kayboluyordu → yeşil ton.
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? Colors.white
            : AppColors.goldInk.withValues(alpha: 0.55),
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppColors.gold
            : AppColors.line,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: AppColors.gold,
      foregroundColor: AppColors.onGold,
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
    ),
  );
}
