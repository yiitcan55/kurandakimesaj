import 'dart:math' as math;

/// Video Edit katmanları — `feed_posts.layers` (jsonb).
///
/// K1: gerçek video render YOK. Katmanlar veri olarak saklanır; Reels
/// oynatıcısı, stüdyo önizlemesi ve yönetici önizlemesi AYNI çiziciyle
/// (`LayerStack`) her katmanı zamanına göre arka planın üstüne kurar.
///
/// Sıra = z-sırası (listenin SONU en üstte). Sunucu `is_valid_studio_layers`
/// aynı kuralları uygular; [validateLayers] onun Dart aynasıdır — ikisi
/// birlikte değişmeli.
///
/// Ayet metni ASLA saklanmaz (domain kuralı): yalnız sure/ayet numarası;
/// metin yerel otoriter veriden çözülür.

/// Bir gönderideki en fazla katman / görsel katman — SQL ile aynı.
const int kMaxLayers = 30;
const int kMaxImageLayers = 6;
const int kMaxLayerText = 300;

/// "Hepsi birlikte" ayet katmanında en çok ayet (`a2 - a + 1`).
const int kMaxAyahsTogether = 10;

/// Videodan ayrılan ses katmanı üst sınırı (oynatıcı başına bir AudioPlayer).
const int kMaxAudioLayers = 4;

/// Bir katmanın görünür olması için en kısa süre (sn).
const double kMinLayerSpan = 0.3;

/// Tasarım alanı (mantıksal piksel). Katman konumları bunun 0–1 oranıdır.
const double kDesignWidth = 360;

/// Yazı katmanlarının yazı tipi beyaz listesi — `is_valid_card_style` ve
/// `is_valid_studio_layers` ile BİREBİR aynı (test bunu `kStudioFonts` ile
/// karşılaştırır).
const Set<String> kLayerFonts = {
  'DM Sans',
  'Inter',
  'Poppins',
  'Montserrat',
  'Raleway',
  'Nunito',
  'Lato',
  'Open Sans',
  'Josefin Sans',
  'Quicksand',
  'Work Sans',
  'Cormorant Garamond',
  'Playfair Display',
  'Lora',
  'Merriweather',
  'EB Garamond',
  'Libre Baskerville',
  'Crimson Pro',
  'Cinzel',
  'Alegreya',
  'Spectral',
  'Dancing Script',
  'Great Vibes',
  'Pacifico',
  'Caveat',
  'Satisfy',
  'Sacramento',
  'Parisienne',
  'Bebas Neue',
  'Oswald',
  'Abril Fatface',
  'Comfortaa',
};

final _stickerKey = RegExp(r'^[a-z0-9_]{1,32}$');
final _layerId = RegExp(r'^[A-Za-z0-9_-]{1,16}$');

/// Tüm katman türlerinde ortak: kimlik, zaman aralığı ve yerleşim.
class LayerFrame {
  const LayerFrame({
    required this.id,
    required this.startSec,
    required this.endSec,
    this.x = 0.5,
    this.y = 0.5,
    this.scale = 1,
    this.rotation = 0,
    this.opacity = 1,
  });

  final String id;
  final double startSec;
  final double endSec;

  /// Katman MERKEZİ, tasarım alanının 0–1 oranı.
  final double x;
  final double y;

  /// 0.2–5.
  final double scale;

  /// Radyan, −π..π.
  final double rotation;

  /// 0.1–1.
  final double opacity;

  bool activeAt(double t) => t >= startSec && t < endSec;

  LayerFrame copyWith({
    double? startSec,
    double? endSec,
    double? x,
    double? y,
    double? scale,
    double? rotation,
    double? opacity,
  }) => LayerFrame(
    id: id,
    startSec: startSec ?? this.startSec,
    endSec: endSec ?? this.endSec,
    x: x ?? this.x,
    y: y ?? this.y,
    scale: scale ?? this.scale,
    rotation: rotation ?? this.rotation,
    opacity: opacity ?? this.opacity,
  );

  static double _r3(double v) => (v * 1000).round() / 1000;

