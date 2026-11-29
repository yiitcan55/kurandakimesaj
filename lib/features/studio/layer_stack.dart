import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../domain/studio_layers.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../quran/quran_screens.dart' show surahAyahsProvider;
import 'studio_fonts.dart';

/// Katmanların TEK çizicisi — stüdyo önizlemesi, Reels oynatıcısı ve
/// yönetici önizlemesi aynı widget'ı kullanır: yöneticinin onayladığı görüntü
/// kullanıcının gördüğüyle aynıdır.
///
/// Kendi boyutu [designSize] (ör. 360×640); çağıran `FittedBox` ile ekrana
/// sığdırır. Konumlar tasarım alanının 0–1 oranıdır.
///
/// [editing] açıkken katmanlar dokunulabilir: dokun → seç, sürükle → taşı,
/// iki parmak → ölçekle/döndür ([onFrameChanged]).
class LayerStack extends StatefulWidget {
  const LayerStack({
    super.key,
    required this.layers,
    required this.t,
    this.designSize = const Size(360, 640),
    this.editing = false,
    this.selectedId,
    this.onSelect,
    this.onFrameChanged,
    this.muted = false,
  });

  final List<StudioLayer> layers;

  /// Sesli video katmanları ve ses katmanları susar (Reels sessiz düğmesi).
  final bool muted;

  /// Gönderi saati (sn). Yalnız `start ≤ t < end` katmanlar çizilir.
  final double t;
  final Size designSize;
  final bool editing;
  final String? selectedId;
  final ValueChanged<String>? onSelect;
  final void Function(String id, LayerFrame frame)? onFrameChanged;

  @override
  State<LayerStack> createState() => _LayerStackState();
}

class _LayerStackState extends State<LayerStack> {
  final _boxKey = GlobalKey();
  LayerFrame? _gestureStart;
  Offset? _gestureOrigin;
  int _pointers = 0;

