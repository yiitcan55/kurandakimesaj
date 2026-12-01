import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'dart:async';

import 'package:file_picker/file_picker.dart';

import '../../data/ayah_audio.dart';
import '../../data/local/app_database.dart' show Ayah;
import '../../data/repositories.dart';
import '../../domain/meal_cues.dart';
import '../../domain/studio_card.dart';
import '../../domain/studio_layers.dart';
import '../meal_edit/ayah_range_sheet.dart';
import 'layer_stack.dart';
import 'find_ayahs_sheet.dart';
import 'reel_export.dart';
import 'layers_panel.dart';
import 'studio_layers_controller.dart';
import 'video_trim_sheet.dart';
import '../../data/meal_video_store.dart';
import '../../data/video_trim.dart';
import '../quran/quran_screens.dart' show surahsProvider, surahAyahsProvider;
import 'color_palette.dart';
import 'studio_fonts.dart';
import '../meal_edit/meal_subtitle_overlay.dart' show MealSubtitleBox;
import '../../ui/core/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:path_provider/path_provider.dart';
// Paketin kendi `TextLayer` modeli bizimkiyle aynı adı taşıyor.
import 'package:video_player/video_player.dart';

import '../../data/backend_repositories.dart';
import '../../data/explore.dart' show kMinReelTags;
import '../community/reel_tags.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../../ui/core/widgets.dart';
import '../community/reel_upload_queue.dart';

/// Ayet kartı şablonu — arka plan teması. Gerçek video render'ı kapsam dışı;
/// şablon hem stüdyo önizlemesinde hem de Reels'teki 'still' kartta kullanılır.
class VideoTemplate {
  const VideoTemplate(this.id, this.name, this.colors, this.vibe);
  final String id;
  final String name;
  final List<Color> colors;
  final String vibe;

  LinearGradient get gradient => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: colors,
  );
}

const List<VideoTemplate> kTemplates = [
  VideoTemplate('emerald', 'Zümrüt Huzur', [
    Color(0xFF0D2A20),
    Color(0xFF08201A),
  ], 'Sakin'),
  VideoTemplate('gold', 'Altın Şafak', [
    Color(0xFF3A2E12),
    Color(0xFF1A1407),
  ], 'Zarif'),
  VideoTemplate('night', 'Gece Mavisi', [
    Color(0xFF101A3A),
    Color(0xFF070B1A),
  ], 'Huşû'),
  VideoTemplate('rose', 'Gül Bahçesi', [
    Color(0xFF3A1320),
    Color(0xFF1A070D),
  ], 'Sıcak'),
  VideoTemplate('sand', 'Çöl Sükûneti', [
    Color(0xFF3A3012),
    Color(0xFF1A1607),
  ], 'Dingin'),
  VideoTemplate('teal', 'Okyanus', [
    Color(0xFF0A2E32),
    Color(0xFF05171A),
  ], 'Ferah'),
];

// ── Canva benzeri görsel editör ─────────────────────────────────────────────

/// Araç çubuğu sekmeleri. İlk beşi katman EKLER (dokununca katman eklenir ve
/// Katmanlar paneli açılır); diğerleri panel açar.
enum _StudioTool {
  text('Yazı', PhosphorIconsRegular.textT, NewLayerKind.text),
  ayah('Ayet', PhosphorIconsRegular.bookOpen, NewLayerKind.ayah),
  image('Görsel', PhosphorIconsRegular.image, NewLayerKind.image),
  video('Video', PhosphorIconsRegular.videoCamera, NewLayerKind.video),
  sticker('Çıkartma', PhosphorIconsRegular.sparkle, NewLayerKind.sticker),
  box('Kutu', PhosphorIconsRegular.square, NewLayerKind.box),
  layers('Katmanlar', PhosphorIconsRegular.stack),
  background('Arka Plan', PhosphorIconsRegular.filmStrip),
  audio('Ses', PhosphorIconsRegular.musicNotes);

  const _StudioTool(this.label, this.icon, [this.adds]);
  final String label;
  final IconData icon;

  /// Doluysa sekme panel açmaz, bu türde katman ekler.
  final NewLayerKind? adds;
}

/// Ana ses: yok / küratörlü müzik / ayet tilaveti. Videonun kendi sesi,
/// sesli video katmanları ve ayrılan ses katmanları bunun ÜSTÜNE karışır.
enum _AudioMode { none, music, ayah }

/// StudioScreen — Canva benzeri gerçek editör.
/// Arka plan seç (şablon / görsel / video) → Ayet/Metin yaz → Özelleştir →
/// Önizle → PNG paylaş veya Reels'e yayınla.
class StudioScreen extends ConsumerStatefulWidget {
  const StudioScreen({super.key, this.template});
  final VideoTemplate? template;