  Map<String, Object> toJson() => {
    'id': id,
    's': _r3(startSec),
    'e': _r3(endSec),
    'x': _r3(x),
    'y': _r3(y),
    'sc': _r3(scale),
    'r': _r3(rotation),
    'o': _r3(opacity),
  };

  static LayerFrame? fromJson(Map j) {
    final id = j['id'], s = j['s'], e = j['e'];
    final x = j['x'], y = j['y'], sc = j['sc'], r = j['r'], o = j['o'];
    if (id is! String || !_layerId.hasMatch(id)) return null;
    if (s is! num || e is! num || e <= s || s < 0) return null;
    if (x is! num || y is! num || sc is! num || r is! num || o is! num) {
      return null;
    }
    if (!_in(x, 0, 1) || !_in(y, 0, 1)) return null;
    if (!_in(sc, 0.2, 5) || !_in(r, -math.pi - 0.001, math.pi + 0.001)) {
      return null;
    }
    if (!_in(o, 0.1, 1)) return null;
    return LayerFrame(
      id: id,
      startSec: s.toDouble(),
      endSec: e.toDouble(),
      x: x.toDouble(),
      y: y.toDouble(),
      scale: sc.toDouble(),
      rotation: r.toDouble(),
      opacity: o.toDouble(),
    );
  }
}

bool _in(num v, num lo, num hi) => v >= lo && v <= hi;
bool _isColor(Object? c) => c is int && c >= 0 && c <= 0xFFFFFFFF;

/// Hazır renk filtreleri (Gelişmiş düzenle'nin "Filtre"si, artık nesne başına).
enum FxFilter {
  none('none', 'Yok'),
  mono('mono', 'Siyah-beyaz'),
  sepia('sepia', 'Sepya'),
  warm('warm', 'Sıcak'),
  cool('cool', 'Soğuk'),
  vivid('vivid', 'Canlı'),
  fade('fade', 'Soluk');

  const FxFilter(this.db, this.label);
  final String db;
  final String label;

  static FxFilter? fromDb(Object? v) {
    for (final f in values) {
      if (f.db == v) return f;
    }
    return null;
  }
}

/// En fazla kırpma payı (her kenar), bulanıklık yarıçapı.
const double kFxMaxCrop = 0.45;
const double kFxMaxBlur = 20;

/// Nesne başına görüntü efektleri: Kırp/Döndür · Ayar · Filtre · Bulanıklık.
/// Görsel, video katmanı, kutu (yalnız [blur]) ve arka plan için. JSON'da
/// yalnız varsayılandan farklı alanlar yazılır; SQL `is_valid_layer_fx` aynası.
class LayerFx {
  const LayerFx({
    this.cropL = 0,
    this.cropT = 0,
    this.cropR = 0,
    this.cropB = 0,
    this.quarterTurns = 0,
    this.flipH = false,
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.filter = FxFilter.none,
    this.blur = 0,
  });

  static const LayerFx none = LayerFx();

  /// Kenarlardan kırpılan oran, 0–[kFxMaxCrop] (döndürmeden ÖNCEKİ kaynağa göre).
  final double cropL, cropT, cropR, cropB;

  /// 90°'lik dönüş sayısı, 0–3.
  final int quarterTurns;
  final bool flipH;

  /// −1..1.
  final double brightness, contrast, saturation;
  final FxFilter filter;

  /// 0–[kFxMaxBlur] mantıksal piksel.
  final double blur;

  bool get hasCrop => cropL > 0 || cropT > 0 || cropR > 0 || cropB > 0;
  bool get hasColor =>
      brightness != 0 ||
      contrast != 0 ||
      saturation != 0 ||
      filter != FxFilter.none;
  bool get isNone =>
      !hasCrop && quarterTurns == 0 && !flipH && !hasColor && blur == 0;

  /// Kırpma + döndürmeden sonra en/boy oranı.
  double aspectAfter(double sourceAspect) {
    final w = sourceAspect * (1 - cropL - cropR);
    final h = 1 - cropT - cropB;
    final a = w / h;
    return quarterTurns.isOdd ? 1 / a : a;
  }