  /// Ekran koordinatı → tasarım birimi (FittedBox ölçeği dahil).
  Offset _toDesign(Offset global) {
    final box = _boxKey.currentContext?.findRenderObject() as RenderBox?;
    return box?.globalToLocal(global) ?? Offset.zero;
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.designSize;
    // Ses katmanı görüntü değildir; tuvalde yer kaplamaz.
    final active = activeLayersAt(
      widget.layers,
      widget.t,
    ).where((l) => l is! AudioLayer);
    return SizedBox.fromSize(
      key: _boxKey,
      size: size,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          for (final l in active) _positioned(l, size),
          // Ses katmanları zamanı dışında da kurulu kalır: oynatıcı her
          // girişte yeniden açılmasın. Görüntüleri yok.
          for (final l in widget.layers.whereType<AudioLayer>())
            LayerAudio(
              key: ValueKey(l.id),
              layer: l,
              t: widget.t,
              muted: widget.muted,
            ),
        ],
      ),
    );
  }

  Widget _positioned(StudioLayer l, Size size) {
    final f = l.frame;
    Widget child = Opacity(
      opacity: f.opacity.clamp(0.1, 1.0),
      child: LayerContent(
        layer: l,
        designSize: size,
        t: widget.t,
        muted: widget.muted,
      ),
    );
    // Seçim çerçevesi dönüşümün İÇİNDE: katmanla birlikte döner/ölçeklenir.
    if (widget.editing && widget.selectedId == l.id) {
      child = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.leafOnMedia, width: 1.5),
        ),
        child: child,
      );
    }
    child = Transform.rotate(
      angle: f.rotation,
      child: Transform.scale(scale: f.scale, child: child),
    );
    if (widget.editing) {
      child = GestureDetector(
        key: Key('layer_${l.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onSelect?.call(l.id),
        onScaleStart: (d) {
          widget.onSelect?.call(l.id);
          _gestureStart = f;
          _gestureOrigin = _toDesign(d.focalPoint);
          _pointers = d.pointerCount;
        },
        onScaleUpdate: (d) {
          // Parmak sayısı değişince odak noktası (parmakların ortası) sıçrar:
          // mevcut durumdan yeniden çapala. Ölçek/dönüş o andan itibaren
          // göreli değildir (d.scale yeni jestte 1'den başlamaz) — bu yüzden
          // yalnız konumu taşıyoruz, ölçek/dönüş için başlangıç = şimdiki.
          if (d.pointerCount != _pointers) {
            _pointers = d.pointerCount;
            final now = widget.layers.where((x) => x.id == l.id).firstOrNull;
            final current = now?.frame ?? f;
            _gestureStart = current.copyWith(
              scale: current.scale / (d.scale == 0 ? 1 : d.scale),
              rotation: current.rotation - d.rotation,
            );
            _gestureOrigin = _toDesign(d.focalPoint).translate(
              -(current.x - _gestureStart!.x) * size.width,
              -(current.y - _gestureStart!.y) * size.height,
            );
          }
          final start = _gestureStart, origin = _gestureOrigin;
          if (start == null || origin == null) return;
          final delta = _toDesign(d.focalPoint) - origin;
          widget.onFrameChanged?.call(
            l.id,
            start.copyWith(
              x: (start.x + delta.dx / size.width).clamp(0.0, 1.0),
              y: (start.y + delta.dy / size.height).clamp(0.0, 1.0),
              scale: (start.scale * d.scale).clamp(0.2, 5.0),
              rotation: _wrapAngle(start.rotation + d.rotation),
            ),
          );
        },
        onScaleEnd: (_) {
          _gestureStart = null;
          _gestureOrigin = null;
        },
        child: child,
      );
    }
    // Merkez (x, y) noktasına yerleştir: sol-üst köşe + kendi yarısı kadar geri.
    // Kimlikle anahtarla: katman zamanı gelip gidince komşular yeniden
    // kurulmasın (görsel titremesi, süren jestin elden düşmesi).
    return Positioned(
      key: ValueKey(l.id),
      left: f.x * size.width,
      top: f.y * size.height,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: child,
      ),
    );
  }

  static double _wrapAngle(double a) {
    var r = a;
    while (r > math.pi) {
      r -= 2 * math.pi;
    }
    while (r < -math.pi) {
      r += 2 * math.pi;
    }
    return r;
  }
}

/// Uygulamanın kendi çıkartmaları — Phosphor ikon fontundan (MIT, bkz.
/// assets/fonts/phosphor/LICENSE). Kullanıcı görseli DEĞİL: moderasyon yükü
/// yok. Anahtar `StickerLayer.key` olarak saklanır; bilinmeyen anahtar
/// (ileride kaldırılan) ilk çıkartmaya düşer.
const Map<String, IconData> kStickers = {
  'moon_stars': IconData(0xe58e, fontFamily: 'PhosphorFill'),
  'moon': IconData(0xe330, fontFamily: 'PhosphorFill'),
  'star': IconData(0xe46a, fontFamily: 'PhosphorFill'),
  'star_four': IconData(0xe6a4, fontFamily: 'PhosphorFill'),
  'sparkle': IconData(0xe6a2, fontFamily: 'PhosphorFill'),
  'mosque': IconData(0xecee, fontFamily: 'PhosphorFill'),
  'hands_praying': IconData(0xecc8, fontFamily: 'PhosphorFill'),
  'heart': IconData(0xe2a8, fontFamily: 'PhosphorFill'),
  'flower': IconData(0xe75e, fontFamily: 'PhosphorFill'),
  'flower_lotus': IconData(0xe6cc, fontFamily: 'PhosphorFill'),
  'leaf': IconData(0xe2da, fontFamily: 'PhosphorFill'),
  'sun': IconData(0xe472, fontFamily: 'PhosphorFill'),
  'drop': IconData(0xe210, fontFamily: 'PhosphorFill'),
  'crown': IconData(0xe614, fontFamily: 'PhosphorFill'),
};

/// Yazı her zeminde okunsun (video/görsel üstü).
const _shadow = [
  Shadow(color: Color(0x99000000), blurRadius: 8, offset: Offset(0, 2)),
];

