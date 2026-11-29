import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../home/continue_state.dart';
import '../../ui/core/app_icons.dart';
import 'package:just_audio/just_audio.dart';

import '../../data/ayah_audio.dart';
import '../../data/device_services.dart';
import '../../data/local/app_database.dart';
import '../../data/repositories.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../../ui/core/ayah_note.dart';
import '../../ui/core/widgets.dart';
import '../../domain/turkish_text.dart';

/// Sepya okuma modu kendi SABİT paletini kurar ve global temadan bağımsızdır.
/// Bu yüzden sepya zemininin üstünde `AppColors.cream/muted/goldInk/lineSoft`
/// okumak yasak: koyu temada bunlar açık tonlara döner ve açık sepya zemininde
/// kaybolur (koyu tema + sepya = #F3EADB metin, #F3EADB zemin → 1.0:1).
///
/// Kontrast oranları [bg] üstünde ölçüldü; hepsi WCAG AA (4.5:1) üstünde.
class _SepiaPalette {
  const _SepiaPalette();

  /// Sayfa zemini.
  Color get bg => const Color(0xFFF3EADB);

  /// Birincil metin (meal, başlık) — 12.8:1.
  Color get fg => const Color(0xFF2C2418);

  /// İkincil metin (süre, pasif kontrol) — 5.5:1.
  Color get sub => const Color(0xFF6A5B41);

  /// Altın metin/ikonun sepya eşi — `AppColors.goldInk`'in açık tonu. 5.0:1.
  /// Parlak altın (`#D4B25B`) burada 1.66:1'de kalırdı.
  Color get ink => const Color(0xFF7E5F14);

  /// Ayraç / hairline — `AppColors.lineSoft`'un sepya eşi.
  Color get line => fg.withValues(alpha: 0.10);

  /// Rozet zemini + filigran ikon — `AppColors.goldFaint`'in sepya eşi.
  /// Alfa 0.08: üstündeki [ink] metin tam 4.5:1 kalır.
  Color get faint => ink.withValues(alpha: 0.08);

  /// Tilavet barı zemini — sayfadan bir tık koyu.
  Color get barBg => const Color(0xFFEADFCB);
}

const _kSepia = _SepiaPalette();

final surahsProvider = FutureProvider<List<Surah>>(
  (ref) => ref.read(contentRepositoryProvider).surahs(),
);

final surahAyahsProvider = FutureProvider.family<List<Ayah>, int>(
  (ref, number) => ref.read(contentRepositoryProvider).ayahsForSurah(number),
);

/// Tilavet oynatıcı durumu — hangi sure/ayet çalıyor, sıradaki konum, oynuyor mu.
class QuranPlayback {
  const QuranPlayback({
    this.surahNumber,
    this.surahName = '',
    this.ayahNumbers = const [],
    this.index = -1,
    this.playing = false,
  });

  final int? surahNumber;

  /// Bildirim/kilit ekranı başlığı için sure adı. Tilavet artık ekran dışında
  /// da sürdüğü için oynatıcının "ne çaldığını" kendi başına bilmesi gerekiyor.
  final String surahName;
  final List<int> ayahNumbers; // sure içindeki ayet numaraları (sıra)
  final int index; // ayahNumbers içindeki çalan konum
  final bool playing;

  bool get active =>
      surahNumber != null && index >= 0 && index < ayahNumbers.length;
  int? get currentAyah => active ? ayahNumbers[index] : null;
  int get total => ayahNumbers.length;
  bool get hasPrev => active && index > 0;
  bool get hasNext => active && index < ayahNumbers.length - 1;

  /// Bu sure-ayet çifti şu an çalan ayet mi (satır vurgusu için).
  bool isCurrent(int surah, int ayah) =>
      surahNumber == surah && currentAyah == ayah;

  QuranPlayback copyWith({
    int? surahNumber,
    String? surahName,
    List<int>? ayahNumbers,
    int? index,
    bool? playing,
  }) => QuranPlayback(
    surahNumber: surahNumber ?? this.surahNumber,
    surahName: surahName ?? this.surahName,
    ayahNumbers: ayahNumbers ?? this.ayahNumbers,
    index: index ?? this.index,
    playing: playing ?? this.playing,
  );
}