  LayerFx copyWith({
    double? cropL,
    double? cropT,
    double? cropR,
    double? cropB,
    int? quarterTurns,
    bool? flipH,
    double? brightness,
    double? contrast,
    double? saturation,
    FxFilter? filter,
    double? blur,
  }) => LayerFx(
    cropL: cropL ?? this.cropL,
    cropT: cropT ?? this.cropT,
    cropR: cropR ?? this.cropR,
    cropB: cropB ?? this.cropB,
    quarterTurns: quarterTurns ?? this.quarterTurns,
    flipH: flipH ?? this.flipH,
    brightness: brightness ?? this.brightness,
    contrast: contrast ?? this.contrast,
    saturation: saturation ?? this.saturation,
    filter: filter ?? this.filter,
    blur: blur ?? this.blur,
  );

  static double _r3(double v) => (v * 1000).round() / 1000;

  Map<String, Object> toJson() => {
    if (hasCrop) 'c': [_r3(cropL), _r3(cropT), _r3(cropR), _r3(cropB)],
    if (quarterTurns != 0) 'q': quarterTurns,
    if (flipH) 'fh': true,
    if (brightness != 0) 'b': _r3(brightness),
    if (contrast != 0) 'k': _r3(contrast),
    if (saturation != 0) 's': _r3(saturation),
    if (filter != FxFilter.none) 'f': filter.db,
    if (blur != 0) 'bl': _r3(blur),
  };