/// Nesne efektlerini ([LayerFx]) bir içeriğe uygular. [size] efektten SONRAKİ
/// (kırpılmış + döndürülmüş) kutudur; [child] kaynağın tamamını doldurur.
/// Sıra: renk → bulanıklık → kırpma → aynalama → 90° dönüş. MP4 dışa
/// aktarma (native) aynı sırayı izler.
class FxView extends StatelessWidget {
  const FxView({
    super.key,
    required this.fx,
    required this.size,
    required this.child,
  });

  final LayerFx fx;
  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (fx.isNone) return SizedBox.fromSize(size: size, child: child);
    // Dönüşten önceki kutu.
    final pre = fx.quarterTurns.isOdd ? size.flipped : size;
    final kw = 1 - fx.cropL - fx.cropR, kh = 1 - fx.cropT - fx.cropB;
    final full = Size(pre.width / kw, pre.height / kh);
    Widget c = SizedBox.fromSize(size: full, child: child);
    if (fx.hasColor) {
      c = ColorFiltered(
        colorFilter: ColorFilter.matrix(fxMatrix(fx)),
        child: c,
      );
    }
    if (fx.blur > 0) {
      c = ImageFiltered(
        imageFilter: ImageFilter.blur(
          sigmaX: fx.blur,
          sigmaY: fx.blur,
          tileMode: TileMode.decal,
        ),
        child: c,
      );
    }
    if (fx.hasCrop) {
      double align(double a, double b) => a + b == 0 ? 0 : 2 * a / (a + b) - 1;
      c = ClipRect(
        child: OverflowBox(
          minWidth: full.width,
          maxWidth: full.width,
          minHeight: full.height,
          maxHeight: full.height,
          alignment: Alignment(
            align(fx.cropL, fx.cropR),
            align(fx.cropT, fx.cropB),
          ),
          child: c,
        ),
      );
    }
    c = SizedBox.fromSize(size: pre, child: c);
    if (fx.flipH) c = Transform.flip(flipX: true, child: c);
    if (fx.quarterTurns != 0) {
      c = RotatedBox(quarterTurns: fx.quarterTurns, child: c);
    }
    return c;
  }
}

/// Arka plan (görsel/video) + efekt, kartı kaplayacak biçimde (`cover`).
/// Stüdyo önizlemesi ve Reels oynatıcısı aynı widget'ı kullanır.
class FxBackground extends StatelessWidget {
  const FxBackground({
    super.key,
    required this.fx,
    required this.sourceSize,
    required this.child,
  });

  final LayerFx fx;

  /// Kaynağın piksel ölçüsü (en/boy oranı için).
  final Size sourceSize;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = sourceSize.isEmpty ? const Size(9, 16) : sourceSize;
    final cut = Size(
      s.width * (1 - fx.cropL - fx.cropR),
      s.height * (1 - fx.cropT - fx.cropB),
    );
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: FxView(
        fx: fx,
        size: fx.quarterTurns.isOdd ? cut.flipped : cut,
        child: child,
      ),
    );
  }
}

/// Tek katmanın içeriği (konum/dönüş olmadan).
class LayerContent extends StatelessWidget {
  const LayerContent({
    super.key,
    required this.layer,
    this.designSize = const Size(360, 640),
    this.t = 0,
    this.muted = false,
  });

  final StudioLayer layer;
  final Size designSize;
  final bool muted;

  /// Gönderi saati — video katmanı buna eşlenir.
  final double t;