/// Tilavet ViewModel'ı — ayetleri sırayla çalar; bittiğinde otomatik sonraki
/// ayete geçer. Tüm oynatma [AudioService] üzerinden tek oynatıcıda yürür.
class QuranPlayerController extends Notifier<QuranPlayback> {
  AudioService get _audio => ref.read(audioServiceProvider);
  StreamSubscription<ProcessingState>? _stateSub;
  StreamSubscription<bool>? _playingSub;

  @override
  QuranPlayback build() {
    final player = ref.read(audioServiceProvider).player;
    // Ayet bittiğinde sıradaki ayete geç (yoksa oynatmayı durdur).
    _stateSub = player.processingStateStream.listen((st) {
      if (st == ProcessingState.completed) _onComplete();
    });
    // Gerçek oynatıcı durumunu (oynuyor/duraklatıldı) yansıt.
    _playingSub = player.playingStream.listen((p) {
      if (state.active && p != state.playing) {
        state = state.copyWith(playing: p);
      }
    });
    ref.onDispose(() {
      _stateSub?.cancel();
      _playingSub?.cancel();
    });
    return const QuranPlayback();
  }

  /// [ayahNumbers] sırasındaki [index] konumundan tilaveti başlatır.
  Future<void> playAt(
    int surahNumber,
    String surahName,
    List<int> ayahNumbers,
    int index,
  ) async {
    if (index < 0 || index >= ayahNumbers.length) return;
    state = QuranPlayback(
      surahNumber: surahNumber,
      surahName: surahName,
      ayahNumbers: ayahNumbers,
      index: index,
      playing: true,
    );
    await _play(surahNumber, surahName, ayahNumbers[index]);
  }

  Future<void> _play(int surahNumber, String surahName, int ayah) =>
      _audio.playUrl(
        ayahAudioUrl(surahNumber, ayah),
        title: AudioService.mediaTitleFor(surahName, ayah),
      );

  /// Oynat/duraklat — aynı ayette kaldığı yerden devam eder.
  Future<void> toggle() async {
    if (!state.active) return;
    if (state.playing) {
      await _audio.pause();
    } else {
      await _audio.player.play();
    }
  }

  Future<void> next() => _jump(state.index + 1);
  Future<void> previous() => _jump(state.index - 1);

  Future<void> _jump(int i) async {
    if (!state.active || i < 0 || i >= state.ayahNumbers.length) return;
    state = state.copyWith(index: i, playing: true);
    await _play(state.surahNumber!, state.surahName, state.ayahNumbers[i]);
  }

  void _onComplete() {
    if (state.hasNext) {
      _jump(state.index + 1);
    } else if (state.active) {
      state = state.copyWith(playing: false);
    }
  }

  Future<void> stop() async {
    await _audio.stop();
    state = const QuranPlayback();
  }
}

final quranPlayerProvider =
    NotifierProvider<QuranPlayerController, QuranPlayback>(
      QuranPlayerController.new,
    );

class QuranScreen extends ConsumerStatefulWidget {
  const QuranScreen({super.key});
  @override
  ConsumerState<QuranScreen> createState() => _QuranScreenState();
}

/// Sure listesi filtre seçenekleri.
enum _SurahFilter { all, favorites }

class _QuranScreenState extends ConsumerState<QuranScreen> {
  String _query = '';
  _SurahFilter _filter = _SurahFilter.all;