  @override
  ConsumerState<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends ConsumerState<StudioScreen> {
  _StudioTool _tool = _StudioTool.layers;
  bool _panelOpen = true;

  // Ses: yok / küratörlü müzik / ayet tilaveti.
  _AudioMode _audioMode = _AudioMode.none;
  String? _musicUrl;
  double _musicSec = 0;

  /// Müziğin başlangıç noktası (sn) — "ses kesme"; parça buradan çalar.
  double _musicStart = 0;
  List<MealCue> _cues = const [];
  Map<int, Ayah> _rangeAyahs = const {};
  String _rangeRef = '';
  String _rangeLabel = '';
  bool _loadingAyahs = false;

  /// Eski kart altyazısı (`card_style`) — yeni gönderide metni tilavet ayet
  /// katmanları taşır; kart çizilmez.
  final bool _mealOverlay = false;

  /// Tilavetle eklenen ayet katmanları (tilavet değişince/kalkınca silinir).
  final List<String> _recitationLayerIds = [];

  /// Tilavet metninin görünümü; null → yalnız ses.
  AyahLayerMode? _recitationMode = AyahLayerMode.both;

  // Zaman çubuğu.
  double _userSec = 0;
  double _posSec = 0;
  bool _playing = false;
  Timer? _clock;

  /// PNG yalnız arka planla çekilsin (metni Reels oynatıcısı çizecek).
  bool _captureNoText = false;

  /// PNG katmansız çekilsin: katmanları Reels oynatıcısı zamanıyla çizer
  /// (yakılsaydı her an görünür ve iki kez çizilirdi).
  bool _captureNoLayers = false;
  // Preview alanı
  final GlobalKey _previewKey = GlobalKey();

  // Arka plan: şablon gradyanı (varsayılan) VEYA galeriden seçilen tek bir
  // dosya. Dosya görsel de video da olabilir; hangisi olduğunu [_bgIsVideo]
  // söyler (iki ayrı alan tutmak "ikisi de dolu" gibi imkânsız bir durumu
  // temsil edilebilir kılardı).
  late Color _bgColor;
  File? _bgFile;
  bool _bgIsVideo = false;

  /// Video arka planın önizleme oynatıcısı — yalnız [_bgIsVideo] iken canlı.
  /// Yeni seçimde ve `dispose`ta MUTLAKA bırakılır (decoder sızıntısı).
  VideoPlayerController? _bgVideo;

  /// "Kırp" / "sesi sil" çıktısı (uygulama önbelleğinde); yenisi gelince ve
  /// çıkışta silinir.
  String? _trimmedPath;
  MealVideoStore? _videoStore;

  /// Arka plan videosunun ses izi var mı (sesi silinince false).
  bool _videoHasAudio = false;

  /// Arka plan videosunun sesi karışımda çalsın mı (`video_audio`).
  bool _bgAudioOn = true;

  /// Müzik parçasının adı (Katmanlar satırı için).
  String? _musicTitle;

  /// Ses/görüntü ayırma sürüyor (medya sil düğmeleri kilitli).
  bool _splitting = false;

  // Meal altyazısı biçimi (tilavet açıkken; `card_style` olarak yayınlanır).
  final double _fontSize = 22.0;
  final Color _textColor = Colors.white;
  final String _fontFamily = 'DM Sans';
  final CardTextPos _textPosition = CardTextPos.center;

  // Boyut modu: true = Story (9:16), false = Kare (1:1)
  bool _storyMode = true;

  /// Seçili küratörlü müzik parçası (`feed_audio_tracks.id`). Kullanıcı keyfi
  /// bir ses URL'i veremez — yalnız kütüphaneden seçebilir; telif güvencesi
  /// yabancı anahtarda durur.
  String? _audioTrackId;

  /// Arka plan (görsel/video) efektleri. Görselde PNG'ye girer; videoda
  /// `bg_fx` olarak yayınlanır ve Reels oynatıcısı aynı çiziciyle uygular.
  LayerFx _bgFx = LayerFx.none;

  /// Arka plan görselinin/videosunun en/boy oranı (efekt kutusu için).
  double _bgAspect = 9 / 16;
  bool _bgFxOpen = false;

  /// "Ayet ve meal bul" sonucu — GÖNDERİ saatine göre cue'lar. Tilavetle
  /// aynı anda olmaz (tek `meal_cues` kolonu).
  FoundAyahs? _found;

  /// Video katmanı için kırpılan geçici dosyalar (çıkışta silinir).
  final List<String> _layerVideoTemps = [];

  // Dışa aktarım / yayınlama
  bool _exporting = false;

  /// MP4 dışa aktarma sırasında önizlemenin çizdiği tek parça (null = normal).
  ({List<StudioLayer> layers, bool subtitle, bool bgOnly})? _capture;
  bool _publishing = false;

  /// Telif/hak sahipliği beyanı (Guideline 5.2.3 + 1.2). Stüdyo arka planı
  /// kullanıcının galerisinden gelebildiği için bu ekran da CreatePostSheet
  /// ile AYNI kapıya tabi: iki yayın yolundan biri onaysız kalırsa kural
  /// fiilen uygulanmıyor demektir.
  bool _rightsAccepted = false;

  /// Kullanıcının açıklaması (videodaki metinlerden bağımsız) → `caption`.
  final _description = TextEditingController();

  /// Keşfet etiketleri (1–3, zorunlu).
  List<String> _tags = const [];

  @override
  void initState() {
    super.initState();
    final tpl = widget.template;
    _bgColor = tpl?.colors.first ?? kPopularBackgroundColors[2];
  }

  @override
  void dispose() {
    _description.dispose();
    _clock?.cancel();
    _bgVideo?.dispose();
    final trimmed = _trimmedPath;
    if (trimmed != null) _videoStore?.discard(trimmed);
    for (final p in _layerVideoTemps) {
      _videoStore?.discard(p);
    }
    super.dispose();
  }

  // ── Galeri'den arka plan seç ──────────────────────────────────────────────

  /// Video önizleyiciyi bırak — yeni arka plan seçilince ve şablona dönünce.
  void _releaseVideo() {
    _bgVideo?.dispose();
    _bgVideo = null;
    // Arka plan değişti: önceki kırpım artık kullanılmıyor.
    final trimmed = _trimmedPath;
    _trimmedPath = null;
    if (trimmed != null) unawaited(_videoStore?.discard(trimmed));
  }

  Future<void> _pickImage() async {
    if (_splitting) return; // ses ayırma sürerken arka plan değişmesin
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    var aspect = 9 / 16;
    try {
      final img = await decodeImageFromList(
        await File(file.path).readAsBytes(),
      );
      aspect = img.width / img.height;
      img.dispose();
    } catch (_) {
      // Ölçü okunamazsa dikey kabul edilir; görsel yine kaplar.
    }
    if (!mounted) return;
    setState(() {
      _releaseVideo();
      _bgFile = File(file.path);
      _bgIsVideo = false;
      _bgAspect = aspect;
      _bgFx = LayerFx.none;
    });
  }

  /// "Video" aracı: galeriden video → (20 MB üstüyse kırp) → ölçü + süre.
  /// Katman videosu SESSİZDİR; kırpılan dosya çıkışta silinir.
  Future<PickedLayerVideo?> _pickLayerVideo() async {
    final file = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (file == null || !mounted) return null;
    var path = file.path;
    if (File(path).lengthSync() > kAyahVideoMaxBytes) {
      _snack('Video 20 MB\'tan büyük. Kısa bir bölümünü kırp.');
      final r = await showVideoTrimSheet(context, path);
      if (r == null || !mounted) return null;
      if (File(r.path).lengthSync() > kAyahVideoMaxBytes) {
        _snack(
          'Kırpılan bölüm hâlâ 20 MB\'tan büyük. Daha kısa bir aralık seç.',
        );
        unawaited(_store.discard(r.path));
        return null;
      }
      path = r.path;
      _layerVideoTemps.add(path);
    }
    final c = VideoPlayerController.file(File(path));
    try {
      await c.initialize();
      final size = c.value.size;
      final sec = c.value.duration.inMilliseconds / 1000;
      if (size.isEmpty || sec <= 0) throw StateError('boş video');
      return (path: path, aspect: size.width / size.height, sec: sec);
    } catch (_) {
      if (mounted) _snack('Video açılamadı. Başka bir video dene.');
      return null;
    } finally {
      await c.dispose();
    }
  }

  /// Galeriden video arka planı seç. Boyut kapısı `CreatePostSheet._pickVideo`
  /// ile AYNI: `_publish` videoyu `readAsBytes()` ile tamamen belleğe alır,
  /// sınırsız bırakılırsa büyük bir galeri videosu düşük RAM'li cihazda OOM
  /// yapar. İki yayın yolu farklı sınır uygularsa biri anlamsızlaşır.
  Future<void> _pickVideo() async {
    if (_splitting) return; // ses ayırma sürerken arka plan değişmesin
    final picker = ImagePicker();
    final file = await picker.pickVideo(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    final picked = File(file.path);
    if (picked.lengthSync() > kAyahVideoMaxBytes) {
      // Büyük video reddedilmez: kırpılarak sığdırılabilir (kesme cihazda,
      // akışla — belleğe alınmaz).
      _snack('Video 20 MB\'tan büyük. Yayın için kısa bir bölümünü kırp.');
      await _trimVideo(picked);
      return;
    }
    await _setVideo(picked);
  }

  /// Arka plan videosunu kırp → yeni dosya arka plan olur, eskisi (önceki
  /// kırpım) silinir. Katman zamanları yeni süreye çekilir. [keepFx]: aynı
  /// videonun yeniden kırpımı — efektler korunur.
  Future<void> _trimVideo(File source, {bool keepFx = false}) async {
    _stopPlayback();
    _bgVideo?.pause();
    final r = await showVideoTrimSheet(context, source.path);
    if (r == null || !mounted) return;
    final MealVideoStore store =
        _videoStore ?? ref.read(mealVideoStoreProvider);
    _videoStore = store;
    final out = File(r.path);
    if (out.lengthSync() > kAyahVideoMaxBytes) {
      _snack('Kırpılan bölüm hâlâ 20 MB\'tan büyük. Daha kısa bir aralık seç.');
      await store.discard(r.path);
      return;
    }
    // Kaynak artık gereksiz (önceki kırpım ya da seçicinin önbellek kopyası);
    // discard yalnız uygulamanın önbelleğindekini siler, kullanıcının
    // galerideki asıl dosyasına dokunmaz.
    // önceki kırpımı bırakır (_releaseVideo)
    final setting = _setVideo(out, keepFx: keepFx);
    _trimmedPath = r.path;
    await setting;
    unawaited(store.discard(source.path));
    if (!mounted) return;
    ref.read(studioLayersProvider.notifier).clampAll(_durationSec);
    _snack(
      'Video kırpıldı: ${r.durationSec.toStringAsFixed(1)} sn'
      '${r.startSec > 0 ? ' (başlangıç ${_fmt(r.startSec)})' : ''}.',
    );
  }

  /// [keepFx]: aynı videonun yeni hâli (kırpım / sesi silinmiş) — efektler
  /// korunur; yeni video seçiminde sıfırlanır.
  Future<void> _setVideo(File picked, {bool keepFx = false}) async {
    // Seçim ÖNCE kesinleşir. Yayınlanan şey dosyanın kendisidir, önizleme
    // değil — oynatıcı kurulamazsa (codec/platform) kullanıcının seçimini
    // sessizce çöpe atmak yanlış olurdu; sabit bir yer tutucu gösteririz.
    setState(() {
      _releaseVideo();
      if (!keepFx) {
        _bgFx = LayerFx.none;
        _bgFxOpen = false;
      }
      _bgFile = picked;
      _bgIsVideo = true;
      _videoHasAudio = true; // varsayım; "sesi sil" / no_track ile düşer
      if (!keepFx) _bgAudioOn = true;
      _posSec = 0;
      _userSec = 0;
    });
    // Ses katmanlarıyla birlikte çalsın (ses odağını tek başına almasın).
    final controller = VideoPlayerController.file(
      picked,
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    try {
      await controller.initialize();
      await controller.setLooping(true);
      await controller.setVolume(0); // önizleme sessiz başlar
      // Bu arada başka bir arka plan seçilmiş olabilir → kendi kaynağımızı
      // bırak (aksi hâlde controller sahipsiz kalır, decoder sızar).
      if (!mounted || _bgFile != picked) return await controller.dispose();
      await controller.play();
      final s = controller.value.size;
      setState(() {
        _bgVideo = controller;
        if (!s.isEmpty) _bgAspect = s.width / s.height;
      });
    } catch (_) {
      await controller.dispose();
    }
  }

  // ── Süre, oynatma, ses ────────────────────────────────────────────────────

  bool get _ayahMode => _audioMode == _AudioMode.ayah && _cues.isNotEmpty;

  /// Meal, okunan ayetle değişerek kartın üstünde.
  bool get _overlayOn => _ayahMode && _mealOverlay;

  /// Video / tilavet / müzik süresi (sn); yoksa 0.
  /// Reels süresi = en uzun öğe: arka plan videosu, tilavet, müzik, bulunan
  /// altyazı, video katmanları ve ayrılan sesler (kaynak süreleriyle).
  double get _autoSec {
    final v = _bgVideo;
    final found = _found;
    return longestItemSec([
      if (_ayahMode) _cues.last.endSec,
      if (_audioMode == _AudioMode.music && _musicSec > 0)
        _musicSec - _musicStart,
      if (_bgIsVideo && v != null && v.value.isInitialized)
        v.value.duration.inMilliseconds / 1000,
      if (found != null && found.cues.isNotEmpty) found.cues.last.endSec,
    ], ref.read(studioLayersProvider).layers);
  }

  double get _durationSec =>
      effectiveDurationSec(autoSec: _autoSec, userSec: _userSec);

  MealCue? get _currentCue =>
      _ayahMode ? (cueAt(_cues, _posSec) ?? _cues.last) : null;

  static String _fmt(double sec) {
    final s = sec.floor();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  void _stopPlayback() {
    _clock?.cancel();
    _clock = null;
    ref.read(reelAudioServiceProvider).pause();
    _bgVideo?.pause();
    if (mounted) setState(() => _playing = false);
  }

  /// Ayet modunda konum oynatıcının gerçek konumundan gelir (ağdan geç
  /// başlayan tilavette meal ses ile aynı anda değişsin); liste bitince ya
  /// da sessiz/müzik modunda duvar saatiyle ilerler.
  Future<void> _togglePlay() async {
    if (_playing) return _stopPlayback();
    if (_posSec >= _durationSec - 0.05) _posSec = 0;
    final from = _posSec;
    setState(() => _playing = true);
    final audio = ref.read(reelAudioServiceProvider);
    if (_ayahMode) {
      final cue = _currentCue!;
      final i = _cues.indexOf(cue);
      unawaited(
        audio.playPlaylist(
          [for (final c in _cues) ayahAudioUrl(c.surah, c.ayah)],
          title: _rangeLabel,
          initialIndex: i,
          initialPosition: Duration(
            milliseconds: ((from - cue.startSec) * 1000).round(),
          ),
        ),
      );
    } else if (_audioMode == _AudioMode.music && _musicUrl != null) {
      unawaited(
        audio
            .playUrl(
              _musicUrl!,
              title: 'Video Edit',
              start: _musicStart > 0
                  ? Duration(milliseconds: (_musicStart * 1000).round())
                  : null,
            )
            .then(
              (_) => audio.player.seek(
                Duration(milliseconds: (from * 1000).round()),
              ),
            ),
      );
    }
    final v = _bgVideo;
    if (v != null && v.value.isInitialized) {
      final len = v.value.duration.inMilliseconds;
      if (len > 0) {
        await v.seekTo(Duration(milliseconds: (from * 1000).round() % len));
      }
      // Videonun sesi açıksa müzik/tilavetle birlikte karışır.
      await v.setVolume(_videoHasAudio && _bgAudioOn ? 1 : 0);
      await v.play();
    }
    var started = DateTime.now();
    var base = from;
    var followAudio = _ayahMode;
    _clock = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted) return;
      final pl = audio.player;
      double p;
      if (followAudio && pl.processingState != ProcessingState.completed) {
        p = pl.playing || pl.position > Duration.zero
            ? recitationSec(_cues, pl.currentIndex, pl.position)
            : base;
      } else {
        if (followAudio) {
          // Tilavet bitti: kalan (uzatılmış) süre saatle ilerler.
          followAudio = false;
          base = _cues.last.endSec;
          started = DateTime.now();
        }
        p = base + DateTime.now().difference(started).inMilliseconds / 1000;
      }
      if (p >= _durationSec) {
        setState(() => _posSec = _durationSec);
        _stopPlayback();
      } else {
        setState(() => _posSec = p);
      }
    });
  }

  void _seek(double sec) {
    if (_playing) _stopPlayback();
    setState(() => _posSec = sec.clamp(0, _durationSec));
    final v = _bgVideo;
    if (v != null && v.value.isInitialized) {
      final len = v.value.duration.inMilliseconds;
      if (len > 0) v.seekTo(Duration(milliseconds: (sec * 1000).round() % len));
    }
  }

  /// Süre yalnız uzatılabilir: otomatik süreden (ve 5 sn'den) kısa olamaz.
  void _changeDuration(double delta) {
    setState(() {
      _userSec = effectiveDurationSec(
        autoSec: _autoSec,
        userSec: _durationSec + delta,
      );
      if (delta < 0) {
        final floor = effectiveDurationSec(autoSec: _autoSec);
        if (_userSec < floor) _userSec = floor;
      }
      if (_posSec > _durationSec) _posSec = _durationSec;
    });
    // Süre kısaldıysa taşan katmanlar içeri çekilir.
    if (delta < 0) {
      ref.read(studioLayersProvider.notifier).clampAll(_durationSec);
    }
  }

  /// Tilavet metnini ayet katmanlarına çevirir (cue başına bir katman,
  /// okunduğu anda görünür). [mode] null → yalnız ses (katman yok). Önceki
  /// tilavet katmanının görünümü ve konumu yenilerine taşınır.
  void _setRecitationLayers(AyahLayerMode? mode) {
    final ctrl = ref.read(studioLayersProvider.notifier);
    final existing = ref
        .read(studioLayersProvider)
        .layers
        .whereType<AyahLayer>()
        .where((l) => _recitationLayerIds.contains(l.id))
        .firstOrNull;
    for (final id in _recitationLayerIds) {
      ctrl.remove(id);
    }
    _recitationLayerIds.clear();
    setState(() => _recitationMode = mode);
    if (mode == null || !_ayahMode) return;
    for (final layer in recitationAyahLayers(
      [
        for (final c in _cues)
          (start: c.startSec, end: c.endSec, surah: c.surah, ayah: c.ayah),
      ],
      mode,
      template: existing,
      newId: newLayerId,
    )) {
      if (ctrl.add(layer)) _recitationLayerIds.add(layer.id);
    }
    ctrl.select(null);
  }

  void _clearRecitationLayers() {
    final ctrl = ref.read(studioLayersProvider.notifier);
    for (final id in _recitationLayerIds) {
      ctrl.remove(id);
    }
    _recitationLayerIds.clear();
  }

  /// Tilavet metni nasıl görünsün? (Sayfa kapatılırsa önceki seçim kalır.)
  Future<AyahLayerMode?> _askRecitationMode() async {
    const none = 'none';
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Ayetler nasıl görünsün?',
              style: AppTypography.display(size: 20),
            ),
            const SizedBox(height: 8),
            for (final (key, label) in [
              (AyahLayerMode.both.db, 'Arapça + Meal'),
              (AyahLayerMode.meal.db, 'Yalnız Meal'),
              (AyahLayerMode.arabic.db, 'Yalnız Arapça'),
              (none, 'Yalnız ses (yazı yok)'),
            ])
              ListTile(
                key: Key('recite_mode_$key'),
                title: Text(label),
                onTap: () => Navigator.of(ctx).pop(key),
              ),
          ],
        ),
      ),
    );
    if (v == null) return _recitationMode;
    return v == none ? null : AyahLayerMode.fromDb(v);
  }

  void _setNoAudio() {
    _stopPlayback();
    _clearRecitationLayers();
    setState(() {
      _audioMode = _AudioMode.none;
      _audioTrackId = null;
      _musicTitle = null;
      _musicUrl = null;
      _musicSec = 0;
      _musicStart = 0;
    });
  }

  MealVideoStore get _store {
    final MealVideoStore s = _videoStore ?? ref.read(mealVideoStoreProvider);
    return _videoStore = s;
  }

  /// Ses ayırma hatası → kullanıcı mesajı (null: iz yok).
  String _splitError(Object e) => switch (e) {
    MissingPluginException() => 'Bu cihazda ses ayırma desteklenmiyor.',
    PlatformException(code: 'no_track') => 'Bu videoda ses yok.',
    _ => 'Ses ayrılamadı. Tekrar dene.',
  };

  /// "Video sesi"ni sil: videonun yalnız görüntü izi yeni bir mp4'e çıkarılır
  /// ve arka plan olur (yayında sessiz video gider).
  Future<void> _removeVideoAudio() async {
    final src = _bgFile;
    if (src == null || !_bgIsVideo) return;
    _stopPlayback();
    setState(() => _splitting = true);
    try {
      final r = await ref
          .read(videoTrimServiceProvider)
          .extract(src.path, keepAudio: false);
      if (!mounted || _bgFile != src) {
        unawaited(_store.discard(r.path));
        return;
      }
      // eski geçici dosyayı bırakır; aynı video → efektler kalır
      final setting = _setVideo(File(r.path), keepFx: true);
      _trimmedPath = r.path;
      // Oynatıcı hazırlığını beklemeden: kurulamasa da seçim geçerli.
      setState(() => _videoHasAudio = false);
      _snack('Videonun sesi kaldırıldı.');
      await setting;
      unawaited(_store.discard(src.path));
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (e.code == 'no_track') setState(() => _videoHasAudio = false);
      _snack(_splitError(e));
    } on MissingPluginException catch (e) {
      if (mounted) _snack(_splitError(e));
    } finally {
      if (mounted) setState(() => _splitting = false);
    }
  }

  /// "Video"yu sil: sesi varsa önce ayrılıp arka plan sesi yapılır, sonra
  /// arka plan renge döner.
  Future<void> _removeVideo() async {
    final src = _bgFile;
    if (src == null || !_bgIsVideo) return;
    _stopPlayback();
    File? audio;
    var audioSec = 0.0;
    setState(() => _splitting = true);
    try {
      if (_videoHasAudio && _audioLayersFull()) return; // ses kaybolmasın
      if (_videoHasAudio) {
        try {
          final r = await ref
              .read(videoTrimServiceProvider)
              .extract(src.path, keepAudio: true);
          audio = File(r.path);
          audioSec = r.durationSec;
        } on PlatformException catch (e) {
          if (e.code != 'no_track') {
            if (mounted) _snack(_splitError(e));
            return; // ses kaybolmasın: video yerinde kalır
          }
        } on MissingPluginException catch (e) {
          if (mounted) _snack(_splitError(e));
          return;
        }
      }
      if (!mounted || _bgFile != src) {
        if (audio != null) unawaited(_store.discard(audio.path));
        return;
      }
      // Ayrılan ses, görüntüsü olmayan bir ses katmanı olur (karışımda çalar).
      if (audio != null && !_addAudioLayer(audio.path, audioSec, startSec: 0)) {
        return; // ses eklenemedi: video yerinde kalır
      }
      setState(() {
        _releaseVideo();
        _bgFile = null;
        _bgIsVideo = false;
        _bgFx = LayerFx.none;
        _bgFxOpen = false;
        _videoHasAudio = false;
        _posSec = 0;
      });
    } finally {
      if (mounted) setState(() => _splitting = false);
    }
    unawaited(_store.discard(src.path));
    ref.read(studioLayersProvider.notifier).clampAll(_durationSec);
    _snack(
      audio != null ? 'Video kaldırıldı, sesi duruyor.' : 'Video kaldırıldı.',
    );
  }

  /// Ayrılan sesi ses katmanı olarak ekler ([startSec]'ten çalar).
  /// Eklenemezse (sınır) dosya bırakılır ve false döner.
  bool _addAudioLayer(String path, double sec, {required double startSec}) {
    final ok = ref
        .read(studioLayersProvider.notifier)
        .add(
          AudioLayer(
            LayerFrame(
              id: newLayerId(),
              startSec: startSec,
              endSec: startSec + sec.clamp(kMinLayerSpan, 600.0),
            ),
            url: path,
            durationSec: sec.clamp(0.1, 600.0),
          ),
        );
    if (!ok) {
      unawaited(_store.discard(path));
      _snack('En fazla $kMaxAudioLayers ses katmanı eklenebilir.');
      return false;
    }
    _layerVideoTemps.add(path);
    // Görüntüsüz katman seçili açılmaz (önizlemede tutamacı yok).
    ref.read(studioLayersProvider.notifier).select(null);
    return true;
  }

  /// Videonun sesini AYIR: ses ayrı bir katman olur.
  /// [videoPath]: arka plan videosu ya da video katmanı (yerel dosya).
  Future<bool> _splitAudio(String videoPath, {required double startSec}) async {
    // Sınır doluysa ayırma hiç başlamaz: ses kaybolmasın.
    if (_audioLayersFull()) return false;
    _stopPlayback();
    setState(() => _splitting = true);
    try {
      final r = await ref
          .read(videoTrimServiceProvider)
          .extract(videoPath, keepAudio: true);
      if (!mounted) {
        unawaited(_store.discard(r.path));
        return false;
      }
      return _addAudioLayer(r.path, r.durationSec, startSec: startSec);
    } on PlatformException catch (e) {
      if (mounted) _snack(_splitError(e));
      return false;
    } on MissingPluginException catch (e) {
      if (mounted) _snack(_splitError(e));
      return false;
    } finally {
      if (mounted) setState(() => _splitting = false);
    }
  }

  bool _audioLayersFull() {
    final n = ref.read(studioLayersProvider).layers.whereType<AudioLayer>();
    if (n.length < kMaxAudioLayers) return false;
    _snack('En fazla $kMaxAudioLayers ses katmanı eklenebilir.');
    return true;
  }

  /// Arka plan videosunun sesini ayır: ses katmanı + video sessiz.
  Future<void> _splitBgAudio() async {
    final src = _bgFile;
    if (src == null || !_bgIsVideo) return;
    if (await _splitAudio(src.path, startSec: 0) && mounted) {
      setState(() => _bgAudioOn = false);
      _snack("Ses ayrıldı; Katmanlar'da ayrı bir ses olarak duruyor.");
    }
  }

  /// Video katmanının sesini ayır ([dropVideo]: görüntüyü de sil).
  Future<void> _splitLayerAudio(VideoLayer l, {bool dropVideo = false}) async {
    if (!l.isLocal) return;
    if (!await _splitAudio(l.url, startSec: l.frame.startSec) || !mounted) {
      return;
    }
    final ctrl = ref.read(studioLayersProvider.notifier);
    // Ayırma sürerken katman düzenlenmiş olabilir: güncel hâli kullanılır.
    final cur = ref
        .read(studioLayersProvider)
        .layers
        .whereType<VideoLayer>()
        .where((x) => x.id == l.id)
        .firstOrNull;
    if (cur == null) return;
    if (dropVideo) {
      ctrl.remove(l.id);
      _snack('Görüntü silindi, sesi duruyor.');
    } else {
      ctrl.replace(cur.withSound(false));
      _snack("Ses ayrıldı; Katmanlar'da ayrı bir ses olarak duruyor.");
    }
  }

  /// Müzik başlangıcını değiştir ("ses kesme"). Süre ona göre kısalır.
  void _setMusicStart(double sec) {
    if (_playing) _stopPlayback();
    setState(() {
      _musicStart = sec;
      _posSec = 0;
    });
  }

  /// Cihazdan ses dosyası (mp3 / m4a / aac) → ses katmanı (karışımda çalar,
  /// moderatör onay kartında dinler). Telif onayı yayında zaten şart.
  Future<void> _pickAudioFile() async {
    final f = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['mp3', 'm4a', 'aac'],
    );
    final path = f?.path;
    if (path == null || !mounted) return;
    if (userAudioExt(path) == null) {
      _snack('Yalnız MP3, M4A ya da AAC ses dosyası yüklenebilir.');
      return;
    }
    if (File(path).lengthSync() > kAyahVideoMaxBytes) {
      _snack("Ses dosyası 20 MB'tan büyük olamaz.");
      return;
    }
    final sec = (await ref.read(reelAudioServiceProvider).probeDurations([
      Uri.file(path).toString(),
    ])).first;
    if (!mounted) return;
    if (sec <= 0) {
      _snack('Ses dosyası okunamadı.');
      return;
    }
    if (_audioLayersFull()) return;
    if (_addAudioLayer(path, sec, startSec: 0)) {
      _snack("Ses eklendi; Katmanlar'da zamanını kaydırabilirsin.");
    }
  }

  Future<void> _pickMusic(ReelAudioTrack t) async {
    _stopPlayback();
    _clearRecitationLayers();
    setState(() {
      _audioMode = _AudioMode.music;
      _audioTrackId = t.id;
      _musicTitle = t.title;
      _musicUrl = t.url;
      _musicSec = 0;
      _musicStart = 0;
    });
    final d = await ref.read(reelAudioServiceProvider).probeDurations([t.url]);
    if (mounted && _audioTrackId == t.id) setState(() => _musicSec = d.first);
  }

  /// Kur'an'dan sure + ayet aralığı seç → tilavet süreleri okunur, ardışık
  /// cue'lar üretilir. Meal ve tefsir bu cue'lardan çözülür.
  Future<void> _pickAyahs() async {
    final pick = await showAyahRangeSheet(context, maxAyahs: kMealCueMax);
    if (pick == null || !mounted) return;
    _stopPlayback();
    setState(() => _loadingAyahs = true);
    try {
      final surahs = await ref.read(surahsProvider.future);
      final name = surahs.firstWhere((s) => s.number == pick.surah).nameTr;
      final all = await ref.read(surahAyahsProvider(pick.surah).future);
      final sel = [
        for (final a in all)
          if (a.numberInSurah >= pick.from && a.numberInSurah <= pick.to) a,
      ];
      final durations = await ref.read(reelAudioServiceProvider).probeDurations(
        [for (final a in sel) ayahAudioUrl(pick.surah, a.numberInSurah)],
      );
      if (!mounted) return;
      if (durations.every((d) => d == 0)) {
        _snack('Ayet sesleri yüklenemedi. İnternet bağlantını kontrol et.');
        return;
      }
      setState(() {
        // Tilavet ve videodan bulunan altyazı aynı cue kolonunu kullanır.
        if (_found != null) {
          _found = null;
          _snack('Videodan bulunan altyazı kaldırıldı; tilavet kullanılıyor.');
        }
        _audioMode = _AudioMode.ayah;
        _audioTrackId = null;
        _rangeAyahs = {for (final a in sel) a.numberInSurah: a};
        _cues = cuesFromDurations([
          for (final a in sel) (surah: pick.surah, ayah: a.numberInSurah),
        ], durations);
        _rangeRef = pick.from == pick.to
            ? '$name, ${pick.from}'
            : '$name, ${pick.from}-${pick.to}';
        _rangeLabel =
            '$name ${pick.from}'
            '${pick.to != pick.from ? '–${pick.to}' : ''} · ${sel.length} ayet';
        _posSec = 0;
        _userSec = 0;
      });
      final mode = await _askRecitationMode();
      if (mounted) _setRecitationLayers(mode);
    } catch (e) {
      if (mounted) _snack('Ayetler yüklenemedi: $e');
    } finally {
      if (mounted) setState(() => _loadingAyahs = false);
    }
  }

  // ── Zaman çubuğu + araç çubuğu + paneller ────────────────────────────────

  Widget _buildTimeline() {
    final total = _durationSec;
    final body = AppTypography.body(
      size: 12.5,
      color: AppColors.cream2,
    ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Row(
        children: [
          IconButton(
            key: const Key('studio_play'),
            tooltip: _playing ? 'Duraklat' : 'Oynat',
            onPressed: _loadingAyahs ? null : _togglePlay,
            icon: Icon(
              _playing ? PhosphorIconsFill.pause : PhosphorIconsFill.play,
              color: AppColors.cream,
            ),
          ),
          Text(_fmt(_posSec), style: body),
          Expanded(
            child: Slider(
              key: const Key('studio_timeline'),
              value: _posSec.clamp(0, total),
              max: total,
              activeColor: AppColors.gold,
              inactiveColor: AppColors.goldFaint,
              onChanged: _seek,
            ),
          ),
          Text(_fmt(total), key: const Key('studio_total'), style: body),
          IconButton(
            key: const Key('studio_shorter'),
            tooltip: 'Süreyi 5 sn kısalt',
            visualDensity: VisualDensity.compact,
            onPressed: total - 5 < effectiveDurationSec(autoSec: _autoSec)
                ? null
                : () => _changeDuration(-5),
            icon: const Icon(PhosphorIconsRegular.minus, size: 18),
          ),
          IconButton(
            key: const Key('studio_longer'),
            tooltip: 'Süreyi 5 sn uzat',
            visualDensity: VisualDensity.compact,
            onPressed: total + 5 > kMaxPostSec
                ? null
                : () => _changeDuration(5),
            icon: const Icon(PhosphorIconsRegular.plus, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: AppColors.emerald900,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line, width: 1.2),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final t in _StudioTool.values)
                    _ToolTab(
                      key: Key('studio_tool_${t.name}'),
                      icon: t.icon,
                      label: t.label,
                      selected: _panelOpen && _tool == t,
                      onTap: t.adds != null
                          ? () => _addLayer(t.adds!)
                          : () => setState(() {
                              _panelOpen = !(_panelOpen && _tool == t);
                              _tool = t;
                            }),
                    ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: _panelOpen ? 'Paneli kapat' : 'Paneli aç',
            onPressed: () => setState(() => _panelOpen = !_panelOpen),
            icon: Icon(
              _panelOpen
                  ? PhosphorIconsRegular.caretDown
                  : PhosphorIconsRegular.caretUp,
              color: AppColors.cream2,
            ),
          ),
        ],
      ),
    );
  }

  /// Araç çubuğundan katman ekle → Katmanlar paneli açılır, yeni katman seçili.
  Future<void> _addLayer(NewLayerKind kind) async {
    final added = await addStudioLayer(
      context,
      ref,
      kind,
      _durationSec,
      pickVideo: _pickLayerVideo,
    );
    if (added && mounted) {
      setState(() {
        _tool = _StudioTool.layers;
        _panelOpen = true;
      });
    }
  }

  /// "Ayet ve meal bul": videodaki tilaveti cihazda tanır; sonuç gönderi
  /// saatine ([offset] = video katmanının başlangıcı) kaydırılmış altyazı olur.
  Future<void> _findAyahs({
    required String path,
    required double sec,
    double offset = 0,
  }) async {
    _stopPlayback();
    final r = await showFindAyahsSheet(context, videoPath: path, videoSec: sec);
    if (r == null || !mounted) return;
    final shifted = [
      for (final c in r.cues)
        MealCue(
          startSec: c.startSec + offset,
          endSec: c.endSec + offset,
          surah: c.surah,
          ayah: c.ayah,
          approx: c.approx,
        ),
    ];
    if (_audioMode == _AudioMode.ayah) _clearRecitationLayers();
    setState(() {
      if (_audioMode == _AudioMode.ayah) {
        _audioMode = _AudioMode.none;
        _snack('Tilavet kapatıldı; videodan bulunan ayetler altyazı oldu.');
      }
      _found = (cues: shifted, style: r.style, reference: r.reference);
    });
  }

  /// Gönderi süresine sığan cue'lar (taşan kırpılır); hiç kalmazsa null.
  List<MealCue>? _foundCuesFor(double dur) {
    final f = _found;
    if (f == null) return null;
    final out = [
      for (final c in f.cues)
        if (c.startSec < dur - 0.1)
          MealCue(
            startSec: c.startSec,
            endSec: c.endSec > dur ? dur : c.endSec,
            surah: c.surah,
            ayah: c.ayah,
          ),
    ];
    return out.isEmpty ? null : out;
  }

  /// Paneli aç (Katmanlar satırındaki "Düzenle").
  void _openTool(_StudioTool tool) => setState(() {
    _tool = tool;
    _panelOpen = true;
  });

  /// Katmanlar panelinde katman OLMAYAN öğeler: arka plan, videonun sesi,
  /// müzik, tilavet, bulunan altyazı. Her biri düzenlenir ve silinir.
  List<Widget> _mediaRows() {
    final busy = _splitting || _publishing;
    final bgVideo = _bgIsVideo && _bgFile != null;
    return [
      if (_bgFile == null)
        StudioMediaRow(
          key: const Key('media_bg_color'),
          icon: PhosphorIconsRegular.palette,
          label: 'Arka plan · Renk',
          deleteTooltip: 'Varsayılan renge dön',
          onEdit: () => _openTool(_StudioTool.background),
          onDelete: busy
              ? null
              : () => setState(() => _bgColor = kPopularBackgroundColors.first),
        )
      else
        StudioMediaRow(
          key: const Key('media_video'),
          icon: bgVideo
              ? PhosphorIconsRegular.videoCamera
              : PhosphorIconsRegular.image,
          label: bgVideo ? 'Arka plan · Video' : 'Arka plan · Görsel',
          deleteTooltip: bgVideo
              ? 'Görüntüyü sil (sesi kalır)'
              : 'Görseli kaldır',
          onEdit: () => _openTool(_StudioTool.background),
          onDelete: busy
              ? null
              : bgVideo
              ? _removeVideo
              : () => setState(() {
                  _bgFile = null;
                  _bgFx = LayerFx.none;
                  _bgFxOpen = false;
                }),
          actions: [
            TextButton.icon(
              key: const Key('media_bg_fx'),
              onPressed: () {
                ref.read(studioLayersProvider.notifier).select(null);
                setState(() => _bgFxOpen = !_bgFxOpen);
              },
              icon: const Icon(Icons.auto_fix_high, size: 18),
              label: Text(_bgFxOpen ? 'Efektleri kapat' : 'Efektler'),
            ),
            if (bgVideo)
              TextButton.icon(
                key: const Key('media_find_ayahs'),
                onPressed: busy
                    ? null
                    : () => _findAyahs(
                        path: _bgFile!.path,
                        sec: _bgVideo?.value.isInitialized == true
                            ? _bgVideo!.value.duration.inMilliseconds / 1000
                            : _durationSec,
                      ),
                icon: const Icon(PhosphorIconsRegular.bookOpen, size: 18),
                label: const Text('Ayet ve meal bul'),
              ),
          ],
        ),
      if (_bgFile != null && _bgFxOpen)
        LayerFxEditor(
          key: const Key('bg_fx_editor'),
          fx: _bgFx,
          onChanged: (v) => setState(() => _bgFx = v),
        ),
      if (bgVideo && _videoHasAudio)
        StudioMediaRow(
          key: const Key('media_video_audio'),
          icon: _bgAudioOn
              ? PhosphorIconsRegular.speakerHigh
              : PhosphorIconsRegular.speakerSlash,
          label: _bgAudioOn
              ? 'Ses · Videonun sesi'
              : 'Ses · Videonun sesi (kapalı)',
          deleteTooltip: 'Videonun sesini sil',
          onDelete: busy ? null : _removeVideoAudio,
          actions: [
            TextButton.icon(
              key: const Key('media_video_audio_toggle'),
              onPressed: busy
                  ? null
                  : () => setState(() => _bgAudioOn = !_bgAudioOn),
              icon: Icon(
                _bgAudioOn
                    ? PhosphorIconsRegular.speakerSlash
                    : PhosphorIconsRegular.speakerHigh,
                size: 18,
              ),
              label: Text(_bgAudioOn ? 'Sustur' : 'Sesi aç'),
            ),
            TextButton.icon(
              key: const Key('media_video_audio_split'),
              onPressed: busy ? null : _splitBgAudio,
              icon: const Icon(PhosphorIconsRegular.scissors, size: 18),
              label: const Text('Sesi ayır'),
            ),
          ],
        ),
      if (_audioMode == _AudioMode.music && _audioTrackId != null)
        StudioMediaRow(
          key: const Key('media_music'),
          icon: PhosphorIconsRegular.musicNotes,
          label: 'Müzik · ${_musicTitle ?? 'Parça'}',
          deleteTooltip: 'Müziği kaldır',
          onEdit: () => _openTool(_StudioTool.audio),
          onDelete: busy ? null : _setNoAudio,
        ),
      if (_ayahMode)
        StudioMediaRow(
          key: const Key('media_recitation'),
          icon: PhosphorIconsRegular.bookOpen,
          label: 'Tilavet · $_rangeLabel',
          deleteTooltip: 'Tilaveti kaldır',
          onEdit: () => _openTool(_StudioTool.audio),
          onDelete: busy ? null : _setNoAudio,
        ),
      if (_found != null)
        StudioMediaRow(
          key: const Key('media_found_cues'),
          icon: PhosphorIconsRegular.subtitles,
          label: 'Altyazı · ${_found!.reference} (${_found!.style.label})',
          deleteTooltip: 'Altyazıyı kaldır',
          onDelete: busy ? null : () => setState(() => _found = null),
          actions: [
            for (final st in MealCueStyle.values)
              ChoiceChip(
                label: Text(st.label),
                selected: _found!.style == st,
                onSelected: (_) => setState(
                  () => _found = (
                    cues: _found!.cues,
                    style: st,
                    reference: _found!.reference,
                  ),
                ),
              ),
          ],
        ),
      if (_splitting)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 6),
          child: LinearProgressIndicator(),
        ),
    ];
  }

  Widget _panelTitle(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(t, style: AppTypography.display(size: 20)),
  );

  Widget _buildToolPanel() {
    switch (_tool) {
      // Ekleme sekmeleri panel açmaz (bkz. _addLayer).
      case _StudioTool.text:
      case _StudioTool.ayah:
      case _StudioTool.image:
      case _StudioTool.video:
      case _StudioTool.sticker:
      case _StudioTool.box:
      case _StudioTool.layers:
        return StudioLayersPanel(
          durationSec: _durationSec,
          positionSec: _posSec,
          onSeek: _seek,
          media: _mediaRows(),
          onSplitAudio: (l, {required dropVideo}) =>
              _splitLayerAudio(l, dropVideo: dropVideo),
          onFindAyahs: (l) => l.isLocal
              ? _findAyahs(
                  path: l.url,
                  sec: l.durationSec,
                  offset: l.frame.startSec,
                )
              : null,
        );
      case _StudioTool.background:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _panelTitle('Arka Plan'),
            ColorQuickRow(
              popular: kPopularBackgroundColors,
              title: 'Arka Plan Rengi',
              selected: _bgFile == null ? _bgColor : null,
              onSelected: (c) => setState(() {
                _bgColor = c;
                _releaseVideo();
                _bgFile = null;
                _bgIsVideo = false;
                _bgFx = LayerFx.none;
                _bgFxOpen = false;
              }),
              leading: [
                _MediaPickButton(
                  key: const Key('studio_pick_image'),
                  icon: PhosphorIconsRegular.image,
                  tooltip: 'Galeriden görsel seç',
                  selected: _bgFile != null && !_bgIsVideo,
                  onTap: _pickImage,
                ),
                const SizedBox(width: 8),
                _MediaPickButton(
                  key: const Key('studio_pick_video'),
                  icon: PhosphorIconsRegular.videoCamera,
                  tooltip: 'Galeriden video seç',
                  selected: _bgIsVideo,
                  onTap: _pickVideo,
                ),
                const SizedBox(width: 8),
              ],
            ),
            if (_bgIsVideo && _bgFile != null) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('studio_trim_video'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 44),
                  ),
                  onPressed: _publishing
                      ? null
                      : () => _trimVideo(_bgFile!, keepFx: true),
                  icon: const Icon(PhosphorIconsRegular.scissors, size: 18),
                  label: const Text('Videoyu Kırp'),
                ),
              ),
            ],
          ],
        );
      case _StudioTool.audio:
        return _buildAudioPanel();
    }
  }

  Widget _buildAudioPanel() {
    final tracks = ref.watch(reelAudioTracksProvider).value ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panelTitle('Ses'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Ses yok'),
              selected: _audioMode == _AudioMode.none,
              onSelected: (_) => _setNoAudio(),
            ),
            ChoiceChip(
              key: const Key('studio_pick_ayahs'),
              avatar: const Icon(PhosphorIconsRegular.bookOpen, size: 16),
              label: Text(_ayahMode ? 'Ayetleri değiştir' : 'Ayet Seç'),
              selected: _audioMode == _AudioMode.ayah,
              onSelected: _loadingAyahs ? null : (_) => _pickAyahs(),
            ),
            ActionChip(
              key: const Key('studio_upload_audio'),
              avatar: const Icon(PhosphorIconsRegular.uploadSimple, size: 16),
              label: const Text('Ses dosyası yükle'),
              onPressed: _splitting ? null : _pickAudioFile,
            ),
          ],
        ),
        if (_loadingAyahs) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Text(
                'Tilavet hazırlanıyor…',
                style: AppTypography.body(size: 13, color: AppColors.muted),
              ),
            ],
          ),
        ],
        if (_ayahMode) ...[
          const SizedBox(height: 12),
          Text(
            _rangeLabel,
            style: AppTypography.body(
              size: 14,
              weight: FontWeight.w700,
              color: AppColors.cream,
            ),
          ),
          Text(
            'Tilavet: Mishary Alafasy · meal ve tefsir gönderiye eklenir.',
            style: AppTypography.body(size: 12.5, color: AppColors.muted),
          ),
          const SizedBox(height: 8),
          Text(
            'Ayetler videoda nasıl görünsün?',
            style: AppTypography.body(size: 13, color: AppColors.cream2),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (mode, label) in [
                (AyahLayerMode.both, 'Arapça + Meal'),
                (AyahLayerMode.meal, 'Yalnız Meal'),
                (AyahLayerMode.arabic, 'Yalnız Arapça'),
                (null, 'Yalnız ses'),
              ])
                ChoiceChip(
                  key: Key('studio_recite_${mode?.db ?? 'none'}'),
                  label: Text(label),
                  selected: _recitationMode == mode,
                  onSelected: (_) => _setRecitationLayers(mode),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _recitationMode == null
                ? "Yalnız tilavet çalar; meal ve tefsir Reels'te düğmeyle açılır."
                : "Her ayet okunduğu anda görünür. Katmanlar'dan taşı, "
                      'biçimle; "Tüm ayet katmanlarına uygula" ile hepsine '
                      'uygula.',
            style: AppTypography.body(size: 12, color: AppColors.muted),
          ),
        ],
        if (tracks.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Müzik (küratörlü kütüphane)',
            style: AppTypography.body(
              size: 13,
              weight: FontWeight.w600,
              color: AppColors.cream2,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: ListView.separated(
              key: const Key('studio_music_rail'),
              scrollDirection: Axis.horizontal,
              itemCount: tracks.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final t = tracks[i];
                return ChoiceChip(
                  avatar: const Icon(PhosphorIconsRegular.musicNotes, size: 16),
                  label: Text(
                    t.artist.isEmpty ? t.title : '${t.title} · ${t.artist}',
                  ),
                  selected:
                      _audioMode == _AudioMode.music && _audioTrackId == t.id,
                  onSelected: (_) => _pickMusic(t),
                );
              },
            ),
          ),
          // Ses kesme: parçanın hangi saniyeden başlayacağı.
          if (_audioMode == _AudioMode.music &&
              _musicSec > kMinPostSec + 1) ...[
            const SizedBox(height: 12),
            Text(
              'Müzik başlangıcı: ${_fmt(_musicStart)} '
              '· ${_fmt(_musicSec - _musicStart)} çalar',
              key: const Key('studio_music_start_label'),
              style: AppTypography.body(size: 13, color: AppColors.cream2),
            ),
            Slider(
              key: const Key('studio_music_start'),
              min: 0,
              max: _musicSec - kMinPostSec,
              value: _musicStart.clamp(0, _musicSec - kMinPostSec),
              onChanged: _setMusicStart,
              onChangeEnd: (_) => ref
                  .read(studioLayersProvider.notifier)
                  .clampAll(_durationSec),
            ),
          ],
        ],
      ],
    );
  }

  // ── Önizleme → PNG / "Reelsi kaydet" (MP4) ───────────────────────────────

  /// Önizlemeyi PNG baytlarına çevirir ([pixelRatio] × 360 genişlik).
  Future<Uint8List?> _renderPng({double pixelRatio = 3.0}) async {
    // Çağıranlar (`_export`, `_publish`) hemen öncesinde `setState` yapıyor;
    // `setState` yalnız kare PLANLAR. Bekleyen kare koşmadan `toImage()`
    // çağrılırsa boundary hâlâ `needsPaint` olur → assert / bayat kare.
    await WidgetsBinding.instance.endOfFrame;
    // ponytail: seçilen font önizlemede çizildiği an inmiş olur; yayın ondan
    // sonra geldiği için beklenmiyor. Font seçip aynı saniyede yayınlayan
    // yedek fontla çıkabilir — gerekirse GoogleFonts.pendingFonts() bekle
    // (testte sahte saatle askıda kalıyor, zaman aşımıyla birlikte ekle).
    if (!mounted) return null;
    final boundary =
        _previewKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  }

  /// "Reelsi kaydet": seçilen çözünürlükte GERÇEK MP4 üretir (cihazda; K1
  /// 2026-11-21'de kaldırıldı) ve galeriye kaydeder.
  ///
  /// Flutter yalnız durağan parçaları çizer: arka plan PNG'si (görsel/renk) ve
  /// z-sıralı şeffaf "bant" PNG'leri (yazı/ayet/görsel/kutu/altyazı, içeriğin
  /// değiştiği her aralık için bir tane — [buildExportSegments]). Video arka
  /// plan + efekti, video katmanları ve ses native'de birleşir
  /// ([ReelExportService]). Reels'e yayın akışı DEĞİŞMEDİ.
  Future<void> _exportMp4() async {
    final res = await showModalBottomSheet<ReelResolution>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Çözünürlük', style: AppTypography.display(size: 20)),
            for (final r in ReelResolution.values)
              ListTile(
                key: Key('studio_res_${r.label}'),
                leading: const Icon(PhosphorIconsRegular.videoCamera),
                title: Text(r.label),
                subtitle: Text(
                  '${r.width}×${_storyMode ? r.height : r.width} MP4',
                ),
                onTap: () => Navigator.of(ctx).pop(r),
              ),
          ],
        ),
      ),
    );
    if (res == null || !mounted) return;
    _stopPlayback();
    final layerCtrl = ref.read(studioLayersProvider.notifier)
      ..clampAll(_durationSec)
      ..select(null);
    final service = ref.read(reelExportServiceProvider);
    // Video arka plan kısa kalırsa ses/katmanlar boş görüntüye taşmasın:
    // MP4 videonun süresiyle sınırlanır (Reels'te video döngüye girer).
    final bgLen = _bgIsVideo && _bgVideo?.value.isInitialized == true
        ? _bgVideo!.value.duration.inMilliseconds / 1000
        : double.infinity;
    final dur = _durationSec < bgLen ? _durationSec : bgLen;
    final w = res.width;
    final h = _storyMode ? res.height : res.width;
    final scale = w / 360;
    final designH = _storyMode ? 640.0 : 360.0;
    final savedPos = _posSec;
    final progress = ValueNotifier<double?>(null);
    var cancelled = false;
    var dialogOpen = true;
    setState(() => _exporting = true);
    final navigator = Navigator.of(context, rootNavigator: true);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: const Text('Reels videosu hazırlanıyor'),
            content: ValueListenableBuilder<double?>(
              valueListenable: progress,
              builder: (_, p, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LinearProgressIndicator(value: p == null ? null : p / 100),
                  const SizedBox(height: 10),
                  Text(
                    p == null ? 'Kareler hazırlanıyor…' : '%${p.round()}',
                    style: AppTypography.body(size: 13),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                key: const Key('studio_export_cancel'),
                onPressed: () {
                  cancelled = true;
                  dialogOpen = false;
                  unawaited(service.cancel().catchError((_) {}));
                  Navigator.of(ctx).pop();
                },
                child: const Text('İptal'),
              ),
            ],
          ),
        ),
      ),
    );
    void closeDialog() {
      if (dialogOpen) {
        dialogOpen = false;
        navigator.pop();
      }
    }

    final tmp = await getTemporaryDirectory();
    final work = Directory(
      '${tmp.path}/reel_export_${DateTime.now().millisecondsSinceEpoch}',
    )..createSync(recursive: true);
    var n = 0;
    Future<String> capture() async {
      final bytes = await _renderPng(pixelRatio: scale);
      if (bytes == null) throw StateError('Önizleme çizilemedi.');
      final f = File('${work.path}/p${n++}.png');
      await f.writeAsBytes(bytes);
      return f.path;
    }

    try {
      final layers = ref.read(studioLayersProvider).visible;
      final cues = _overlayOn ? _cues : (_found?.cues ?? const <MealCue>[]);

      // Arka plan.
      final Map<String, Object?> bg;
      final bgVideo = _bgIsVideo ? _bgFile : null;
      if (bgVideo != null) {
        bg = {
          'type': 'video',
          'path': bgVideo.path,
          // Önizlemede arka plan bulanıklığı KAYNAK pikselinde (FxBackground
          // kaynağı kendi ölçüsünde çizer) — native de kaynakta uygular.
          'fx': fxSpec(_bgFx),
          // Reels kuralı: başka ses seçili değilse videonun kendi sesi.
          'keepAudio': _videoHasAudio && _bgAudioOn,
        };
      } else {
        setState(
          () => _capture = (
            layers: const <StudioLayer>[],
            subtitle: false,
            bgOnly: true,
          ),
        );
        bg = {'type': 'image', 'path': await capture()};
      }

      // Z-sıralı üst katmanlar.
      final elements = <Map<String, Object?>>[];
      for (final e in buildExportSegments(
        layers: layers,
        cues: cues,
        durationSec: dur,
      )) {
        if (cancelled) return;
        switch (e) {
          case ExportBand b:
            final segs = <Map<String, Object?>>[];
            for (final (a, z) in b.segments) {
              if (cancelled) return;
              setState(() {
                _posSec = (a + z) / 2;
                _capture = (
                  layers: b.layers,
                  subtitle: b.subtitle,
                  bgOnly: false,
                );
              });
              segs.add({
                'startMs': (a * 1000).round(),
                'endMs': (z * 1000).round(),
                'path': await capture(),
              });
            }
            elements.add({'type': 'band', 'segments': segs});
          case ExportVideo v:
            final l = v.layer;
            if (!l.isLocal) continue;
            final f = l.frame;
            final bw = 360 * 0.5 * f.scale * scale;
            elements.add({
              'type': 'video',
              'path': l.url,
              'startMs': (f.startSec * 1000).round(),
              'endMs': (f.endSec * 1000).round(),
              'cx': f.x * 360 * scale,
              'cy': f.y * designH * scale,
              'w': bw,
              'h': bw / l.fx.aspectAfter(l.aspect),
              'rotation': f.rotation,
              'opacity': f.opacity,
              'fx': fxSpec(l.fx, blurScale: scale),
            });
        }
      }
      if (mounted) setState(() => _capture = null);

      // Ses: Reels'te ne çalıyorsa o.
      final audio = <List<Map<String, Object?>>>[];
      final durMs = (dur * 1000).round();
      // Ses katmanları ve sesli video katmanları karışıma kendi anında girer.
      for (final (i, l) in layers.indexed) {
        if (cancelled) return;
        final (String? path, double len) = switch (l) {
          AudioLayer a when a.isLocal => (a.url, a.durationSec),
          VideoLayer v when v.sound && v.isLocal => (v.url, v.durationSec),
          _ => (null, 0.0),
        };
        if (path == null) continue;
        final f = l.frame;
        final span = [
          len,
          f.endSec - f.startSec,
          dur - f.startSec,
        ].reduce((x, y) => x < y ? x : y);
        if (span <= 0) continue;
        audio.add(
          await delayedAudioSequence(
            path: path,
            startSec: f.startSec,
            lengthSec: span,
            silence: File('${work.path}/gap$i.wav'),
          ),
        );
      }
      if (_audioMode == _AudioMode.music && _musicUrl != null) {
        final f = await downloadToFile(_musicUrl!, File('${work.path}/music'));
        final from = (_musicStart * 1000).round();
        audio.add([
          {'path': f.path, 'startMs': from, 'endMs': from + durMs},
        ]);
      } else if (_ayahMode) {
        final seq = <Map<String, Object?>>[];
        for (final (i, c) in _cues.indexed) {
          if (cancelled) return;
          final f = await downloadToFile(
            ayahAudioUrl(c.surah, c.ayah),
            File('${work.path}/a$i.mp3'),
          );
          seq.add({
            'path': f.path,
            'startMs': 0,
            'endMs': ((c.endSec - c.startSec) * 1000).round(),
          });
        }
        audio.add(seq);
      }
      if (cancelled) return;

      progress.value = 0;
      final out = await service.export({
        'w': w,
        'h': h,
        'durationMs': durMs,
        'bg': bg,
        'elements': elements,
        'audio': audio,
      }, onProgress: (p) => progress.value = p);
      if (cancelled) {
        unawaited(File(out).delete().catchError((_) => File(out)));
        return;
      }
      if (!await Gal.hasPermission()) await Gal.requestPermission();
      await Gal.putVideo(out);
      unawaited(File(out).delete().catchError((_) => File(out)));
      closeDialog();
      if (mounted) _snack('Reels videosu galeriye kaydedildi (${res.label}).');
    } catch (e) {
      closeDialog();
      if (!cancelled && mounted) {
        _snack(switch (e) {
          GalException _ =>
            'Galeriye kaydedilemedi. Fotoğraflar iznini kontrol et.',
          PlatformException(:final message) =>
            message ?? 'Video hazırlanamadı.',
          SocketException _ || HttpException _ =>
            'Ses indirilemedi. İnternet bağlantını kontrol et.',
          _ => 'Video hazırlanamadı. Tekrar dene.',
        });
      }
    } finally {
      unawaited(work.delete(recursive: true).catchError((_) => work));
      progress.dispose();
      if (mounted) {
        setState(() {
          _capture = null;
          _posSec = savedPos;
          _exporting = false;
        });
      }
      layerCtrl.clampAll(_durationSec);
    }
  }

  /// Yayınlanacak/paylaşılacak baytlar — tek kaynak (`_export`, `_publish`).
  Future<Uint8List?> _bytesToPublish() => _renderPng();

  // ── Reels'e yayınla ───────────────────────────────────────────────────────

  /// Stüdyo çıktısını onay kuyruğuna gönderir (sunucuda `status='pending'`).
  ///
  /// Medya GERÇEKTEN yüklenir ([ISocialRepository.uploadPostMedia] — iki yayın
  /// yolunun ortak yolu):
  /// * video arka plan → mp4 yüklenir, `kind: 'video'`, `videoUrl`
  /// * şablon/görsel  → önizlemenin PNG'si yüklenir, `kind: 'still'`, `mediaUrl`
  ///
  /// Arapça / meal / künye AYRI alanlar olarak gider: Reels oynatıcısı metni
  /// arka planın ÜSTÜNE kendi çizer (`_ReelComposition` RTL Arapça bloğu +
  /// `_ReelOverlay` meal/künye), bu yüzden hepsini `meal` içine gömmek
  /// oynatıcının Arapça bloğunu boş bırakırdı.
  Future<void> _publish() async {
    final layerCtrl = ref.read(studioLayersProvider.notifier);
    // Kuyruk ekran açıkken alınır: hazırlık sonrası ekran kapanmış olsa bile
    // iş (ve geçici dosyaların sahipliği) kaybolmasın.
    final queue = ref.read(reelUploadProvider.notifier);
    layerCtrl.clampAll(_durationSec);
    final visible = ref.read(studioLayersProvider).visible;
    // Ses katmanı görüntü değildir: PNG'den katman ayıklamayı gerektirmez.
    final hasLayers = visible.any((l) => l is! AudioLayer);
    if (!_ayahMode && visible.isEmpty && !_bgIsVideo) {
      _snack('Yayınlamak için önce bir katman ekleyin.');
      return;
    }
    final layerError = validateLayers(
      ref.read(studioLayersProvider).visible,
      _durationSec,
    );
    if (layerError != null) {
      _snack(layerError);
      return;
    }
    if (!ref.read(isSignedInProvider)) {
      _snack('Yayınlamak için giriş yapmanız gerekiyor.');
      return;
    }
    // Savunma amaçlı: buton zaten kilitli, ama kapı burada da dursun —
    // ileride biri butonun koşulunu değiştirirse kural sessizce kalkmasın.
    if (!_rightsAccepted) {
      _snack('Yayınlamak için telif onayını işaretlemen gerekiyor.');
      return;
    }
    if (_tags.length < kMinReelTags) {
      _snack('Yayınlamak için en az 1 etiket seç.');
      return;
    }
    setState(() => _publishing = true);
    final ReelUploadTask task;
    try {
      // HAZIRLIK ekran açıkken: PNG render'ı widget ağacına muhtaç, katman ve
      // ses baytları da şimdi okunur. Yükleme + createPost arka plan
      // kuyruğunda sürer (üst bant ilerlemeyi gösterir), ekran hemen kapanır.
      task = await _prepareUpload(hasLayers: hasLayers);
    } catch (e) {
      if (mounted) {
        _snack(e is StateError ? e.message : 'Yayınlama hatası: $e');
        setState(() => _publishing = false);
      }
      return;
    }
    queue.enqueue(task);
    if (!mounted) return;
    layerCtrl.clear();
    setState(() => _publishing = false);
    await Navigator.of(context).maybePop();
  }

  /// Yayını ekrandan bağımsız bir [ReelUploadTask]'a çevirir. Görev yalnız
  /// burada yakalanan değerleri kullanır; geçici dosyaların sahipliği ona
  /// geçer (dispose silmez — görev başarıda ya da iş kapatılınca siler).
  Future<ReelUploadTask> _prepareUpload({required bool hasLayers}) async {
    final repo = ref.read(socialRepositoryProvider);
    _stopPlayback();
    final layers = ref.read(studioLayersProvider).visible;
    // Yerel medya katmanlarının baytları (index → bayt, sıra korunur).
    final layerBytes = <int, Uint8List>{};
    for (var i = 0; i < layers.length; i++) {
      final local = switch (layers[i]) {
        final MediaLayer m when m.isLocal => m.url,
        final AudioLayer a when a.isLocal => a.url,
        _ => null,
      };
      if (local != null) {
        final f = File(local);
        if (f.lengthSync() > kAyahVideoMaxBytes) {
          throw StateError('Bir katman dosyası çok büyük (en fazla 20 MB).');
        }
        layerBytes[i] = await f.readAsBytes();
      }
    }
    final video = _bgIsVideo ? _bgFile : null;
    Uint8List? bytes;
    if (video != null) {
      if (video.lengthSync() > kAyahVideoMaxBytes) {
        throw StateError("Video 20 MB'tan büyük olduğu için yayınlanamaz.");
      }
      bytes = await video.readAsBytes();
    } else if (_overlayOn || hasLayers) {
      // Meal'i ve katmanları oynatıcı zamanıyla çizecek: PNG'ye yakılmaz.
      if (!mounted) throw StateError('Ekran kapandı; yayın iptal edildi.');
      setState(() {
        // Videodan bulunan altyazıyı da oynatıcı zamanla çizer.
        _captureNoText = _overlayOn || _found != null;
        _captureNoLayers = hasLayers;
      });
      try {
        bytes = await _renderPng();
      } finally {
        if (mounted) {
          setState(() {
            _captureNoText = false;
            _captureNoLayers = false;
          });
        }
      }
    } else {
      bytes = await _bytesToPublish();
    }
    if (bytes == null) {
      throw StateError('Önizleme hazırlanamadı. Tekrar dene.');
    }
    final mainBytes = bytes;

    final first = _ayahMode ? _rangeAyahs[_cues.first.ayah] : null;
    final meals = _ayahMode
        ? [for (final c in _cues) _rangeAyahs[c.ayah]?.meal ?? ''].join(' ')
        : '';
    final found = _ayahMode ? null : _foundCuesFor(_durationSec);
    final reference = _ayahMode
        ? _rangeRef
        : (found == null ? '' : _found!.reference);
    final caption = _description.text.trim();
    final tags = _tags;
    final isVideo = video != null;
    final templateId = 'solid:${_bgColor.toARGB32().toRadixString(16)}';
    final audioTrackId = _audioMode == _AudioMode.music ? _audioTrackId : null;
    final mealCues = _ayahMode ? _cues : found;
    final mealCueStyle = found != null ? _found!.style : null;
    final durationSec = _durationSec;
    final audioStartSec = _audioMode == _AudioMode.music ? _musicStart : 0.0;
    final recitation = _ayahMode;
    final mealOverlay = _overlayOn;
    final cardStyle = CardStyle(
      font: _fontFamily,
      color: _textColor.toARGB32(),
      size: _fontSize,
      pos: _textPosition,
    );
    // Görsel arka planın efekti PNG'ye girdi; yalnız video taşır.
    final bgFx = isVideo ? _bgFx : LayerFx.none;
    final square = !_storyMode;
    final videoAudio = isVideo && _videoHasAudio && _bgAudioOn;

    // Geçici dosyaların sahipliği göreve geçer.
    final store = _videoStore;
    final temps = <String>[?_trimmedPath, ..._layerVideoTemps];
    _trimmedPath = null;
    _layerVideoTemps.clear();

    // Toplam ilerleme bayta göre (son %5 createPost'a ayrılır). Yüklenen
    // parçanın URL'si saklanır → "Tekrar dene" aynı parçayı yeniden yüklemez.
    final total = [
      mainBytes.length,
      for (final b in layerBytes.values) b.length,
    ].fold<int>(0, (a, b) => a + b);
    final layerUrls = <int, String>{};
    String? mainUrl;
    return ReelUploadTask(
      run: (report) async {
        var done = 0;
        Future<String> upload(
          Uint8List b, {
          required bool isVideo,
          String? audioExt,
        }) async {
          final url = await repo.uploadPostMedia(
            b,
            isVideo: isVideo,
            audioExt: audioExt,
            onProgress: (p) => report((done + p * b.length) / total * 0.95),
          );
          done += b.length;
          return url;
        }

        // Görsel katmanlar ÖNCE: biri yüklenemezse ana medya boşa yüklenmesin.
        // Yerel dosya → yazarın post-media adresi (sunucu yalnız kendi
        // klasöründeki dosyayı kabul eder; moderatör de bu dosyayı görür).
        for (final MapEntry(key: i, value: b) in layerBytes.entries) {
          if (layerUrls[i] == null) {
            // Ses katmanı da mp4 (yalnız ses izi) olarak yüklenir.
            layerUrls[i] = await upload(
              b,
              isVideo: layers[i] is VideoLayer || layers[i] is AudioLayer,
              // Kullanıcının yüklediği ses kendi uzantısıyla (ayrılan ses mp4).
              audioExt: switch (layers[i]) {
                final AudioLayer a => userAudioExt(a.url),
                _ => null,
              },
            );
          } else {
            done += b.length;
          }
        }
        final url = mainUrl ??= await upload(mainBytes, isVideo: isVideo);
        final publishedLayers = [
          for (var i = 0; i < layers.length; i++)
            switch (layers[i]) {
              final MediaLayer m when layerUrls[i] != null => m.withUrl(
                layerUrls[i]!,
              ),
              final AudioLayer a when layerUrls[i] != null => a.withUrl(
                layerUrls[i]!,
              ),
              final l => l,
            },
        ];
        await repo.createPost(
          reference: reference,
          arabic: first?.arabic ?? '',
          meal: meals.length > 2000 ? meals.substring(0, 2000) : meals,
          // Açıklama kullanıcının yazdığı metin (künye zaten çipte
          // görünüyor); boşsa oynatıcı meal'e düşer.
          caption: caption,
          tags: tags,
          kind: isVideo ? 'video' : 'still',
          // 'still' → poster/görsel; 'video' → oynatılabilir mp4.
          mediaUrl: isVideo ? null : url,
          videoUrl: isVideo ? url : null,
          templateId: templateId,
          audioTrackId: audioTrackId,
          mealCues: mealCues,
          mealCueStyle: mealCueStyle,
          studio: StudioReelExtras(
            durationSec: durationSec,
            audioStartSec: audioStartSec,
            recitation: recitation,
            mealOverlay: mealOverlay,
            cardStyle: cardStyle,
            layers: publishedLayers,
            bgFx: bgFx,
            square: square,
            videoAudio: videoAudio,
          ),
        );
      },
      cleanup: () async {
        for (final p in temps) {
          await store?.discard(p);
        }
      },
    );
  }

  void _snack(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  // ── Önizleme widget'ı ─────────────────────────────────────────────────────

  /// Ekrandaki önizleme çerçevesi: yuvarlak köşe + ince kenarlık. PNG'ye
  /// GİRMEZ (yakalanan `RepaintBoundary` bunun içinde).
  Widget _framed(Widget capture) => ClipRRect(
    borderRadius: AppRadii.lgAll,
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: AppRadii.lgAll,
        border: Border.all(
          color: AppColors.leafOnMedia.withValues(alpha: 0.35),
        ),
      ),
      child: capture,
    ),
  );

  Widget _buildPreview() {
    final layerState = ref.watch(studioLayersProvider);
    final layers = ref.read(studioLayersProvider.notifier);
    // Metin hizalama
    final Alignment textAlignment = switch (_textPosition) {
      CardTextPos.top => Alignment.topCenter,
      CardTextPos.center => Alignment.center,
      CardTextPos.bottom => Alignment.bottomCenter,
    };

    final video = _bgVideo;
    Widget backgroundWidget;
    if (_bgIsVideo && video != null && video.value.isInitialized) {
      // FittedBox+SizedBox = BoxFit.cover'ın video karşılığı: dikey kartta
      // videonun kendi en-boyu korunur, taşan kısım kırpılır.
      backgroundWidget = FxBackground(
        fx: _bgFx,
        sourceSize: video.value.size,
        child: VideoPlayer(video),
      );
    } else if (_bgIsVideo) {
      // Oynatıcı henüz hazır değil ya da kurulamadı — seçim yine de geçerli.
      backgroundWidget = ColoredBox(
        color: Colors.black,
        child: Center(
          child: Icon(
            PhosphorIconsRegular.videoCamera,
            size: 40,
            color: AppColors.leafOnMedia,
            semanticLabel: 'Seçili video arka planı',
          ),
        ),
      );
    } else if (_bgFile != null) {
      backgroundWidget = FxBackground(
        fx: _bgFx,
        sourceSize: Size(_bgAspect * 1000, 1000),
        child: Image.file(_bgFile!, fit: BoxFit.fill),
      );
    } else {
      backgroundWidget = Container(color: _bgColor);
    }

    // Tilavet + meal görünür: okunan ayetin meali (Arapçasıyla) önizlenir.
    // Reels'te aynı metni oynatıcı çizer (PNG'ye yakılmaz).
    final cueAyah = _overlayOn ? _rangeAyahs[_currentCue!.ayah] : null;
    final shownText = cueAyah?.meal ?? '';
    final shownArabic = cueAyah?.arabic ?? '';
    final Widget textWidget = Text(
      shownText,
      textAlign: TextAlign.center,
      style: studioFont(
        _fontFamily,
        TextStyle(
          fontSize: _fontSize,
          color: _textColor,
          height: 1.4,
          shadows: const [
            Shadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 2)),
          ],
        ),
      ),
    );

    // MP4 dışa aktarma karesi: yalnız arka plan YA DA yalnız bir bant.
    final cap = _capture;
    final showBg = cap == null || cap.bgOnly;
    final showText = !_captureNoText && (cap == null || cap.subtitle);
    final stackLayers = cap != null
        ? cap.layers
        : _captureNoLayers
        ? const <StudioLayer>[]
        : layerState.visible;

    // Boyutu artık çağıran veriyor (sabit 360×640 / 360×360 tuval), bu yüzden
    // buradaki `AspectRatio` kaldırıldı — çıktı çözünürlüğü deterministik.
    // PNG çekilen katman (`_previewKey`) TAM DİKDÖRTGEN: yuvarlak köşe ve
    // kenarlık yalnız ekrandaki çerçevede ([_framed]) — yayınlanan kart
    // Reels'te kenarlıksız tam ekran çıksın.
    return _framed(
      RepaintBoundary(
        key: _previewKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (showBg) backgroundWidget,
            // Hafif karartma yalnız görsel/video üstünde (metin okunurluğu);
            // düz renk kullanıcının seçtiği renkte kalır.
            if (showBg && _bgFile != null)
              Container(color: Colors.black.withValues(alpha: 0.25)),
            // Metin katmanı — Arapça varsa üstte, RTL + Amiri Quran
            // (domain kuralı 2). Meal düzenlenebilir metin alanından gelir.
            if (showText && cueAyah != null)
              Align(
                alignment: textAlignment,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 32,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (shownArabic.isNotEmpty) ...[
                        Directionality(
                          textDirection: TextDirection.rtl,
                          child: Text(
                            shownArabic,
                            textAlign: TextAlign.center,
                            style: arabicStyle(
                              size: _fontSize * 1.35,
                              color: _textColor,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      textWidget,
                    ],
                  ),
                ),
              ),
            // Katmanlar — Reels'te de aynı çiziciyle, aynı saatle çizilir.
            // Videodan bulunan ayet/meal altyazısı (Reels'te oynatıcı çizer).
            if (showText && _found != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: 24,
                child: Center(
                  child: MealSubtitleBox(
                    key: const Key('studio_found_subtitle'),
                    sec: _posSec,
                    cues: _found!.cues,
                    style: _found!.style,
                  ),
                ),
              ),
            if (stackLayers.isNotEmpty)
              Positioned.fill(
                child: LayerStack(
                  key: const Key('studio_layer_stack'),
                  layers: stackLayers,
                  t: _posSec,
                  designSize: Size(360, _storyMode ? 640 : 360),
                  editing: cap == null && !_playing,
                  selectedId: layerState.selectedId,
                  onSelect: layers.select,
                  onFrameChanged: layers.setFrame,
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ── Ana build ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // Katman durumu ekran yaşadıkça yaşasın (autoDispose). `listen` tutar
    // ama ekranı yeniden çizdirmez.
    ref.listen(studioLayersProvider, (_, _) {});
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppHeader(title: 'Video Edit'),
            // ── Önizleme — KAYDIRILAN LİSTENİN DIŞINDA ───────────────────
            // Daha önce `ListView`in ilk çocuğuydu. `ListView` tembeldir:
            // kullanıcı "Reels'e Yayınla"ya ulaşmak için kaydırınca önizleme
            // görünür alanı terk eder, `RenderSliverMultiBoxAdaptor` onu
            // layout eder ama BOYAMAZ → `_previewKey`in RepaintBoundary'si
            // `needsPaint` kalır ve `toImage()` `!debugNeedsPaint` assert'iyle
            // patlar (release'de `layer! as OffsetLayer` cast'i / bayat kare).
            //
            // Sabit 360×640 tuval + `FittedBox`: tuval boyutu ekrandan
            // BAĞIMSIZ olduğu için `pixelRatio: 3.0` her cihazda tam
            // 1080×1920 (Story) / 1080×1080 (Kare) üretir — önceden çıktı
            // ekran genişliğine göre değişiyordu. `FittedBox` yalnız gösterimi
            // ölçekler; boundary katmanı 360×640'ta kaydedilir.
            Flexible(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: FittedBox(
                  child: SizedBox(
                    // Test bu anahtarla "önizleme kaydırılan listenin İÇİNDE
                    // değil" değişmezini kilitliyor.
                    key: const Key('studio_preview_canvas'),
                    width: 360,
                    height: _storyMode ? 640 : 360,
                    child: _buildPreview(),
                  ),
                ),
              ),
            ),
            Center(
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: true,
                    label: Text('Story (9:16)'),
                    icon: Icon(PhosphorIconsRegular.rectangle, size: 16),
                  ),
                  ButtonSegment(
                    value: false,
                    label: Text('Kare (1:1)'),
                    icon: Icon(PhosphorIconsRegular.square, size: 16),
                  ),
                ],
                selected: {_storyMode},
                onSelectionChanged: (v) {
                  // Katman koordinatları oransal (0–1): geçişte yerinde
                  // kalırlar, yalnız tuval yüksekliği değişir. Kare gönderi
                  // Reels'te `square` ile 1:1 kutuda çizilir.
                  setState(() => _storyMode = v.first);
                },
              ),
            ),
            _buildTimeline(),
            _buildToolbar(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                children: [
                  if (_panelOpen) ...[
                    _buildToolPanel(),
                    const SizedBox(height: 20),
                  ],
                  // ── Alt eylem butonları ──────────────────────────────────
                  // Telif beyanı — CreatePostSheet'teki kapının aynısı.
                  // CheckboxListTile bilerek seçildi: dokunma hedefi, metne
                  // dokunup değiştirme ve işaretli/işaretsiz durumunun ekran
                  // okuyucuya bildirilmesi native olarak geliyor.
                  TextField(
                    key: const Key('studio_description'),
                    controller: _description,
                    enabled: !_publishing,
                    maxLines: 3,
                    maxLength: 500,
                    textCapitalization: TextCapitalization.sentences,
                    style: AppTypography.body(size: 15, color: AppColors.cream),
                    decoration: InputDecoration(
                      labelText: 'Açıklama',
                      hintText: 'Reels hakkında birkaç söz (isteğe bağlı)…',
                      hintStyle: AppTypography.body(
                        size: 14,
                        color: AppColors.muted,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  ReelTagPicker(
                    selected: _tags,
                    onChanged: _publishing
                        ? (_) {}
                        : (t) => setState(() => _tags = t),
                  ),
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    key: const Key('studio_rights_checkbox'),
                    value: _rightsAccepted,
                    onChanged: _publishing
                        ? null
                        : (v) => setState(() => _rightsAccepted = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      'Bu içeriğin bana ait olduğunu veya paylaşma hakkım '
                      'olduğunu onaylıyorum.',
                      style: AppTypography.body(size: 13),
                    ),
                  ),
                  const SizedBox(height: 4),
                  FilledButton.icon(
                    onPressed:
                        _publishing ||
                            _exporting ||
                            _loadingAyahs ||
                            !_rightsAccepted ||
                            _tags.length < kMinReelTags
                        ? null
                        : _publish,
                    icon: _publishing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            PhosphorIconsRegular.uploadSimple,
                            size: 18,
                          ),
                    label: const Text("Reels'e Yayınla"),
                  ),
                  const SizedBox(height: 8),
                  if (_rightsAccepted && _tags.isEmpty)
                    Padding(
                      key: const Key('studio_tags_hint'),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Yayınlamak için en az 1 etiket seç.',
                        style: AppTypography.body(
                          size: 12,
                          color: AppColors.cream2,
                        ),
                      ),
                    ),
                  if (!_rightsAccepted)
                    Padding(
                      key: const Key('studio_rights_hint'),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Yayınlamak için önce telif onayını işaretle.',
                        style: AppTypography.body(
                          size: 12,
                          color: AppColors.cream2,
                        ),
                      ),
                    ),
                  Text(
                    _bgIsVideo
                        ? 'Videon arka plan olarak yüklenir; ayet metnini Reels '
                              'oynatıcısı üstüne çizer.'
                        : 'Gördüğün kartın kendisi yüklenir; yayına yönetici '
                              'onayından sonra girer.',
                    style: AppTypography.body(size: 12, color: AppColors.muted),
                  ),
                  // "Reelsi kaydet": gerçek MP4 (video arka planda da).
                  ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      key: const Key('studio_export_mp4'),
                      onPressed: _exporting || _publishing ? null : _exportMp4,
                      icon: _exporting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(
                              PhosphorIconsRegular.downloadSimple,
                              size: 18,
                            ),
                      label: const Text('Reelsi kaydet'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Yardımcı widget'lar ──────────────────────────────────────────────────────

/// Araç çubuğu sekmesi: ikon + etiket; seçili olan yeşil dolgulu.
class _ToolTab extends StatelessWidget {
  const _ToolTab({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.onGold : AppColors.cream2;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.gold : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 64, minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 22, color: fg),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    style: AppTypography.body(
                      size: 11.5,
                      weight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Arka plan seçici şeridindeki galeri düğmesi (görsel / video).
class _MediaPickButton extends StatelessWidget {
  const _MediaPickButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: AppDurations.fast,
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: selected ? AppColors.goldFaint : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AppColors.gold : AppColors.line,
              width: selected ? 2.5 : 1,
            ),
          ),
          child: Icon(
            icon,
            color: selected ? AppColors.goldInk : AppColors.muted,
            size: 22,
            semanticLabel: tooltip,
          ),
        ),
      ),
    );
  }
}