  @override
  Widget build(BuildContext context) {
    final w = designSize.width, h = designSize.height;
    return switch (layer) {
      TextLayer l => SizedBox(
        width: l.width * w,
        child: Text(
          l.text,
          textAlign: TextAlign.center,
          style: studioFont(
            l.font,
            TextStyle(
              fontSize: l.size,
              color: Color(l.color),
              height: 1.3,
              fontWeight: FontWeight.w600,
              shadows: _shadow,
            ),
          ),
        ),
      ),
      AyahLayer l => SizedBox(
        width: l.width * w,
        child: _AyahCard(layer: l),
      ),
      AudioLayer _ => const SizedBox.shrink(),
      ImageLayer l => FxView(
        fx: l.fx,
        size: Size(w * 0.5, w * 0.5 / l.fx.aspectAfter(l.aspect)),
        child: l.isLocal
            ? Image.file(File(l.url), fit: BoxFit.cover, errorBuilder: _broken)
            : Image.network(l.url, fit: BoxFit.cover, errorBuilder: _broken),
      ),
      VideoLayer l => FxView(
        fx: l.fx,
        size: Size(w * 0.5, w * 0.5 / l.fx.aspectAfter(l.aspect)),
        child: LayerVideo(layer: l, t: t, muted: muted),
      ),
      StickerLayer l => SizedBox.square(
        dimension: w * 0.28,
        child: FittedBox(
          child: Icon(
            kStickers[l.key] ?? kStickers.values.first,
            color: const Color(0xFFE8C66A),
            shadows: _shadow,
          ),
        ),
      ),
      BoxLayer l => _box(l, w, h),
    };
  }

  static Widget _box(BoxLayer l, double w, double h) {
    final radius = BorderRadius.circular(l.radius);
    final box = Container(
      width: l.width * w,
      height: l.height * h,
      decoration: BoxDecoration(color: Color(l.color), borderRadius: radius),
    );
    if (l.blur <= 0) return box;
    // Buzlu cam: kutunun ARKASINDAKİ her şey bulanıklaşır.
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: l.blur, sigmaY: l.blur),
        child: box,
      ),
    );
  }

  /// Silinmiş/bozuk görsel: sessizce boş alan (akış düşmez).
  static Widget _broken(BuildContext _, Object _, StackTrace? _) =>
      const SizedBox.shrink();
}

/// Video katmanı — SESSİZ, döngüsüz; konumu gönderi saatine ([t]) eşlenir.
/// Saat ilerliyorsa oynar, durursa durur; 0,3 sn'den çok kayarsa sarar.
class LayerVideo extends StatelessWidget {
  const LayerVideo({
    super.key,
    required this.layer,
    required this.t,
    this.muted = false,
  });
  final VideoLayer layer;
  final double t;
  final bool muted;

  @override
  Widget build(BuildContext context) => SyncedMedia(
    url: layer.url,
    startSec: layer.frame.startSec,
    t: t,
    volume: layer.sound && !muted ? 1 : 0,
  );
}

/// Videodan ayrılan ses: görüntüsüz, [AudioLayer.frame.startSec]'ten çalar.
/// Ses izli mp4'ü `video_player` çalar (just_audio tek oynatıcıya bağlı).
class LayerAudio extends StatelessWidget {
  const LayerAudio({
    super.key,
    required this.layer,
    required this.t,
    this.muted = false,
  });
  final AudioLayer layer;
  final double t;
  final bool muted;

  @override
  Widget build(BuildContext context) => SyncedMedia(
    url: layer.url,
    startSec: layer.frame.startSec,
    endSec: layer.frame.endSec,
    t: t,
    volume: muted ? 0 : 1,
    visible: false,
  );
}

/// Gönderi saatine ([t]) eşli medya: [startSec]'te başlar, [endSec]'te ya da
/// kaynak bitince durur. Küçük ileri adım = oynatma, sıçrama = kaydırma.
class SyncedMedia extends StatefulWidget {
  const SyncedMedia({
    super.key,
    required this.url,
    required this.startSec,
    required this.t,
    this.endSec = double.infinity,
    this.volume = 0,
    this.visible = true,
  });
  final String url;
  final double startSec;
  final double endSec;
  final double t;
  final double volume;
  final bool visible;

  @override
  State<SyncedMedia> createState() => _SyncedMediaState();
}

class _SyncedMediaState extends State<SyncedMedia> {
  VideoPlayerController? _c;

  @override
  void initState() {
    super.initState();
    _open();
  }