  /// `null` → [none]; geçersiz → null.
  static LayerFx? fromJson(Object? j) {
    if (j == null) return none;
    if (j is! Map) return null;
    const keys = {'c', 'q', 'fh', 'b', 'k', 's', 'f', 'bl'};
    if (j.keys.any((k) => !keys.contains(k))) return null;
    var crop = const [0.0, 0.0, 0.0, 0.0];
    final c = j['c'];
    if (c != null) {
      if (c is! List || c.length != 4) return null;
      if (c.any((v) => v is! num || !_in(v, 0, kFxMaxCrop))) return null;
      crop = [for (final v in c) (v as num).toDouble()];
    }
    final q = j['q'] ?? 0, fh = j['fh'] ?? false;
    final b = j['b'] ?? 0, k = j['k'] ?? 0, s = j['s'] ?? 0;
    final bl = j['bl'] ?? 0;
    final f = j['f'] == null ? FxFilter.none : FxFilter.fromDb(j['f']);
    if (q is! int || !_in(q, 0, 3) || fh is! bool || f == null) return null;
    for (final v in [b, k, s]) {
      if (v is! num || !_in(v, -1, 1)) return null;
    }
    if (bl is! num || !_in(bl, 0, kFxMaxBlur)) return null;
    return LayerFx(
      cropL: crop[0],
      cropT: crop[1],
      cropR: crop[2],
      cropB: crop[3],
      quarterTurns: q,
      flipH: fh,
      brightness: (b as num).toDouble(),
      contrast: (k as num).toDouble(),
      saturation: (s as num).toDouble(),
      filter: f,
      blur: bl.toDouble(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LayerFx && other.toJson().toString() == toJson().toString();

  @override
  int get hashCode => toJson().toString().hashCode;
}

/// Renk efektlerinin TEK 4x5 matrisi (Flutter `ColorFilter.matrix` düzeni:
/// satır başına r,g,b,a çarpanı + 0–255 sapma). Önizleme ve MP4 dışa
/// aktarma aynı matrisi kullanır → aynı görüntü.
List<double> fxMatrix(LayerFx fx) {
  var m = _identity;
  // Sıra: parlaklık → kontrast → doygunluk → hazır filtre.
  if (fx.brightness != 0) m = _mul(_scaleOffset(1, 102 * fx.brightness), m);
  if (fx.contrast != 0) {
    final k = 1 + fx.contrast;
    m = _mul(_scaleOffset(k, 128 * (1 - k)), m);
  }
  if (fx.saturation != 0) m = _mul(_saturate(1 + fx.saturation), m);
  switch (fx.filter) {
    case FxFilter.none:
      break;
    case FxFilter.mono:
      m = _mul(_saturate(0), m);
    case FxFilter.sepia:
      m = _mul(const [
        0.393, 0.769, 0.189, 0, 0, //
        0.349, 0.686, 0.168, 0, 0,
        0.272, 0.534, 0.131, 0, 0,
        0, 0, 0, 1, 0,
      ], m);
    case FxFilter.warm:
      m = _mul(const [
        1.08, 0, 0, 0, 10, //
        0, 1, 0, 0, 4,
        0, 0, 0.88, 0, 0,
        0, 0, 0, 1, 0,
      ], m);
    case FxFilter.cool:
      m = _mul(const [
        0.9, 0, 0, 0, 0, //
        0, 1, 0, 0, 2,
        0, 0, 1.1, 0, 12,
        0, 0, 0, 1, 0,
      ], m);
    case FxFilter.vivid:
      m = _mul(_scaleOffset(1.1, -12.8), _mul(_saturate(1.4), m));
    case FxFilter.fade:
      m = _mul(_scaleOffset(0.85, 30), _mul(_saturate(0.8), m));
  }
  return m;
}

const List<double> _identity = [
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0,
  0, 0, 1, 0, 0,
  0, 0, 0, 1, 0,
];

List<double> _scaleOffset(double k, double o) => [
  k, 0, 0, 0, o, //
  0, k, 0, 0, o,
  0, 0, k, 0, o,
  0, 0, 0, 1, 0,
];

List<double> _saturate(double s) {
  const lr = 0.2126, lg = 0.7152, lb = 0.0722;
  final i = 1 - s;
  return [
    lr * i + s, lg * i, lb * i, 0, 0, //
    lr * i, lg * i + s, lb * i, 0, 0,
    lr * i, lg * i, lb * i + s, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

/// a ∘ b: önce b, sonra a (4x5 matrisler, son sütun sapma).
List<double> _mul(List<double> a, List<double> b) {
  final out = List<double>.filled(20, 0);
  for (var r = 0; r < 4; r++) {
    for (var c = 0; c < 5; c++) {
      var v = c == 4 ? a[r * 5 + 4] : 0.0;
      for (var k = 0; k < 4; k++) {
        v += a[r * 5 + k] * b[k * 5 + c];
      }
      out[r * 5 + c] = v;
    }
  }
  return out;
}

/// Ayet kartında ne gösterilsin.
enum AyahLayerMode {
  arabic('ar', 'Arapça'),
  meal('meal', 'Meal'),
  both('both', 'Arapça + Meal');

  const AyahLayerMode(this.db, this.label);
  final String db;
  final String label;

  static AyahLayerMode? fromDb(Object? v) {
    for (final m in values) {
      if (m.db == v) return m;
    }
    return null;
  }
}

sealed class StudioLayer {
  const StudioLayer(this.frame);
  final LayerFrame frame;

  String get id => frame.id;

  /// JSON tür kodu (`t`).
  String get type;

  /// Kullanıcıya ve yöneticiye gösterilen kısa tür adı.
  String get typeLabel;

  /// Aynı katman, yeni çerçeveyle.
  StudioLayer withFrame(LayerFrame f);

  Map<String, Object> _payload();

  Map<String, Object> toJson() => {'t': type, ...frame.toJson(), ..._payload()};

  /// Bozuk/bilinmeyen öğe → null (çağıran atlar).
  static StudioLayer? fromJson(Object? j) {
    if (j is! Map) return null;
    final frame = LayerFrame.fromJson(j);
    if (frame == null) return null;
    switch (j['t']) {
      case 'txt':
        final tx = j['tx'], f = j['f'], c = j['c'], sz = j['sz'], w = j['w'];
        if (tx is! String || tx.trim().isEmpty || tx.length > kMaxLayerText) {
          return null;
        }
        if (f is! String || !kLayerFonts.contains(f) || !_isColor(c)) {
          return null;
        }
        if (sz is! num || !_in(sz, 12, 60) || w is! num || !_in(w, 0.1, 1)) {
          return null;
        }
        return TextLayer(
          frame,
          text: tx,
          font: f,
          color: c as int,
          size: sz.toDouble(),
          width: w.toDouble(),
        );
      case 'ayah':
        final su = j['su'], a = j['a'], f = j['f'], c = j['c'];
        final sz = j['sz'], w = j['w'];
        final m = AyahLayerMode.fromDb(j['m']);
        if (su is! int || !_in(su, 1, 114) || a is! int || !_in(a, 1, 286)) {
          return null;
        }
        if (m == null || f is! String || !kLayerFonts.contains(f)) return null;
        if (!_isColor(c) || sz is! num || !_in(sz, 12, 60)) return null;
        if (w is! num || !_in(w, 0.1, 1)) return null;
        final a2 = j['a2'] ?? a;
        if (a2 is! int || a2 < a || a2 - a >= kMaxAyahsTogether) return null;
        return AyahLayer(
          frame,
          surah: su,
          ayah: a,
          ayahTo: a2,
          mode: m,
          font: f,
          color: c as int,
          size: sz.toDouble(),
          width: w.toDouble(),
        );
      case 'img':
        final u = j['u'], ar = j['ar'];
        final fx = LayerFx.fromJson(j['fx']);
        if (u is! String || u.isEmpty || ar is! num || !_in(ar, 0.2, 5)) {
          return null;
        }
        if (fx == null) return null;
        return ImageLayer(frame, url: u, aspect: ar.toDouble(), fx: fx);
      case 'vid':
        final u = j['u'], ar = j['ar'], d = j['d'];
        final fx = LayerFx.fromJson(j['fx']);
        if (u is! String || u.isEmpty || ar is! num || !_in(ar, 0.2, 5)) {
          return null;
        }
        if (d is! num || !_in(d, 0.1, 600) || fx == null) return null;
        final snd = j['snd'] ?? false;
        if (snd is! bool) return null;
        return VideoLayer(
          frame,
          url: u,
          aspect: ar.toDouble(),
          durationSec: d.toDouble(),
          fx: fx,
          sound: snd,
        );
      case 'aud':
        final u = j['u'], d = j['d'];
        if (u is! String || u.isEmpty || d is! num || !_in(d, 0.1, 600)) {
          return null;
        }
        return AudioLayer(frame, url: u, durationSec: d.toDouble());
      case 'stk':
        final k = j['k'];
        if (k is! String || !_stickerKey.hasMatch(k)) return null;
        return StickerLayer(frame, key: k);
      case 'box':
        final c = j['c'], bw = j['bw'], bh = j['bh'], rad = j['rad'];
        if (!_isColor(c) || bw is! num || bh is! num || rad is! num) {
          return null;
        }
        if (!_in(bw, 0.02, 1) || !_in(bh, 0.02, 1) || !_in(rad, 0, 48)) {
          return null;
        }
        // Kutuda yalnız bulanıklık (buzlu cam) anlamlı.
        final bl = j['bl'] ?? 0;
        if (bl is! num || !_in(bl, 0, kFxMaxBlur)) return null;
        return BoxLayer(
          frame,
          color: c as int,
          width: bw.toDouble(),
          height: bh.toDouble(),
          radius: rad.toDouble(),
          blur: bl.toDouble(),
        );
    }
    return null;
  }

  /// Liste değilse `[]`; bozuk öğeler atlanır; en fazla [kMaxLayers].
  static List<StudioLayer> listFromJson(Object? j) {
    if (j is! List) return const [];
    final out = <StudioLayer>[];
    for (final item in j) {
      final l = fromJson(item);
      if (l != null) out.add(l);
      if (out.length == kMaxLayers) break;
    }
    return out;
  }

  static List<Map<String, Object>> listToJson(List<StudioLayer> layers) => [
    for (final l in layers) l.toJson(),
  ];
}

/// Serbest yazı — moderasyonda TAM metniyle gösterilir.
final class TextLayer extends StudioLayer {
  const TextLayer(
    super.frame, {
    required this.text,
    this.font = 'DM Sans',
    this.color = 0xFFFFFFFF,
    this.size = 24,
    this.width = 0.8,
  });

  final String text;
  final String font;
  final int color;
  final double size;

  /// Satır kaydırma genişliği, tasarım alanının oranı.
  final double width;

  @override
  String get type => 'txt';
  @override
  String get typeLabel => 'Yazı';

  @override
  TextLayer withFrame(LayerFrame f) => TextLayer(
    f,
    text: text,
    font: font,
    color: color,
    size: size,
    width: width,
  );

  TextLayer copyWith({
    String? text,
    String? font,
    int? color,
    double? size,
    double? width,
  }) => TextLayer(
    frame,
    text: text ?? this.text,
    font: font ?? this.font,
    color: color ?? this.color,
    size: size ?? this.size,
    width: width ?? this.width,
  );

  @override
  Map<String, Object> _payload() => {
    'tx': text,
    'f': font,
    'c': color,
    'sz': size,
    'w': width,
  };
}

/// Ayet / meal kartı — metin saklanmaz, `(surah, ayah)` ile çözülür.
final class AyahLayer extends StudioLayer {
  const AyahLayer(
    super.frame, {
    required this.surah,
    required this.ayah,
    int? ayahTo,
    this.mode = AyahLayerMode.both,
    this.font = 'DM Sans',
    this.color = 0xFFFFFFFF,
    this.size = 20,
    this.width = 0.86,
  }) : ayahTo = ayahTo ?? ayah;

  final int surah;
  final int ayah;

  /// "Hepsi birlikte": [ayah]..[ayahTo] tek kutuda (JSON `a2`).
  final int ayahTo;
  final AyahLayerMode mode;

  /// Meal satırının yazı tipi (Arapça her zaman Amiri Quran).
  final String font;
  final int color;
  final double size;
  final double width;

  @override
  String get type => 'ayah';
  @override
  String get typeLabel => 'Ayet';

  @override
  AyahLayer withFrame(LayerFrame f) => AyahLayer(
    f,
    surah: surah,
    ayah: ayah,
    ayahTo: ayahTo,
    mode: mode,
    font: font,
    color: color,
    size: size,
    width: width,
  );

  AyahLayer copyWith({
    AyahLayerMode? mode,
    String? font,
    int? color,
    double? size,
    double? width,
  }) => AyahLayer(
    frame,
    surah: surah,
    ayah: ayah,
    ayahTo: ayahTo,
    mode: mode ?? this.mode,
    font: font ?? this.font,
    color: color ?? this.color,
    size: size ?? this.size,
    width: width ?? this.width,
  );

  @override
  Map<String, Object> _payload() => {
    'su': surah,
    'a': ayah,
    if (ayahTo != ayah) 'a2': ayahTo,
    'm': mode.db,
    'f': font,
    'c': color,
    'sz': size,
    'w': width,
  };
}

/// Galeriden görsel. Yayından önce [url] yerel dosya yoludur; yayında
/// `post-media` adresine çevrilir (sunucu yalnız kendi klasörünü kabul eder).
final class ImageLayer extends StudioLayer implements MediaLayer {
  const ImageLayer(
    super.frame, {
    required this.url,
    this.aspect = 1,
    this.fx = LayerFx.none,
  });

  @override
  final String url;

  /// En / boy (KAYNAK, efektten önce) — görsel yüklenmeden yer ayrılabilsin.
  @override
  final double aspect;
  @override
  final LayerFx fx;

  @override
  bool get isLocal => !url.startsWith('http');

  @override
  String get type => 'img';
  @override
  String get typeLabel => 'Görsel';

  @override
  ImageLayer withFrame(LayerFrame f) =>
      ImageLayer(f, url: url, aspect: aspect, fx: fx);

  @override
  ImageLayer withUrl(String u) =>
      ImageLayer(frame, url: u, aspect: aspect, fx: fx);

  @override
  ImageLayer withFx(LayerFx v) =>
      ImageLayer(frame, url: url, aspect: aspect, fx: v);

  @override
  Map<String, Object> _payload() => {
    'u': url,
    'ar': aspect,
    if (!fx.isNone) 'fx': fx.toJson(),
  };
}

/// Görsel ve video katmanlarının ortak yüzü (efekt + yükleme). StudioLayer'ı
/// genişletmez: sealed `switch`lerin kapsayıcılığı bozulmasın.
abstract interface class MediaLayer {
  String get url;
  double get aspect;
  LayerFx get fx;
  bool get isLocal;
  StudioLayer withUrl(String u);
  StudioLayer withFx(LayerFx v);
}

/// Galeriden video. [sound] açıksa kendi sesi diğer seslerle karışır (`snd`).
/// [durationSec] kaynak süredir; katman döngüye girmez.
final class VideoLayer extends StudioLayer implements MediaLayer {
  const VideoLayer(
    super.frame, {
    required this.url,
    required this.durationSec,
    this.aspect = 9 / 16,
    this.fx = LayerFx.none,
    this.sound = false,
  });

  @override
  final String url;
  @override
  final double aspect;
  final double durationSec;
  final bool sound;
  @override
  final LayerFx fx;

  @override
  bool get isLocal => !url.startsWith('http');

  @override
  String get type => 'vid';
  @override
  String get typeLabel => 'Video';

  VideoLayer _copy({LayerFrame? f, String? u, LayerFx? x, bool? s}) =>
      VideoLayer(
        f ?? frame,
        url: u ?? url,
        durationSec: durationSec,
        aspect: aspect,
        fx: x ?? fx,
        sound: s ?? sound,
      );

  VideoLayer withSound(bool v) => _copy(s: v);

  @override
  VideoLayer withFrame(LayerFrame f) => _copy(f: f);
  @override
  VideoLayer withUrl(String u) => _copy(u: u);
  @override
  VideoLayer withFx(LayerFx v) => _copy(x: v);

  @override
  Map<String, Object> _payload() => {
    'u': url,
    'ar': aspect,
    'd': (durationSec * 1000).round() / 1000,
    if (!fx.isNone) 'fx': fx.toJson(),
    if (sound) 'snd': true,
  };
}

/// Videodan ayrılan ses — görüntüsü yok, zaman izinde [frame.startSec]'ten
/// başlayıp çalar ve diğer seslerle karışır. Yayından önce [url] yerel yoldur.
final class AudioLayer extends StudioLayer {
  const AudioLayer(super.frame, {required this.url, required this.durationSec});

  final String url;
  final double durationSec;

  bool get isLocal => !url.startsWith('http');

  @override
  String get type => 'aud';
  @override
  String get typeLabel => 'Ses';

  @override
  AudioLayer withFrame(LayerFrame f) =>
      AudioLayer(f, url: url, durationSec: durationSec);

  AudioLayer withUrl(String u) =>
      AudioLayer(frame, url: u, durationSec: durationSec);

  @override
  Map<String, Object> _payload() => {
    'u': url,
    'd': (durationSec * 1000).round() / 1000,
  };
}

/// Uygulamanın kendi çıkartması (`assets/stickers/<key>.png`).
final class StickerLayer extends StudioLayer {
  const StickerLayer(super.frame, {required this.key});

  final String key;

  @override
  String get type => 'stk';
  @override
  String get typeLabel => 'Çıkartma';

  @override
  StickerLayer withFrame(LayerFrame f) => StickerLayer(f, key: key);

  @override
  Map<String, Object> _payload() => {'k': key};
}

/// Yarı saydam kutu / şekil (yazının arkası, çerçeve, şerit).
final class BoxLayer extends StudioLayer {
  const BoxLayer(
    super.frame, {
    this.color = 0x99000000,
    this.width = 0.8,
    this.height = 0.2,
    this.radius = 16,
    this.blur = 0,
  });

  final int color;

  /// Tasarım alanının oranı (genişlik için en, yükseklik için boy).
  final double width;
  final double height;
  final double radius;

  /// Arkasını bulanıklaştırır (buzlu cam), 0–[kFxMaxBlur].
  final double blur;

  @override
  String get type => 'box';
  @override
  String get typeLabel => 'Kutu';

  @override
  BoxLayer withFrame(LayerFrame f) => BoxLayer(
    f,
    color: color,
    width: width,
    height: height,
    radius: radius,
    blur: blur,
  );

  BoxLayer copyWith({
    int? color,
    double? width,
    double? height,
    double? radius,
    double? blur,
  }) => BoxLayer(
    frame,
    color: color ?? this.color,
    width: width ?? this.width,
    height: height ?? this.height,
    radius: radius ?? this.radius,
    blur: blur ?? this.blur,
  );

  @override
  Map<String, Object> _payload() => {
    'c': color,
    'bw': width,
    'bh': height,
    'rad': radius,
    if (blur > 0) 'bl': (blur * 1000).round() / 1000,
  };
}

/// [t] anında görünen katmanlar (sıra korunur → çizim sırası).
List<StudioLayer> activeLayersAt(List<StudioLayer> layers, double t) => [
  for (final l in layers)
    if (l.frame.activeAt(t)) l,
];

/// Sunucu kurallarının Dart aynası (`is_valid_studio_layers`). Yayından önce
/// çağrılır: geçersizse kullanıcıya Türkçe neden döner, null = geçerli.
/// Yerel (henüz yüklenmemiş) görsel yolu burada kabul edilir; sunucu ise
/// yalnız kendi post-media adresini kabul eder.
String? validateLayers(List<StudioLayer> layers, double durationSec) {
  if (layers.isEmpty) return null;
  if (layers.length > kMaxLayers) {
    return 'En fazla $kMaxLayers katman eklenebilir.';
  }
  if (layers.whereType<ImageLayer>().length > kMaxImageLayers) {
    return 'En fazla $kMaxImageLayers görsel katmanı eklenebilir.';
  }
  final ids = <String>{};
  for (final l in layers) {
    if (!ids.add(l.id)) return 'Katman kimliği tekrar ediyor.';
    final f = l.frame;
    if (f.startSec < 0 ||
        f.endSec <= f.startSec ||
        f.endSec > durationSec + 1e-6) {
      return '“${l.typeLabel}” katmanının süresi videonun dışında.';
    }
    // JSON gidiş-dönüşü aynı kuralları (aralık, font, uzunluk) uygular.
    if (StudioLayer.fromJson(l.toJson()) == null) {
      return '“${l.typeLabel}” katmanı geçersiz.';
    }
  }
  return null;
}

/// Kısa, benzersiz katman kimliği.
String newLayerId() {
  final r = math.Random();
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  return List.generate(10, (_) => chars[r.nextInt(chars.length)]).join();
}

/// Reels süresi = en uzun öğe: [fixed] (arka plan videosu, tilavet, müzik,
/// bulunan altyazı) ve video / ses katmanlarının `başlangıç + kaynak süresi`.
double longestItemSec(Iterable<double> fixed, Iterable<StudioLayer> layers) {
  var m = 0.0;
  for (final v in fixed) {
    if (v > m) m = v;
  }
  for (final l in layers) {
    final end = switch (l) {
      AudioLayer a => a.frame.startSec + a.durationSec,
      VideoLayer v => v.frame.startSec + v.durationSec,
      _ => 0.0,
    };
    if (end > m) m = end;
  }
  return m;
}

/// Tilavet metni: cue başına bir ayet katmanı, okunduğu aralıkta görünür.
/// [template] varsa görünümü ve konumu (önceki tilavet katmanı) taşınır.
List<AyahLayer> recitationAyahLayers(
  List<({double start, double end, int surah, int ayah})> cues,
  AyahLayerMode mode, {
  AyahLayer? template,
  required String Function() newId,
}) {
  final f = template?.frame;
  return [
    for (final c in cues)
      AyahLayer(
        LayerFrame(
          id: newId(),
          startSec: c.start,
          endSec: c.end,
          x: f?.x ?? 0.5,
          y: f?.y ?? 0.75,
          scale: f?.scale ?? 1,
          rotation: f?.rotation ?? 0,
          opacity: f?.opacity ?? 1,
        ),
        surah: c.surah,
        ayah: c.ayah,
        mode: mode,
      ).copyWith(
        font: template?.font,
        color: template?.color,
        size: template?.size,
        width: template?.width,
      ),
  ];
}

/// Kullanıcının yüklediği ses dosyasının uzantısı (`mp3` / `m4a` / `aac`);
/// başka bir şeyse (ör. videodan ayrılan `.mp4`) null.
String? userAudioExt(String path) {
  final m = RegExp(r'\.(mp3|m4a|aac)$', caseSensitive: false).firstMatch(path);
  return m?.group(1)!.toLowerCase();
}
