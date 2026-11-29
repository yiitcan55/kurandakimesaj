import 'meal_cues.dart';
import 'studio_layers.dart';

/// Video Edit kartının metin görünümü — `feed_posts.card_style`.
/// Serbest metin taşımaz; sunucu `is_valid_card_style` aynı kuralları uygular.
enum CardTextPos {
  top('top'),
  center('center'),
  bottom('bottom');

  const CardTextPos(this.db);
  final String db;

  static CardTextPos fromDb(Object? v) =>
      values.firstWhere((p) => p.db == v, orElse: () => center);
}

class CardStyle {
  const CardStyle({
    required this.font,
    required this.color,
    required this.size,
    required this.pos,
  });

  final String font;

  /// ARGB32.
  final int color;
  final double size;
  final CardTextPos pos;

  Map<String, Object> toJson() => {
    'font': font,
    'color': color,
    'size': size,
    'pos': pos.db,
  };

  /// Bozuk ya da whitelist dışıysa null — akış düşmez, oynatıcı varsayılan
  /// stile döner.
  static CardStyle? fromJson(Object? j, {Set<String>? allowedFonts}) {
    if (j is! Map) return null;
    final font = j['font'], color = j['color'], size = j['size'];
    if (font is! String) return null;
    if (allowedFonts != null && !allowedFonts.contains(font)) return null;
    if (color is! int || color < 0 || color > 0xFFFFFFFF) return null;
    if (size is! num || size < 12 || size > 60) return null;
    return CardStyle(
      font: font,
      color: color,
      size: size.toDouble(),
      pos: CardTextPos.fromDb(j['pos']),
    );
  }
}

/// Gönderinin en kısa süresi (sn) — sunucu CHECK ile aynı.
const double kMinPostSec = 5;
const double kMaxPostSec = 600;

/// Süre kuralı: otomatik süre (video / tilavet / müzik) ile kullanıcının
/// uzattığı süreden büyük olanı, en az [kMinPostSec].
double effectiveDurationSec({double autoSec = 0, double userSec = 0}) {
  final v = [kMinPostSec, autoSec, userSec].reduce((a, b) => a > b ? a : b);
  return v > kMaxPostSec ? kMaxPostSec : v;
}

/// Ayet sesleri art arda çalınır: her ayetin cue'su bir öncekinin bittiği
/// yerden başlar. [durations] saniye cinsinden, [ayahs] ile aynı sırada.
List<MealCue> cuesFromDurations(
  List<({int surah, int ayah})> ayahs,
  List<double> durations,
) {
  assert(ayahs.length == durations.length);
  final out = <MealCue>[];
  var t = 0.0;
  for (var i = 0; i < ayahs.length && i < kMealCueMax; i++) {
    // Süresi okunamayan ayet (0) en az 1 sn yer kaplar; cue e > s olmalı.
    final d = durations[i] > 0 ? durations[i] : 1.0;
    out.add(
      MealCue(
        startSec: t,
        endSec: t + d,
        surah: ayahs[i].surah,
        ayah: ayahs[i].ayah,
      ),
    );
    t += d;
  }
  return out;
}

/// Video Edit'in yayına eklediği alanlar (`createPost(studio:)`).
class StudioReelExtras {
  const StudioReelExtras({
    required this.durationSec,
    this.recitation = false,
    this.mealOverlay = false,
    this.cardStyle,
    this.layers = const [],
    this.audioStartSec = 0,
    this.userAudioUrl,
    this.bgFx = LayerFx.none,
    this.square = false,
    this.videoAudio = false,
  });
  final double durationSec;

  /// Kare (1:1) gönderi (`feed_posts.square`): Reels katmanları 360×360
  /// tuvale, ortalanmış kare kutuda çizer.
  final bool square;

  /// Arka plan videosunun kendi sesi müzik/tilavet/ses katmanlarıyla birlikte
  /// çalar (`feed_posts.video_audio`); yalnız `kind='video'`.
  final bool videoAudio;

  /// Video arka planın efekti (`feed_posts.bg_fx`); yalnız `kind='video'`.
  final LayerFx bgFx;

  /// Videodan ayrılan, yazarın kendi `post-media` klasörüne yüklenmiş ses
  /// (`feed_posts.user_audio_url`). Yalnız video kaldırılmış 'still' gönderide.
  final String? userAudioUrl;

  /// Küratörlü müziğin başlangıç noktası (sn, `feed_posts.audio_start_sec`);
  /// parça bu andan `durationSec` boyunca çalar.
  final double audioStartSec;

  /// true → Alafasy tilaveti (`meal_cues`'tan türetilir).
  final bool recitation;
  final bool mealOverlay;
  final CardStyle? cardStyle;

  /// Katmanlar (`feed_posts.layers`); görsel katmanlar yüklenmiş olmalı.
  final List<StudioLayer> layers;
}

/// Tilavetli reel'de oynatıcı konumu (sn): sıradaki ayetin cue başlangıcı +
/// o ayetteki konum.
double recitationSec(List<MealCue> cues, int? index, Duration position) {
  if (cues.isEmpty) return 0;
  final i = (index ?? 0).clamp(0, cues.length - 1);
  return cues[i].startSec + position.inMilliseconds / 1000;
}