  void _open() {
    final u = widget.url;
    // Karışım: her oynatıcı ses odağı isterse Android yeni başlayanı
    // bırakıp öncekini DURAKLATIR — sesler birlikte çalamazdı.
    final opts = VideoPlayerOptions(mixWithOthers: true);
    final c = u.startsWith('http')
        ? VideoPlayerController.networkUrl(
            Uri.parse(u),
            videoPlayerOptions: opts,
          )
        : VideoPlayerController.file(File(u), videoPlayerOptions: opts);
    _c = c;
    c.setVolume(widget.volume);
    c.initialize().then((_) {
      if (!mounted || _c != c) return;
      setState(() {});
      _sync(null);
    }, onError: (_) {});
  }

  @override
  void didUpdateWidget(SyncedMedia old) {
    super.didUpdateWidget(old);
    // Kaynak değişti (yayında yerel → post-media adresi): yeniden aç.
    if (old.url != widget.url) {
      _c?.dispose();
      _open();
      return;
    }
    if (old.volume != widget.volume) _c?.setVolume(widget.volume);
    _sync(old.t);
  }

  void _sync(double? oldT) {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    final local = widget.t - widget.startSec;
    final dur = c.value.duration.inMilliseconds / 1000;
    if (local < 0 || local >= dur || widget.t >= widget.endSec) {
      if (c.value.isPlaying) c.pause();
      return;
    }
    final pos = c.value.position.inMilliseconds / 1000;
    if ((pos - local).abs() > 0.3) {
      c.seekTo(Duration(milliseconds: (local * 1000).round()));
    }
    // Yalnız küçük ve ileri adım = oynatma; büyük sıçrama = kaydırma (oynatma).
    final step = oldT == null ? 0.0 : widget.t - oldT;
    final running = step > 0 && step < 0.5;
    if (running && !c.value.isPlaying) c.play();
    if (!running && c.value.isPlaying) c.pause();
  }

  @override
  void dispose() {
    _c?.dispose();
    _c = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) return const SizedBox.shrink();
    final c = _c;
    if (c == null || !c.value.isInitialized) {
      return const ColoredBox(color: Color(0x33000000));
    }
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox.fromSize(size: c.value.size, child: VideoPlayer(c)),
    );
  }
}

/// Ayet kartı: metin yerel otoriter veriden (`surahAyahsProvider`); Arapça
/// her zaman Amiri Quran + RTL. Ayet bulunamazsa hiçbir şey çizilmez.
class _AyahCard extends ConsumerWidget {
  const _AyahCard({required this.layer});
  final AyahLayer layer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ayahs = ref.watch(surahAyahsProvider(layer.surah)).value;
    final list = [
      for (final x in ayahs ?? const [])
        if (x.numberInSurah >= layer.ayah && x.numberInSurah <= layer.ayahTo) x,
    ];
    if (list.isEmpty) return const SizedBox.shrink();
    // "Hepsi birlikte": ayetler tek kutuda; her birinin sonunda numarası.
    final single = list.length == 1;
    final arabic = single
        ? list.first.arabic
        : [for (final x in list) '${x.arabic} ﴿${x.numberInSurah}﴾'].join(' ');
    final meal = single
        ? list.first.meal
        : [for (final x in list) '(${x.numberInSurah}) ${x.meal}'].join(' ');
    final color = Color(layer.color);
    final showAr = layer.mode != AyahLayerMode.meal;
    final showMeal = layer.mode != AyahLayerMode.arabic;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showAr)
          Directionality(
            textDirection: TextDirection.rtl,
            child: Text(
              arabic,
              textAlign: TextAlign.center,
              style: arabicStyle(
                size: layer.size * 1.3,
                color: color,
              ).copyWith(shadows: _shadow),
            ),
          ),
        if (showAr && showMeal) const SizedBox(height: 10),
        if (showMeal)
          Text(
            meal,
            textAlign: TextAlign.center,
            style: studioFont(
              layer.font,
              TextStyle(
                fontSize: layer.size,
                color: color,
                height: 1.4,
                shadows: _shadow,
              ),
            ),
          ),
      ],
    );
  }
}