  /// Bir kez kurulur: eskiden her build'de (aramada her tuşta) yeni drift
  /// stream'ine yeniden abone olunuyordu.
  late final Stream<List<int>> _favoriteIds = ref
      .read(favoritesServiceProvider)
      .watchFavoriteIds();

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(surahsProvider);
    final favoriteIds = _favoriteIds;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppHeader(
              title: 'Kur\'an Okuma',
              ornament: true,
              illustration: true,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: TextField(
                onChanged: (v) => setState(() => _query = trSearchKey(v)),
                style: AppTypography.body(size: 16, color: AppColors.cream),
                decoration: const InputDecoration(
                  hintText: 'Sure ara...',
                  prefixIcon: Padding(
                    padding: EdgeInsets.only(left: 16, right: 10),
                    child: Icon(PhosphorIconsRegular.magnifyingGlass, size: 20),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: SegmentedButton<_SurahFilter>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: _SurahFilter.all,
                    label: const Text('Tüm Sureler'),
                    icon: Icon(
                      _filter == _SurahFilter.all
                          ? PhosphorIconsBold.check
                          : PhosphorIconsRegular.bookOpen,
                    ),
                  ),
                  ButtonSegment(
                    value: _SurahFilter.favorites,
                    label: const Text('Favoriler'),
                    icon: Icon(
                      _filter == _SurahFilter.favorites
                          ? PhosphorIconsBold.check
                          : PhosphorIconsRegular.star,
                    ),
                  ),
                ],
                selected: {_filter},
                onSelectionChanged: (s) => setState(() => _filter = s.first),
              ),
            ),
            Expanded(
              child: async.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => EmptyState(
                  icon: PhosphorIconsRegular.warningCircle,
                  message: '$e',
                ),
                data: (surahs) {
                  return StreamBuilder<List<int>>(
                    stream: favoriteIds,
                    initialData: const [],
                    builder: (context, snapshot) {
                      final favIds = snapshot.data ?? [];
                      var list = _query.isEmpty
                          ? surahs
                          : surahs
                                .where(
                                  (s) =>
                                      trSearchKey(s.nameTr).contains(_query) ||
                                      s.number.toString() == _query,
                                )
                                .toList();
                      if (_filter == _SurahFilter.favorites) {
                        list = list
                            .where((s) => favIds.contains(s.number))
                            .toList();
                      }
                      if (list.isEmpty && _filter == _SurahFilter.favorites) {
                        return const EmptyState(
                          icon: PhosphorIconsRegular.star,
                          message:
                              'Henüz favori sure eklemediniz.\nSure listesinde yıldız simgesine dokunun.',
                        );
                      }
                      return ListView.builder(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                        itemCount: list.length,
                        itemBuilder: (context, i) {
                          final s = list[i];
                          final isFav = favIds.contains(s.number);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: AppCard(
                              padding: const EdgeInsets.fromLTRB(16, 16, 6, 16),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => SurahReaderScreen(surah: s),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    alignment: Alignment.center,
                                    decoration: const BoxDecoration(
                                      color: AppColors.goldFaint,
                                      borderRadius: AppRadii.smAll,
                                    ),
                                    child: Text(
                                      '${s.number}',
                                      style: AppTypography.display(
                                        size: 20,
                                        color: AppColors.goldInk,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    width: 1,
                                    height: 38,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    color: AppColors.line,
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          s.nameTr,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.display(
                                            size: 21,
                                            color: AppColors.cream,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${s.meaning} · ${s.ayahCount} ayet · ${s.revelation}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.body(
                                            size: 12.5,
                                            color: AppColors.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Directionality(
                                    textDirection: TextDirection.rtl,
                                    child: Text(
                                      s.nameArabic,
                                      style: arabicStyle(
                                        size: 24,
                                        color: AppColors.goldInk,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  IconButton(
                                    icon: Icon(
                                      isFav
                                          ? PhosphorIconsFill.star
                                          : PhosphorIconsRegular.star,
                                      color: isFav
                                          ? AppColors.goldInk
                                          : AppColors.cream2,
                                    ),
                                    tooltip: isFav
                                        ? 'Favorilerden çıkar'
                                        : 'Favorilere ekle',
                                    onPressed: () => ref
                                        .read(favoritesServiceProvider)
                                        .toggleFavorite(s.number),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SurahReaderScreen extends ConsumerStatefulWidget {
  const SurahReaderScreen({super.key, required this.surah, this.initialAyah});
  final Surah surah;

  /// Ayet Bulucu "Okuyucuda Aç" ile gelindiğinde bu ayete kaydırılır + vurgulanır.
  final int? initialAyah;

  @override
  ConsumerState<SurahReaderScreen> createState() => _SurahReaderScreenState();
}

class _SurahReaderScreenState extends ConsumerState<SurahReaderScreen> {
  bool _sepia = false;
  final _stopwatch = Stopwatch();

  // "Okuyucuda Aç" hedef ayeti: kaydırma anahtarı + tek seferlik kaydırma + vurgu.
  final _targetKey = GlobalKey();
  bool _didScroll = false;
  bool _highlight = false;
  final _scroll = ScrollController();

  /// Okunan oran (0..1). dispose anında liste artık bağlı olmadığı için
  /// kaydırma sırasında güncel tutulur.
  double _readFraction = 0;

  // `dispose()` içinde `ref` KULLANILAMAZ: Riverpod, widget unmount edilirken
  // BuildContext'e dayanan `ref`i reddeder (StateError). Eskiden `dispose`
  // servisleri oradan okuyordu; atılan hata `dispose`u YARIDA kesiyordu, yani
  // okuma istatistiği hiç kaydedilmiyor ve altındaki `stop()` hiç çalışmıyordu
  // (ekrandan çıkınca tilavet arka planda çalmaya devam ediyordu). Servisleri
  // `ref`in güvenli olduğu initState'te yakala.
  late final StatsService _stats;
  late final LastReadingNotifier _lastReading;

  @override
  void initState() {
    super.initState();
    _stats = ref.read(statsServiceProvider);
    _lastReading = ref.read(lastReadingProvider.notifier);
    _scroll.addListener(() {
      final max = _scroll.position.maxScrollExtent;
      if (max > 0) _readFraction = (_scroll.offset / max).clamp(0.0, 1.0);
    });
    _stopwatch.start();
  }

  /// Veri yüklendikten sonra hedef ayete bir kez kaydır + kısa vurgu.
  /// [index]: hedefin ayet listesindeki sırası, [total]: ayet sayısı.
  void _scrollToInitial(int index, int total) {
    if (_didScroll || widget.initialAyah == null || index < 0) return;
    _didScroll =
        true; // tek seferlik: sonraki build'ler zinciri yeniden başlatmasın
    _scrollToTarget(index / total, 0);
  }

  void _scrollToTarget(double fraction, int attempt) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _targetKey.currentContext;
      if (ctx == null) {
        // `ListView(children:)` tembel: ekran dışındaki hedef ayet henüz KURULMADI.
        // Tahmini ofsete atla, sonraki karede (hedef kurulunca) tekrar dene.
        // ponytail: 3 deneme tavanı; uzun/değişken yükseklikli surelerde tahmin
        // sapabilir, o zaman ListView.builder + indeksli kaydırma gerekir.
        if (attempt >= 3) return;
        if (_scroll.hasClients) {
          _scroll.jumpTo(fraction * _scroll.position.maxScrollExtent);
        }
        _scrollToTarget(fraction, attempt + 1);
        WidgetsBinding.instance.scheduleFrame();
        return;
      }
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        alignment: 0.12,
      );
      setState(() => _highlight = true);
      Future.delayed(const Duration(milliseconds: 1900), () {
        if (mounted) setState(() => _highlight = false);
      });
    });
  }

  @override
  void dispose() {
    // Ana sayfa "Kaldığın Yerden Devam Et" için konum kaydı.
    // ponytail: ayet, kaydırma oranından tahmin edilir (ayet yükseklikleri
    // eşit değil); kesin ayet gerekirse görünür ilk ayeti izle.
    final f = _readFraction;
    final reading = LastReading(
      surah: widget.surah.number,
      surahName: widget.surah.nameTr,
      ayah: (f * (widget.surah.ayahCount - 1)).round() + 1,
      progress: f,
    );
    // dispose sırasında provider değiştirmek Riverpod'da yasak → bir sonraki tura.
    Future.microtask(() => _lastReading.save(reading));
    _scroll.dispose();
    _stopwatch.stop();
    _stats.recordReading(
      surahId: widget.surah.number,
      ayahCount: widget.surah.ayahCount,
      durationSeconds: _stopwatch.elapsed.inSeconds,
    );
    // Eskiden burada `_player.stop()` vardı: ekrandan çıkınca tilavet susuyordu.
    // Artık ses ARKA PLANDA da sürüyor ve kullanıcı onu bildirim/kilit ekranı
    // medya çubuğundan durdurabiliyor — yani "kontrolü olmayan arka plan sesi"
    // gerekçesi ortadan kalktı. Durdurmak, kullanıcının açıkça istediği
    // davranışı (ekranı kapatınca dinlemeye devam) engellerdi.
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.surah;
    final async = ref.watch(surahAyahsProvider(s.number));
    // Sepya zemininin üstündeki HER renk buradan türetilir; global temadan
    // renk okuyan tek bir widget bile kalmamalı (bkz. [_SepiaPalette]).
    final bg = _sepia ? _kSepia.bg : AppColors.emerald950;
    final fg = _sepia ? _kSepia.fg : AppColors.cream;
    final sub = _sepia ? _kSepia.sub : AppColors.muted;
    final ink = _sepia ? _kSepia.ink : AppColors.goldInk;
    final line = _sepia ? _kSepia.line : AppColors.lineSoft;
    final faint = _sepia ? _kSepia.faint : AppColors.goldFaint;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppHeader(
              title: s.nameTr,
              foreground: fg,
              iconColor: ink,
              trailing: IconButton(
                tooltip: _sepia ? 'Normal mod' : 'Sepya modu',
                icon: Icon(
                  _sepia ? PhosphorIconsRegular.moon : PhosphorIconsRegular.sun,
                  color: ink,
                ),
                onPressed: () => setState(() => _sepia = !_sepia),
              ),
            ),
            Expanded(
              child: async.when(
                loading: () =>
                    Center(child: CircularProgressIndicator(color: ink)),
                error: (e, _) => EmptyState(
                  icon: PhosphorIconsRegular.warningCircle,
                  message: '$e',
                  color: sub,
                  iconColor: faint,
                ),
                data: (ayahs) {
                  if (ayahs.isEmpty) {
                    return EmptyState(
                      icon: PhosphorIconsRegular.bookOpen,
                      message:
                          '${s.nameTr} suresinin metni bu sürümde henüz paketlenmedi.\nKısa ve meşhur sureler okunmaya hazır.',
                      color: sub,
                      iconColor: faint,
                    );
                  }
                  final ayahNumbers = [for (final a in ayahs) a.numberInSurah];
                  _scrollToInitial(
                    ayahs.indexWhere(
                      (a) => a.numberInSurah == widget.initialAyah,
                    ),
                    ayahs.length,
                  ); // veri hazır → hedef ayete kaydır
                  return ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    children: [
                      if (s.number != 9)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 18),
                          child: Directionality(
                            textDirection: TextDirection.rtl,
                            child: Text(
                              'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
                              textAlign: TextAlign.center,
                              style: arabicStyle(size: 24, color: ink),
                            ),
                          ),
                        ),
                      for (var i = 0; i < ayahs.length; i++)
                        Builder(
                          builder: (_) {
                            final isTarget =
                                ayahs[i].numberInSurah == widget.initialAyah;
                            final tile = _AyahTile(
                              surah: s,
                              ayah: ayahs[i],
                              index: i,
                              ayahNumbers: ayahNumbers,
                              fg: fg,
                              ink: ink,
                              faint: faint,
                              line: line,
                            );
                            if (!isTarget) return tile;
                            // Hedef ayet: kaydırma anahtarı + solup giden vurgu.
                            // Sabit `gold` burada işe yaramaz: sepya zemininde de,
                            // açık temada da fark edilmeyecek kadar soluk kalıyor.
                            return AnimatedContainer(
                              key: _targetKey,
                              duration: AppDurations.slow,
                              curve: Curves.easeOut,
                              decoration: BoxDecoration(
                                color: _highlight
                                    ? ink.withValues(alpha: 0.14)
                                    : Colors.transparent,
                                borderRadius: AppRadii.mdAll,
                              ),
                              child: tile,
                            );
                          },
                        ),
                    ],
                  );
                },
              ),
            ),
            _TilawahBar(surahNumber: s.number, sepia: _sepia),
          ],
        ),
      ),
    );
  }
}

/// Tilavet media bar'ı — yalnızca bu sure çalarken görünür. Geri / oynat-duraklat
/// / ileri kontrolleri + ilerleme çubuğu + "Ayet X / N" göstergesi.
class _TilawahBar extends ConsumerWidget {
  const _TilawahBar({required this.surahNumber, required this.sepia});
  final int surahNumber;
  final bool sepia;

  static String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pb = ref.watch(quranPlayerProvider);
    // Sadece bu sureye ait aktif tilavette barı göster.
    if (!pb.active || pb.surahNumber != surahNumber) {
      return const SizedBox.shrink();
    }

    final ctrl = ref.read(quranPlayerProvider.notifier);
    final player = ref.read(audioServiceProvider).player;
    // Bar da sepya zemininin üstünde duruyor — tek bir rengi bile global
    // temadan okuyamaz (bkz. [_SepiaPalette]).
    final barBg = sepia ? _kSepia.barBg : AppColors.emerald900;
    final fg = sepia ? _kSepia.fg : AppColors.cream;
    final sub = sepia ? _kSepia.sub : AppColors.muted;
    final ink = sepia ? _kSepia.ink : AppColors.goldInk;
    final line = sepia ? _kSepia.line : AppColors.lineSoft;
    // Slider'ın dolu kısmı: marka altını açık sepya barda 1.5:1'de kaybolur.
    final track = sepia ? _kSepia.ink : AppColors.gold;

    return Container(
      decoration: BoxDecoration(
        color: barBg,
        border: Border(top: BorderSide(color: line)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // İlerleme çubuğu — gerçek oynatıcı konumundan beslenir.
          StreamBuilder<Duration?>(
            stream: player.durationStream,
            builder: (context, durSnap) {
              final dur = durSnap.data ?? Duration.zero;
              return StreamBuilder<Duration>(
                stream: player.positionStream,
                builder: (context, posSnap) {
                  var pos = posSnap.data ?? Duration.zero;
                  if (pos > dur) pos = dur;
                  final maxMs = dur.inMilliseconds.toDouble();
                  return Column(
                    children: [
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2.5,
                          activeTrackColor: track,
                          inactiveTrackColor: line,
                          thumbColor: track,
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 14,
                          ),
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                        ),
                        child: Slider(
                          value: maxMs <= 0
                              ? 0
                              : pos.inMilliseconds
                                    .clamp(0, dur.inMilliseconds)
                                    .toDouble(),
                          max: maxMs <= 0 ? 1 : maxMs,
                          onChanged: maxMs <= 0
                              ? null
                              : (v) => player.seek(
                                  Duration(milliseconds: v.round()),
                                ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _fmt(pos),
                              style: AppTypography.body(size: 11, color: sub),
                            ),
                            Text(
                              _fmt(dur),
                              style: AppTypography.body(size: 11, color: sub),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
          Row(
            children: [
              SizedBox(
                width: 72,
                child: Text(
                  'Ayet ${pb.currentAyah}/${pb.total}',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.fade,
                  style: AppTypography.body(size: 12, color: fg),
                ),
              ),
              const Spacer(),
              IconButton(
                iconSize: 26,
                tooltip: 'Önceki ayet',
                icon: Icon(
                  PhosphorIconsFill.skipBack,
                  color: pb.hasPrev ? ink : sub,
                ),
                onPressed: pb.hasPrev ? ctrl.previous : null,
              ),
              IconButton(
                iconSize: 40,
                tooltip: pb.playing ? 'Duraklat' : 'Oynat',
                icon: Icon(
                  pb.playing
                      ? PhosphorIconsFill.pauseCircle
                      : PhosphorIconsFill.playCircle,
                  color: ink,
                ),
                onPressed: ctrl.toggle,
              ),
              IconButton(
                iconSize: 26,
                tooltip: 'Sonraki ayet',
                icon: Icon(
                  PhosphorIconsFill.skipForward,
                  color: pb.hasNext ? ink : sub,
                ),
                onPressed: pb.hasNext ? ctrl.next : null,
              ),
              const Spacer(),
              SizedBox(
                width: 72,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    iconSize: 22,
                    tooltip: 'Kapat',
                    icon: Icon(PhosphorIconsRegular.x, color: sub),
                    onPressed: ctrl.stop,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AyahTile extends ConsumerWidget {
  const _AyahTile({
    required this.surah,
    required this.ayah,
    required this.index,
    required this.ayahNumbers,
    required this.fg,
    required this.ink,
    required this.faint,
    required this.line,
  });
  final Surah surah;
  final Ayah ayah;
  final int index;
  final List<int> ayahNumbers;

  /// Meal metni. Sepyada [_SepiaPalette.fg], normalde `AppColors.cream`.
  final Color fg;

  /// Arapça metin + eylem ikonları. Sepyada [_SepiaPalette.ink], normalde
  /// `AppColors.goldInk`. Tile sepya zemininin üstünde durduğu için bu
  /// renkleri global temadan KENDİ okuyamaz.
  final Color ink;

  /// Ayet no rozetinin zemini — [ink]'in düşük alfası.
  final Color faint;

  /// Ayetleri ayıran hairline.
  final Color line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pb = ref.watch(quranPlayerProvider);
    final isCurrent = pb.isCurrent(surah.number, ayah.numberInSurah);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  // `ink` = normalde marka yeşili, sepyada kahve mürekkep → rozet
                  // sepya sayfada yeşil halka gibi sırıtmaz. Beyaz rakam her iki
                  // `ink` üstünde ≥6:1.
                  color: isCurrent ? ink : faint,
                  shape: BoxShape.circle,
                  border: Border.all(color: ink),
                ),
                child: Text(
                  '${ayah.numberInSurah}',
                  style: AppTypography.body(
                    size: 12,
                    weight: FontWeight.w700,
                    color: isCurrent ? Colors.white : ink,
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: isCurrent && pb.playing ? 'Duraklat' : 'Ayeti dinle',
                icon: Icon(
                  isCurrent && pb.playing
                      ? PhosphorIconsRegular.pauseCircle
                      : PhosphorIconsRegular.playCircle,
                  color: ink,
                ),
                onPressed: () => isCurrent
                    ? ref.read(quranPlayerProvider.notifier).toggle()
                    : ref
                          .read(quranPlayerProvider.notifier)
                          .playAt(
                            surah.number,
                            surah.nameTr,
                            ayahNumbers,
                            index,
                          ),
              ),
              Consumer(
                builder: (context, ref, _) {
                  final tts = ref.watch(ttsServiceProvider);
                  return IconButton(
                    icon: Icon(
                      tts.isSpeaking
                          ? PhosphorIconsRegular.stopCircle
                          : PhosphorIconsRegular.speakerHigh,
                      // `colorScheme.primary` = sabit `gold`; sepya zemininde
                      // 1.66:1 kalıyordu. Satırdaki diğer ikonlarla aynı ton.
                      color: ink,
                    ),
                    tooltip: tts.isSpeaking ? 'Durdur' : 'Sesli Dinle',
                    onPressed: () {
                      if (tts.isSpeaking) {
                        tts.stop();
                      } else {
                        tts.speak(ayah.meal);
                      }
                    },
                  );
                },
              ),
              IconButton(
                tooltip: 'Koleksiyona kaydet',
                icon: Icon(PhosphorIconsRegular.bookmarkSimple, color: ink),
                onPressed: () async {
                  await ref
                      .read(collectionsRepositoryProvider)
                      .add(
                        reference: '${surah.nameTr}, ${ayah.numberInSurah}',
                        arabic: ayah.arabic,
                        meal: ayah.meal,
                      );
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Koleksiyona kaydedildi.')),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Directionality(
            textDirection: TextDirection.rtl,
            child: Text(
              ayah.arabic,
              textAlign: TextAlign.right,
              style: arabicStyle(size: 28, color: ink),
            ),
          ),
          const SizedBox(height: 12),
          Text(ayah.meal, style: AppTypography.body(size: 16, color: fg)),
          AyahNote(
            surah: surah.number,
            ayah: ayah.numberInSurah,
            fg: fg,
            ink: ink,
          ),
          const SizedBox(height: 12),
          Divider(color: line),
        ],
      ),
    );
  }
}
