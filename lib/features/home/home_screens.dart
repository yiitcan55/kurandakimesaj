import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../ui/core/app_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_config.dart';
import '../../app/feature_catalog.dart';
import '../../app/router.dart' show passwordRecoveryPending;
import '../../data/backend_repositories.dart';
import '../../data/repositories.dart';
import '../../domain/models.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../../ui/core/widgets.dart';
import '../community/community_screens.dart' show CreatePostSheet;
import '../daily_ayah/daily_ayah_screen.dart';
import '../dhikr/dhikr_screens.dart';
import '../prayer/prayer_screen.dart';
import '../quran/quran_screens.dart' show SurahReaderScreen, surahsProvider;
import 'continue_state.dart';
import '../../domain/turkish_text.dart';

/// 5 slotlu alt menü: Ana Sayfa · Reels · (+) Oluştur · Mesajlar · Profil.
/// StatefulShellRoute.indexedStack ile her sekme kendi yığınını korur.
class HomeShell extends StatelessWidget {
  const HomeShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _onTap(int branch) => navigationShell.goBranch(
    branch,
    initialLocation: branch == navigationShell.currentIndex,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Reels tam ekran akar: video yuvarlak köşeli barın ARKASINA uzanır.
      // Yalnız Reels'te — diğer sekmelerin listeleri barın altında kalmasın.
      extendBody: navigationShell.currentIndex == 1,
      body: navigationShell,
      bottomNavigationBar: BottomBar(
        currentIndex: navigationShell.currentIndex,
        onTap: _onTap,
        onCreate: () => showCreateSheet(context),
      ),
    );
  }
}

/// Yükseklik kilidi testten doğrulanabilsin diye public (bkz.
/// `test/bottom_bar_height_test.dart`).
@visibleForTesting
class BottomBar extends StatelessWidget {
  const BottomBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.onCreate,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    // Premium panel: üst köşeler yuvarlak + yukarı gölge. Reels'te video bu
    // köşelerin arkasından görünür (HomeShell.extendBody).
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.emerald900,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 20,
            offset: Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        // minHeight (sabit height değil): büyük yazı tipinde etiket iki satıra
        // kaydığında bar da büyür, metin kırpılmaz (WCAG 1.4.4).
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                _item(
                  0,
                  PhosphorIconsRegular.house,
                  PhosphorIconsFill.house,
                  'Ana Sayfa',
                ),
                _item(
                  1,
                  PhosphorIconsRegular.filmSlate,
                  PhosphorIconsFill.filmSlate,
                  'Reels',
                ),
                _fab(),
                _item(
                  2,
                  PhosphorIconsRegular.envelopeSimple,
                  PhosphorIconsFill.envelopeSimple,
                  'Mesajlar',
                ),
                _item(
                  3,
                  PhosphorIconsRegular.user,
                  PhosphorIconsFill.user,
                  'Profil',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _item(int branch, IconData icon, IconData activeIcon, String label) {
    final active = currentIndex == branch;
    final color = active ? AppColors.leaf : AppColors.cream2;
    return Expanded(
      child: Semantics(
        selected: active,
        button: true,
        child: InkWell(
          onTap: () => onTap(branch),
          borderRadius: BorderRadius.circular(16),
          child: Column(
            // Bar yüksekliği serbest → Column kendi içeriğine göre sarmalı.
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                scale: active ? 1.05 : 1.0,
                duration: AppDurations.normal,
                curve: AppDurations.spring,
                child: Icon(active ? activeIcon : icon, size: 24, color: color),
              ),
              const SizedBox(height: 3),
              AnimatedDefaultTextStyle(
                duration: AppDurations.fast,
                curve: AppDurations.easeOut,
                style: AppTypography.body(
                  size: 11,
                  weight: active ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
                child: Text(label, textAlign: TextAlign.center),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fab() {
    return Expanded(
      // heightFactor: 1 ŞART. `Center` (Align) heightFactor verilmezse gelen
      // maxHeight kadar BÜYÜR. Bar `SizedBox(height: 64)` iken maxHeight 64'tü,
      // sorun görünmüyordu; `ConstrainedBox(minHeight: 64)`e geçince maxHeight
      // Scaffold'un bottomNavigationBar yuvasından gelen EKRAN YÜKSEKLİĞİ oldu →
      // bar tüm ekranı kapladı, içerik dikeyde ortalandı, gövdeye sıfır yer
      // kaldı (1.0.1 build 3'te ana ekran tamamen boş göründü).
      child: Center(
        heightFactor: 1,
        child:
            Semantics(
              button: true,
              label: 'Oluştur',
              child: GestureDetector(
                onTap: onCreate,
                child: Container(
                  // Minimal: 46 px (eski 56 + parlak hale iri duruyordu).
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    gradient: AppColors.leafGradient,
                    borderRadius: BorderRadius.circular(15),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x332E7A17),
                        blurRadius: 10,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Icon(
                    PhosphorIconsBold.plus,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
            ).animate().scale(
              duration: AppDurations.normal,
              curve: AppDurations.spring,
            ),
      ),
    );
  }
}

/// Oluştur sheet — Ayet Bul · Video Edit · Paylaşım (FAB'den açılır).
/// Üç öğe; ayrı bir "AI" öğesi yoktur (AI, Ayet Bul'un içindedir).
Future<void> showCreateSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // Kaydırılabilir: 5 kart kısa ekran / büyük yazıda taşıyordu.
    builder: (ctx) => SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, sheetBottomPadding(ctx, 32)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Oluştur', style: AppTypography.display(size: 26)),
            const SizedBox(height: 4),
            Text(
              'Ayetten içerik üret ve paylaş.',
              style: AppTypography.body(size: 14, color: AppColors.muted),
            ),
            const SizedBox(height: 18),
            // Reels'teki ayrı FAB kaldırıldı (premium tasarım): reel paylaşımı
            // artık buradan. Oturum yoksa giriş ekranına yönlendirir.
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                key: const Key('create_reel_item'),
                onTap: () {
                  final signedIn = ProviderScope.containerOf(
                    ctx,
                    listen: false,
                  ).read(isSignedInProvider);
                  Navigator.of(ctx).pop();
                  if (!signedIn) {
                    context.push('/auth');
                    return;
                  }
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => const CreatePostSheet(),
                  );
                },
                child: _createRow(
                  PhosphorIconsRegular.monitorPlay,
                  'Reel Paylaş',
                  'Videonu Reels akışına gönder',
                ),
              ),
            ),
            _createItem(
              ctx,
              PhosphorIconsRegular.scan,
              'Meal ve Tefsir Bul',
              'Videodan veya görselden ayeti bul',
              '/ayah-finder',
            ),
            _createItem(
              ctx,
              PhosphorIconsRegular.filmSlate,
              'Video Edit',
              'Ayet kartı · video',
              '/studio',
            ),
            _createItem(
              ctx,
              PhosphorIconsRegular.shareNetwork,
              'Paylaşım',
              'Günün ayetini paylaş',
              '/daily-ayah',
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _createItem(
  BuildContext ctx,
  IconData icon,
  String title,
  String sub,
  String route,
) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: AppCard(
      onTap: () {
        Navigator.of(ctx).pop();
        ctx.push(route);
      },
      child: _createRow(icon, title, sub),
    ),
  );
}

Widget _createRow(IconData icon, String title, String sub) {
  return Row(
    children: [
      Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: AppColors.goldFaint,
          borderRadius: AppRadii.smAll,
        ),
        child: Icon(icon, color: AppColors.goldInk),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: AppTypography.body(
                size: 16,
                weight: FontWeight.w600,
                color: AppColors.cream,
              ),
            ),
            Text(
              sub,
              style: AppTypography.body(size: 13, color: AppColors.muted),
            ),
          ],
        ),
      ),
      Icon(PhosphorIconsRegular.caretRight, color: AppColors.muted),
    ],
  );
}

/// Ana Sayfa — sade, beş blok (kullanıcı mockup'ı, 2026-11-19):
/// başlık + selamlama, vakit hapı, **Kaldığın Yerden Devam Et** (kullanıcının
/// gerçekten açtığı özellikler), **Günün Ayeti** afişi, **Manevi Alanlar**
/// (4 temel + Diğer) ve Reels'ten rastgele bir **topluluk paylaşımı**.
/// Ana sayfa özellik listesi DEĞİLDİR — geri kalan her şey "Diğer" →
/// Tüm Özellikler'de.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Veri hazır oldukça telefon ana ekran widget'larını besle.
    _syncHomeWidgets(ref);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const _HomeHeader(),
            const SizedBox(height: 18),
            const _Greeting(),
            const SizedBox(height: 16),
            const _PrayerPill(),
            const SizedBox(height: 24),
            _SectionHead(
              icon: PhosphorIconsRegular.stack,
              title: 'Kaldığın Yerden Devam Et',
              action: 'Tümüne Git',
              onAction: () => context.push('/features'),
            ),
            const SizedBox(height: 10),
            const _ContinueRow(),
            const SizedBox(height: 22),
            const _DailyAyahBanner(),
            const SizedBox(height: 24),
            _SectionHead(
              icon: PhosphorIconsRegular.squaresFour,
              title: 'Manevi Alanlar',
              action: 'Tümünü Gör',
              onAction: () => context.push('/features'),
            ),
            const SizedBox(height: 10),
            const _SpiritualAreas(),
            const SizedBox(height: 24),
            _SectionHead(
              icon: PhosphorIconsRegular.usersThree,
              title: 'Topluluktan Paylaşımlar',
              action: 'Keşfet',
              onAction: () => context.go('/feed'),
            ),
            const SizedBox(height: 10),
            const _CommunityPreview(),
          ],
        ).animate().fadeIn(duration: AppDurations.normal),
      ),
    );
  }
}

/// Uygulama adı + sağ üstte soluk cami silüeti (CC0, bkz. assets/CREDITS.md).
class _HomeHeader extends StatelessWidget {
  const _HomeHeader();

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          right: 30,
          top: -6,
          child: IgnorePointer(
            child: ExcludeSemantics(
              // Alt kenar zemine erir; silüet kesik görünmez.
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white, Colors.transparent],
                  stops: [0.5, 1],
                ).createShader(r),
                child: SvgPicture.asset(
                  'assets/illustrations/mosque_skyline.svg',
                  width: 190,
                  colorFilter: ColorFilter.mode(
                    AppColors.gold.withValues(alpha: 0.13),
                    BlendMode.srcIn,
                  ),
                ),
              ),
            ),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 18),
                  Text(
                    "Kur'an'da ki Mesaj",
                    style: AppTypography.display(size: 32),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Günün güzelliklerini birlikte keşfedelim.',
                    style: AppTypography.body(
                      size: 13.5,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: IconButton(
                tooltip: 'Özellik ara',
                onPressed: () => context.push('/features'),
                icon: Icon(
                  PhosphorIconsRegular.magnifyingGlass,
                  size: 24,
                  color: AppColors.cream,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Greeting extends StatelessWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      'Selamünaleyküm',
                      style: AppTypography.display(size: 26),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    PhosphorIconsRegular.leaf,
                    size: 20,
                    color: AppColors.gold,
                  ),
                ],
              ),
              Text(
                'Hayırlı günler dileriz.',
                style: AppTypography.body(size: 13.5, color: AppColors.muted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              DateFormat('d MMMM yyyy', 'tr').format(now),
              style: AppTypography.body(size: 13.5, color: AppColors.cream2),
            ),
            Text(
              DateFormat('EEEE', 'tr').format(now),
              style: AppTypography.body(size: 13.5, color: AppColors.muted),
            ),
          ],
        ),
      ],
    );
  }
}

/// Sıradaki vakit + kalan süre hapı → Namaz Vakitleri.
class _PrayerPill extends ConsumerStatefulWidget {
  const _PrayerPill();
  @override
  ConsumerState<_PrayerPill> createState() => _PrayerPillState();
}

class _PrayerPillState extends ConsumerState<_PrayerPill> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Dakika çözünürlüğü yeter; saniyelik yeniden çizim gereksiz.
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final next = ref.watch(prayerControllerProvider).value?.nextAfter(now);
    final strong = AppTypography.body(
      size: 15,
      weight: FontWeight.w700,
      color: AppColors.goldInk,
    ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final plain = AppTypography.body(size: 14.5, color: AppColors.cream);

    final List<Widget> content;
    if (next == null) {
      content = [Text('Namaz vakitleri', style: plain)];
    } else {
      final r = next.time.difference(now);
      final left = r.inHours > 0
          ? '${r.inHours} sa ${r.inMinutes % 60} dk'
          : '${r.inMinutes % 60} dk';
      content = [
        Text.rich(
          TextSpan(
            text: '${next.name}: ',
            children: [
              TextSpan(
                text: DateFormat('HH:mm').format(next.time),
                style: strong,
              ),
            ],
          ),
          style: plain,
        ),
        Container(
          width: 1,
          height: 20,
          margin: const EdgeInsets.symmetric(horizontal: 14),
          color: AppColors.line,
        ),
        Icon(PhosphorIconsRegular.clock, size: 18, color: AppColors.goldInk),
        const SizedBox(width: 6),
        Text.rich(
          TextSpan(
            text: 'Kalan süre: ',
            children: [TextSpan(text: left, style: strong)],
          ),
          style: plain,
        ),
      ];
    }

    return Material(
      color: AppColors.goldFaint,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.push('/prayer'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(
                  PhosphorIconsRegular.moonStars,
                  size: 22,
                  color: AppColors.gold,
                ),
                const SizedBox(width: 10),
                // Büyük yazı ölçeğinde satır kırılmaz, orantılı küçülür.
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(children: content),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  PhosphorIconsRegular.caretRight,
                  size: 18,
                  color: AppColors.cream2,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bölüm başlığı: ikon + serif başlık + sağda küçük metin bağlantısı.
class _SectionHead extends StatelessWidget {
  const _SectionHead({
    required this.icon,
    required this.title,
    required this.action,
    required this.onAction,
  });
  final IconData icon;
  final String title;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 21, color: AppColors.gold),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.display(size: 21),
          ),
        ),
        TextButton(
          onPressed: onAction,
          style: TextButton.styleFrom(
            foregroundColor: AppColors.cream2,
            minimumSize: const Size(44, 44),
            padding: const EdgeInsets.only(left: 8),
            textStyle: AppTypography.body(size: 13, weight: FontWeight.w500),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(action),
              const SizedBox(width: 2),
              const Icon(PhosphorIconsRegular.caretRight, size: 15),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Kaldığın Yerden Devam Et ────────────────────────────────────────────────

/// Kullanıcının son açtığı özellikler (router kaydeder, bkz. continue_state).
/// Hiç kullanım yoksa Kur'an + Zikir "başla" kartları gösterilir.
class _ContinueRow extends ConsumerWidget {
  const _ContinueRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recents = ref.watch(recentFeaturesProvider);
    final reading = ref.watch(lastReadingProvider);
    final known = {for (final f in kFeatures) f.route: f};
    final routes = <String>[
      if (reading != null && !recents.contains('/quran')) '/quran',
      ...recents.where(known.containsKey),
    ];
    // En az iki kart: eksikse Kur'an + Zikir "başla" kartlarıyla tamamla.
    for (final d in ['/quran', '/dhikr']) {
      if (routes.length < 2 && !routes.contains(d)) routes.add(d);
    }

    final cards = [
      for (final r in routes.take(4))
        if (r == '/quran' && reading != null)
          _QuranContinueCard(reading: reading)
        else if (r == '/dhikr' && recents.contains('/dhikr'))
          const _DhikrContinueCard()
        else
          _ContinueCard(
            leading: _featureGlyph(known[r]!),
            title: known[r]!.title,
            subtitle: known[r]!.description,
            onTap: () => context.push(r),
          ),
    ];

    return LayoutBuilder(
      builder: (context, c) {
        // %62 genişlik: sonraki kart kenardan görünür → kaydırılabilir olduğu belli.
        final w = c.maxWidth * 0.62;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, card) in cards.indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  SizedBox(width: w, child: card),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

Widget _featureGlyph(FeatureDef f) => f.route == '/dhikr'
    ? TasbihIcon(size: 28, color: AppColors.gold)
    : Icon(f.icon, size: 28, color: AppColors.gold);

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
    this.progress,
    this.progressLabel,
  });
  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;
  final double? progress;
  final String? progressLabel;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.body(
                          size: 14,
                          weight: FontWeight.w700,
                          color: AppColors.cream,
                        ),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.body(size: 12, color: AppColors.muted),
                ),
                if (progress != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 5,
                            backgroundColor: AppColors.goldFaint,
                            color: AppColors.gold,
                          ),
                        ),
                      ),
                      if (progressLabel != null) ...[
                        const SizedBox(width: 6),
                        Text(
                          progressLabel!,
                          style: AppTypography.body(
                            size: 11,
                            weight: FontWeight.w600,
                            color: AppColors.cream2,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuranContinueCard extends ConsumerWidget {
  const _QuranContinueCard({required this.reading});
  final LastReading reading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _ContinueCard(
      leading: Icon(
        PhosphorIconsRegular.bookOpen,
        size: 28,
        color: AppColors.gold,
      ),
      title: "Kur'an Okuma",
      subtitle: '${reading.surahName} Suresi · ${reading.ayah}. Ayet',
      trailing: Icon(
        PhosphorIconsFill.playCircle,
        size: 24,
        color: AppColors.gold,
      ),
      progress: reading.progress,
      progressLabel: '%${(reading.progress * 100).round()}',
      onTap: () async {
        final surahs = await ref.read(surahsProvider.future);
        final s = surahs.where((x) => x.number == reading.surah).firstOrNull;
        if (s == null || !context.mounted) return;
        await Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                SurahReaderScreen(surah: s, initialAyah: reading.ayah),
          ),
        );
      },
    );
  }
}

class _DhikrContinueCard extends ConsumerWidget {
  const _DhikrContinueCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(dhikrControllerProvider);
    return _ContinueCard(
      leading: TasbihIcon(size: 28, color: AppColors.gold),
      title: 'Zikir Sayacı',
      subtitle: s.preset.label,
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.goldFaint,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '${s.inCycle} / ${s.preset.target}',
          style: AppTypography.body(
            size: 11,
            weight: FontWeight.w700,
            color: AppColors.goldInk,
          ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ),
      progress: s.inCycle / s.preset.target,
      onTap: () => context.push('/dhikr'),
    );
  }
}

// ── Günün Ayeti ─────────────────────────────────────────────────────────────

/// Fotoğraflı afiş (Unsplash, bkz. assets/CREDITS.md) → Günün Ayeti ekranı.
class _DailyAyahBanner extends ConsumerWidget {
  const _DailyAyahBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(dailyAyahProvider).value;
    final meal = data?.$1.meal;
    final reference = data == null
        ? null
        : '${data.$2?.nameTr ?? 'Sure'} Suresi · ${data.$1.numberInSurah}';
    return Semantics(
      button: true,
      label: 'Günün ayeti',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(
          children: [
            Positioned.fill(
              child: Image.asset(
                'assets/images/daily_ayah.jpg',
                fit: BoxFit.cover,
                alignment: const Alignment(0.7, 0),
              ),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Color(0xF5143A10),
                      Color(0xD91F5E1A),
                      Color(0x1A1F5E1A),
                    ],
                    stops: [0, 0.5, 1],
                  ),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 170),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: FractionallySizedBox(
                  widthFactor: 0.68,
                  alignment: Alignment.centerLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              PhosphorIconsRegular.bookOpen,
                              size: 14,
                              color: AppColors.goldInk,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Günün Ayeti',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.body(
                                  size: 12,
                                  weight: FontWeight.w600,
                                  color: AppColors.goldInk,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        meal == null ? 'Günün ayeti hazırlanıyor…' : '“$meal”',
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.display(
                          size: 20,
                          color: Colors.white,
                        ).copyWith(height: 1.2),
                      ),
                      if (reference != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          reference,
                          style: AppTypography.body(
                            size: 12,
                            color: const Color(0xD9FFFFFF),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(onTap: () => context.push('/daily-ayah')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Manevi Alanlar ──────────────────────────────────────────────────────────

class _SpiritualAreas extends StatelessWidget {
  const _SpiritualAreas();

  static const _items = [
    ('Kur\'an', '/quran', PhosphorIconsRegular.bookOpen),
    ('Zikir', '/dhikr', null),
    ('Kıble', '/qibla', PhosphorIconsRegular.compass),
    ('Camiler', '/mosque', PhosphorIconsRegular.mosque),
    ('Diğer', '/features', PhosphorIconsRegular.squaresFour),
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final (i, (label, route, icon)) in _items.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Material(
              color: AppColors.emerald900,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: AppColors.line, width: 1.2),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => context.push(route),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 4,
                  ),
                  child: Column(
                    children: [
                      if (icon == null)
                        TasbihIcon(size: 26, color: AppColors.gold)
                      else
                        Icon(icon, size: 26, color: AppColors.gold),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          maxLines: 1,
                          style: AppTypography.body(
                            size: 12.5,
                            weight: FontWeight.w600,
                            color: AppColors.cream,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ── Topluluktan Paylaşımlar ─────────────────────────────────────────────────

/// Reels'ten rastgele bir onaylı paylaşım. Akış yenilenince yeniden seçilir.
final _homePostProvider = Provider<FeedPost?>((ref) {
  final posts = ref.watch(cloudReelsProvider).value ?? const <FeedPost>[];
  final approved = posts.where((p) => p.status == 'approved').toList();
  if (approved.isEmpty) return null;
  return approved[Random().nextInt(approved.length)];
});

class _CommunityPreview extends ConsumerWidget {
  const _CommunityPreview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = ref.watch(_homePostProvider);
    if (post == null) {
      return AppCard(
        onTap: () => context.go('/feed'),
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const IconTile(
              icon: PhosphorIconsRegular.filmSlate,
              size: 42,
              iconSize: 21,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Reels'i keşfet",
                    style: AppTypography.body(
                      size: 15,
                      weight: FontWeight.w600,
                      color: AppColors.cream,
                    ),
                  ),
                  Text(
                    'Topluluğun paylaştığı ayetleri izle.',
                    style: AppTypography.body(
                      size: 12.5,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              PhosphorIconsRegular.caretRight,
              size: 18,
              color: AppColors.cream2,
            ),
          ],
        ),
      );
    }

    final text = post.caption.isNotEmpty ? post.caption : post.meal;
    final name = post.authorName.trim();
    final muted = AppTypography.body(size: 12.5, color: AppColors.cream2);
    return AppCard(
      onTap: () => context.go('/feed'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: AppColors.goldFaint,
                child: Text(
                  name.isEmpty ? '?' : trUpper(name.characters.first),
                  style: AppTypography.body(
                    size: 15,
                    weight: FontWeight.w700,
                    color: AppColors.goldInk,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? 'Topluluk' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body(
                        size: 14,
                        weight: FontWeight.w700,
                        color: AppColors.cream,
                      ),
                    ),
                    Text(
                      post.reference,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body(
                        size: 12,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (text.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.body(size: 14, color: AppColors.cream),
            ),
          ],
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              height: 120,
              width: double.infinity,
              child: post.thumbnailUrl == null
                  ? _ArabicPreview(post.arabic)
                  : Image.network(
                      post.thumbnailUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _ArabicPreview(post.arabic),
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                PhosphorIconsRegular.heart,
                size: 19,
                color: AppColors.cream2,
              ),
              const SizedBox(width: 4),
              Text('${post.likeCount}', style: muted),
              const SizedBox(width: 16),
              Icon(
                PhosphorIconsRegular.chatCircle,
                size: 19,
                color: AppColors.cream2,
              ),
              const SizedBox(width: 4),
              Text('${post.commentCount}', style: muted),
              const Spacer(),
              Text(
                "Reels'te izle",
                style: AppTypography.body(
                  size: 12.5,
                  weight: FontWeight.w600,
                  color: AppColors.goldInk,
                ),
              ),
              Icon(
                PhosphorIconsRegular.caretRight,
                size: 15,
                color: AppColors.goldInk,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ArabicPreview extends StatelessWidget {
  const _ArabicPreview(this.arabic);
  final String arabic;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.goldFaint,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Text(
            arabic,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: arabicStyle(size: 20),
          ),
        ),
      ),
    ),
  );
}

/// Namaz + günün ayeti verisi hazır oldukça telefon ana ekran widget'larını
/// günceller. ref.listen değişimde tetikler; ilk karede yüklü değer varsa
/// kaçırmamak için hemen de yazar.
void _syncHomeWidgets(WidgetRef ref) {
  final sync = ref.read(widgetSyncServiceProvider);
  ref.listen(prayerControllerProvider, (_, next) {
    final day = next.value;
    if (day != null) sync.syncPrayer(day);
  });
  ref.listen(dailyAyahProvider, (_, next) {
    final data = next.value;
    if (data != null) sync.syncAyah(data.$1, data.$2);
  });
  final day = ref.read(prayerControllerProvider).value;
  if (day != null) sync.syncPrayer(day);
  final ayah = ref.read(dailyAyahProvider).value;
  if (ayah != null) sync.syncAyah(ayah.$1, ayah.$2);
}

/// Supabase profil verisi — oturum yoksa null döner.
final myProfileProvider = FutureProvider<Map<String, dynamic>?>((ref) async {
  final isSignedIn = ref.watch(isSignedInProvider);
  if (!isSignedIn) return null;
  return ref.read(profileRepositoryProvider).myProfile();
});

/// Profil — istatistik, ayarlar, oturum.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  Future<void> _showEditNameDialog() async {
    final controller = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('İsim Düzenle'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Görünen adınız'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () async {
              final text = controller.text.trim();
              if (text.isNotEmpty) {
                await ref
                    .read(profileRepositoryProvider)
                    .updateDisplayName(text);
                ref.invalidate(myProfileProvider);
              }
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authRepositoryProvider);
    final settings = ref.watch(settingsProvider);
    final profileAsync = ref.watch(myProfileProvider);

    final displayName =
        (profileAsync.value?['display_name'] as String?)?.isNotEmpty == true
        ? profileAsync.value!['display_name'] as String
        : (auth.isSignedIn
              ? (auth.currentUser?.email ?? 'Kullanıcı')
              : 'Misafir');

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Profil', style: AppTypography.display(size: 30)),
            const SizedBox(height: 18),
            AppCard(
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: AppColors.goldFaint,
                    child: Icon(
                      PhosphorIconsRegular.user,
                      color: AppColors.goldInk,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                displayName,
                                style: AppTypography.body(
                                  size: 16,
                                  weight: FontWeight.w600,
                                  color: AppColors.cream,
                                ),
                              ),
                            ),
                            if (auth.isSignedIn) ...[
                              const SizedBox(width: 6),
                              GestureDetector(
                                onTap: _showEditNameDialog,
                                child: Icon(
                                  PhosphorIconsRegular.pencilSimple,
                                  color: AppColors.muted,
                                  size: 18,
                                ),
                              ),
                            ],
                          ],
                        ),
                        Text(
                          'Meal: ${settings.mealOption.label}',
                          style: AppTypography.body(
                            size: 13,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            AppCard(
              onTap: () => context.push('/features'),
              child: Row(
                children: [
                  Icon(
                    PhosphorIconsRegular.squaresFour,
                    color: AppColors.goldInk,
                  ),
                  const SizedBox(width: 14),
                  Text(
                    'Tüm Özellikler',
                    style: AppTypography.body(size: 16, color: AppColors.cream),
                  ),
                  const Spacer(),
                  Icon(PhosphorIconsRegular.caretRight, color: AppColors.muted),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: auth.isSignedIn
                  ? OutlinedButton(
                      onPressed: () => auth.signOut(),
                      child: const Text('Çıkış yap'),
                    )
                  : FilledButton(
                      onPressed: () => context.push('/auth'),
                      child: const Text('Giriş yap / Kayıt ol'),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tüm Özellikler kataloğu — kategorili, `kFeatures`'ın tamamı (26 özellik).
class FeaturesCatalogScreen extends StatefulWidget {
  const FeaturesCatalogScreen({super.key});

  @override
  State<FeaturesCatalogScreen> createState() => _FeaturesCatalogScreenState();
}

class _FeaturesCatalogScreenState extends State<FeaturesCatalogScreen> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    bool match(FeatureDef f) =>
        _q.isEmpty ||
        trSearchKey('${f.title} ${f.description}').contains(trSearchKey(_q));
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppHeader(title: 'Tüm Özellikler'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: TextField(
                onChanged: (v) => setState(() => _q = v.trim()),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Özellik ara',
                  prefixIcon: const Icon(
                    PhosphorIconsRegular.magnifyingGlass,
                    size: 20,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                children: [
                  for (final cat in FeatureCategory.values.where(
                    (c) => kFeatures.any((f) => f.category == c && match(f)),
                  )) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        cat.label,
                        style: AppTypography.display(size: 22),
                      ),
                    ),
                    // 3 sütun ikon-kutu ızgarası (27 tam genişlik kart çok uzundu).
                    // Wrap + LayoutBuilder: sabit en, içerik kadar boy → büyük
                    // yazı ölçeğinde GridView gibi taşmaz.
                    LayoutBuilder(
                      builder: (context, c) {
                        final w = (c.maxWidth - 20) / 3;
                        return Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final (i, f)
                                in kFeatures
                                    .where((f) => f.category == cat && match(f))
                                    .indexed)
                              SizedBox(
                                    width: w,
                                    child: AppCard(
                                      padding: const EdgeInsets.fromLTRB(
                                        8,
                                        14,
                                        8,
                                        12,
                                      ),
                                      onTap: () => context.push(f.route),
                                      child: Column(
                                        children: [
                                          IconTile(
                                            icon: f.icon,
                                            size: 40,
                                            iconSize: 20,
                                          ),
                                          const SizedBox(height: 8),
                                          // Sabit 2 satır: tek/iki satırlık başlıklar kart boylarını
                                          // eşitsizleştiriyordu.
                                          SizedBox(
                                            height:
                                                MediaQuery.textScalerOf(
                                                  context,
                                                ).scale(12.5 * 1.3) *
                                                2,
                                            child: Center(
                                              child: Text(
                                                f.title,
                                                textAlign: TextAlign.center,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: AppTypography.body(
                                                  size: 12.5,
                                                  weight: FontWeight.w600,
                                                  color: AppColors.cream,
                                                ).copyWith(height: 1.3),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                  .animate(delay: ((i < 8 ? i : 8) * 30).ms)
                                  .fadeIn(duration: AppDurations.normal),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 8),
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

/// Google "G" resmi logosu (4 renkli) — asset dosyası gerektirmeden inline
/// SVG olarak render edilir (flutter_svg). Google marka kılavuzuna uygundur.
const String _kGoogleLogoSvg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48">'
    '<path fill="#FFC107" d="M43.611,20.083H42V20H24v8h11.303c-1.649,4.657-6.08,8-11.303,8c-6.627,0-12-5.373-12-12c0-6.627,5.373-12,12-12c3.059,0,5.842,1.154,7.961,3.039l5.657-5.657C34.046,6.053,29.268,4,24,4C12.955,4,4,12.955,4,24c0,11.045,8.955,20,20,20c11.045,0,20-8.955,20-20C44,22.659,43.862,21.35,43.611,20.083z"/>'
    '<path fill="#FF3D00" d="M6.306,14.691l6.571,4.819C14.655,15.108,18.961,12,24,12c3.059,0,5.842,1.154,7.961,3.039l5.657-5.657C34.046,6.053,29.268,4,24,4C16.318,4,9.656,8.337,6.306,14.691z"/>'
    '<path fill="#4CAF50" d="M24,44c5.166,0,9.86-1.977,13.409-5.192l-6.19-5.238C29.211,35.091,26.715,36,24,36c-5.202,0-9.619-3.317-11.283-7.946l-6.522,5.025C9.505,39.556,16.227,44,24,44z"/>'
    '<path fill="#1976D2" d="M43.611,20.083H42V20H24v8h11.303c-0.792,2.237-2.231,4.166-4.087,5.571c0.001-0.001,0.002-0.001,0.003-0.002l6.19,5.238C36.971,39.205,44,34,44,24C44,22.659,43.862,21.35,43.611,20.083z"/>'
    '</svg>';

/// Apple logosu — beyaz, siyah buton zemini üzerinde. Apple marka kılavuzu:
/// logo tek renk (beyaz), metinle aynı optik ağırlıkta, asla deforme edilmez.
const String _kAppleLogoSvg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 384 512">'
    '<path fill="#FFFFFF" d="M318.7 268.7c-.2-36.7 16.4-64.4 50-84.8-18.8-26.9-47.2-41.7-84.7-44.6-35.5-2.8-74.3 20.7-88.5 20.7-15 0-49.4-19.7-76.4-19.7C63.3 141.2 4 184.8 4 273.5q0 39.3 14.4 81.2c12.8 36.7 59 126.7 107.2 125.2 25.2-.6 43-17.9 75.8-17.9 31.8 0 48.3 17.9 76.4 17.9 48.6-.7 90.4-82.5 102.6-119.3-65.2-30.7-61.7-90-61.7-91.9zm-56.6-164.2c27.3-32.4 24.8-61.9 24-72.5-24.1 1.4-52 16.4-67.9 34.9-17.5 19.8-27.8 44.3-25.6 71.9 26.1 2 49.9-11.4 69.5-34.3z"/>'
    '</svg>';

/// Basit e-posta biçim denetimi (istemci tarafı ön eleme; asıl doğrulama
/// sunucuda). Tek `@`, noktalı alan adı, boşluksuz.
final RegExp _kEmailPattern = RegExp(r'^[\w.+-]+@[\w-]+\.[\w.-]+$');

/// Yasal metinler (Settings ekranındakiyle aynı yayın adresleri).
final Uri _kTermsUri = Uri.parse(
  'https://yiitcan55.github.io/kurandakimesaj-legal/terms.html',
);
final Uri _kPrivacyUri = Uri.parse(
  'https://yiitcan55.github.io/kurandakimesaj-legal/privacy.html',
);

/// Kabul edilmiş koşul sürümü. Koşullar değişirse ARTIR — kayıtlı sürüm
/// eskiyse onay kutusu boş gelir ve kullanıcıdan yeniden onay istenir.
const int _kTermsVersion = 1;
const String _kTermsAcceptedVersionKey = 'terms_accepted_version';

/// Onay cümlesi — ekran okuyucuya da aynı metin bildirilir.
const String _kTermsSemanticsLabel =
    "Kullanım Koşulları'nı ve Gizlilik Politikası'nı okudum, kabul ediyorum.";

/// Sosyal giriş butonlarının NEDEN devre dışı olduğunu anlatan kendi kendine
/// yeten cümle. Onay kutusu "veya" ayracının üstünde kaldığı için, rotorla
/// yalnızca düğmeler arasında gezinen kullanıcı onu hiç duymaz; bu yüzden
/// aynı metin hem görünür ipucu hem de butonun semantik hint'i olarak
/// sosyal blokta tekrarlanır (WCAG 3.3.2).
const String _kSocialTermsRequiredHint =
    'Devam etmek için Kullanım Koşulları ve Gizlilik Politikası onayı gerekli.';

/// Auth ekranı — e-posta/parola giriş & kayıt + Google (Supabase).
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});
  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _isSignUp = false;
  bool _busy = false;
  String? _error;

  /// Hata olmayan bilgilendirme (doğrulama e-postası gönderildi vb.).
  String? _info;

  /// Kullanım koşulları onayı — App Store Guideline 1.2: kullanıcı kayıt VEYA
  /// giriş yapmadan ÖNCE kabul etmiş olmalı. Kayıtlı sürüm güncelse önceden
  /// işaretli gelir (her girişte tekrar sorulmaz).
  bool _termsAccepted = false;

  late final TapGestureRecognizer _termsLinkTap;
  late final TapGestureRecognizer _privacyLinkTap;

  /// Gönder + sosyal butonların tek ortak koşulu.
  bool get _canSubmit => !_busy && _termsAccepted;

  @override
  void initState() {
    super.initState();
    _termsLinkTap = TapGestureRecognizer()
      ..onTap = () => _openLegalUrl(_kTermsUri);
    _privacyLinkTap = TapGestureRecognizer()
      ..onTap = () => _openLegalUrl(_kPrivacyUri);
    _loadTermsAccepted();
  }

  @override
  void dispose() {
    _termsLinkTap.dispose();
    _privacyLinkTap.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _loadTermsAccepted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_kTermsAcceptedVersionKey) ?? 0;
      if (saved >= _kTermsVersion && mounted) {
        setState(() => _termsAccepted = true);
      }
    } catch (e) {
      // Depolama okunamazsa onay VERİLMEMİŞ sayılır (güvenli varsayılan).
      debugPrint('Koşul onayı okunamadı: $e');
    }
  }

  Future<void> _setTermsAccepted(bool value) async {
    setState(() {
      _termsAccepted = value;
      if (value) _error = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      if (value) {
        await prefs.setInt(_kTermsAcceptedVersionKey, _kTermsVersion);
      } else {
        await prefs.remove(_kTermsAcceptedVersionKey);
      }
    } catch (e) {
      // Yazılamazsa onay bu oturumda geçerli, kalıcı değil — akış durmaz.
      debugPrint('Koşul onayı kaydedilemedi: $e');
    }
  }

  /// Yasal metni harici tarayıcıda açar (Settings ekranıyla aynı davranış).
  Future<void> _openLegalUrl(Uri uri) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Yasal bağlantı açılamadı ($uri): $e');
    }
    if (!opened && mounted) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Bağlantı açılamadı. Lütfen tekrar deneyin.'),
        ),
      );
    }
  }

  String? _validateEmail(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'E-posta adresini gir.';
    if (!_kEmailPattern.hasMatch(v)) return 'Geçerli bir e-posta adresi gir.';
    return null;
  }

  String? _validatePassword(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return 'Parolanı gir.';
    if (v.length < 6) return 'Parola en az 6 karakter olmalı.';
    return null;
  }

  /// Her denemeden önce ekranı temiz duruma alır.
  void _startBusy() => setState(() {
    _busy = true;
    _error = null;
    _info = null;
  });

  /// Giriş başarılı olduğunda ekrandan ayrıl. `/auth`'a `push` ile gelindiyse
  /// önceki ekrana döner; `go('/auth')` ile gelindiyse (yığın değiştirilmiş,
  /// pop edilecek route yok) ana sekmeye gider. `canPop` guard'ı olmadan
  /// `context.pop()` "nothing to pop" fırlatır ve genel catch onu yanlışlıkla
  /// "giriş başarısız" sanardı — başarılı girişin başarısız görünmesinin nedeni.
  void _afterAuthSuccess() {
    if (!mounted) return;
    // Oturum değişti: profil verisi yeniden çekilsin.
    ref.invalidate(myProfileProvider);
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    _startBusy();
    try {
      final auth = ref.read(authRepositoryProvider);
      if (_isSignUp) {
        final res = await auth.signUp(_email.text.trim(), _password.text);
        // `session == null` → e-posta doğrulaması bekleniyor, oturum AÇILMADI.
        // Bu durumda ana ekrana geçmek yanlış olur.
        if (res.session == null) {
          if (mounted) {
            setState(
              () => _info =
                  'Doğrulama e-postası gönderildi. Gelen kutunu kontrol et.',
            );
          }
          return;
        }
      } else {
        await auth.signIn(_email.text.trim(), _password.text);
      }
    } catch (e) {
      // authErrorMessage orijinal hatayı loglayan TEK yer — çağrısı `mounted`
      // içine gömülürse, kullanıcı istek sürerken ekrandan çıktığında hata ne
      // gösterilir ne loglanır. Mesajı her koşulda üret, yalnız UI'ı koşulla.
      final msg = authErrorMessage(e);
      if (mounted) setState(() => _error = msg);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    // Navigasyon try'ın DIŞINDA: bir gün fırlarsa "giriş başarısız" sanılmasın.
    _afterAuthSuccess();
  }

  /// Parola sıfırlama bağlantısı gönderir. E-posta alanı boş/geçersizse önce
  /// onu doldurmasını ister (ayrı bir diyalog açmaya gerek yok).
  Future<void> _resetPassword() async {
    final email = _email.text.trim();
    if (_validateEmail(email) != null) {
      setState(() {
        _info = null;
        _error = 'Sıfırlama bağlantısı için önce e-posta adresini gir.';
      });
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    _startBusy();
    try {
      await ref.read(authRepositoryProvider).resetPassword(email);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Parola sıfırlama bağlantısı e-postana gönderildi.'),
        ),
      );
    } catch (e) {
      final msg = authErrorMessage(e);
      if (mounted) setState(() => _error = msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _googleSignIn() async {
    _startBusy();
    try {
      await ref.read(authRepositoryProvider).signInWithGoogle();
    } on GoogleSignInException catch (e) {
      // Kullanıcı hesap seçiciyi kapattıysa hata gösterme (sessiz iptal).
      if (e.code != GoogleSignInExceptionCode.canceled) {
        // Log `mounted`'tan BAĞIMSIZ: üretimde yapılandırma hatalarının
        // (ör. release keystore SHA-1 / serverClientId uyuşmazlığı) kök nedeni
        // yalnızca burada görünür; kullanıcıya gösterilen metin jeneriktir.
        debugPrint('GoogleSignInException (kod: ${e.code}): $e');
        if (mounted) setState(() => _error = 'Google ile giriş başarısız.');
      }
      return;
    } catch (e) {
      final msg = authErrorMessage(e);
      if (mounted) setState(() => _error = msg);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    _afterAuthSuccess();
  }

  Future<void> _appleSignIn() async {
    _startBusy();
    try {
      await ref.read(authRepositoryProvider).signInWithApple();
    } on SignInWithAppleAuthorizationException catch (e) {
      // Kullanıcı Apple sayfasını kapattıysa hata gösterme (sessiz iptal).
      if (e.code != AuthorizationErrorCode.canceled) {
        // Log `mounted`'tan BAĞIMSIZ — entitlement/provisioning profile
        // hataları (.failed / .invalidResponse / .notInteractive) yalnızca
        // burada ayırt edilebilir.
        debugPrint(
          'SignInWithAppleAuthorizationException (kod: ${e.code}): $e',
        );
        if (mounted) setState(() => _error = 'Apple ile giriş başarısız.');
      }
      return;
    } catch (e) {
      final msg = authErrorMessage(e);
      if (mounted) setState(() => _error = msg);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    _afterAuthSuccess();
  }

  /// Sosyal giriş butonu — Google (beyaz) ve Apple (siyah) için ortak gövde.
  /// Taban yükseklik 52 (≥44 px dokunma hedefi) ama SABİT DEĞİL: iOS Dynamic
  /// Type AX1-AX5 veya Android "En Büyük"te etiket iki satıra kaydığında buton
  /// büyür, metin kırpılmaz (WCAG 1.4.4 / 1.4.10). Köşe yarıçapı 14.
  Widget _socialButton({
    required Key key,
    required String svg,
    required String label,
    required Color background,
    required Color foreground,
    required Color border,
    required VoidCallback onPressed,
  }) {
    // MergeSemantics: hint butonun KENDİ düğümüne yazılsın — ayrı bir ata
    // düğümde kalırsa ekran okuyucu butona odaklandığında okumaz.
    return MergeSemantics(
      child: Semantics(
        enabled: _canSubmit,
        hint: _canSubmit ? null : _kSocialTermsRequiredHint,
        // Pasifken (koşullar onaysız) OutlinedButton zemini şeffafa düşüyordu →
        // beyaz metin + beyaz Apple logosu beyaz sayfada GÖRÜNMEZDİ. Zemin
        // sabit kalır, pasiflik opaklıkla gösterilir.
        child: Opacity(
          opacity: _canSubmit ? 1 : 0.45,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: OutlinedButton.icon(
              key: key,
              // Koşullar onaylanmadan sosyal giriş de yapılamaz (Guideline 1.2).
              onPressed: _canSubmit ? onPressed : null,
              icon: SvgPicture.string(svg, width: 20, height: 20),
              label: Text(
                label,
                style: AppTypography.body(
                  size: 15,
                  color: foreground,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
              style: OutlinedButton.styleFrom(
                backgroundColor: background,
                disabledBackgroundColor: background,
                side: BorderSide(color: border),
                shape: const StadiumBorder(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Zorunlu koşul onayı: kutu (48 px dokunma hedefi) + iki linkli metin.
  /// Metne dokunmak kutuyu değiştirir; linkler daha derinde hit-test edildiği
  /// için jest arenasını onlar kazanır ve tarayıcıda açılır.
  Widget _termsConsent() {
    final base = AppTypography.body(size: 13, color: AppColors.cream2);
    // Link ayrımı yalnız renkle değil — altı çizili + kalın (WCAG 1.4.1).
    final link = base.copyWith(
      color: AppColors.goldInk,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
      decorationColor: AppColors.goldInk,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // MergeSemantics: etiket + işaretli durumu TEK düğümde okunur.
            MergeSemantics(
              child: Semantics(
                label: _kTermsSemanticsLabel,
                child: Checkbox(
                  key: const Key('auth_terms_checkbox'),
                  value: _termsAccepted,
                  onChanged: _busy
                      ? null
                      : (v) => _setTermsAccepted(v ?? false),
                  activeColor: AppColors.gold,
                  checkColor: AppColors.onGold,
                  // İşaretsiz kenarlık tema-duyarlı olmalı: sabit `gold`
                  // (#D4B25B) açık temada krem zemine (#F4ECDD) karşı 1.73:1
                  // kalıyordu — WCAG 1.4.11'in istediği 3:1'in altı, kutunun
                  // sınırları seçilemiyordu. `goldInk` açık temada #8A6A1F'e
                  // döner → 4.30:1; koyu temada #D4B25B kalır → 8.38:1.
                  side: BorderSide(color: AppColors.goldInk, width: 1.6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
            Expanded(
              child: GestureDetector(
                key: const Key('auth_terms_text'),
                behavior: HitTestBehavior.opaque,
                onTap: _busy ? null : () => _setTermsAccepted(!_termsAccepted),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text.rich(
                    TextSpan(
                      style: base,
                      children: [
                        TextSpan(
                          text: 'Kullanım Koşulları',
                          style: link,
                          recognizer: _termsLinkTap,
                        ),
                        const TextSpan(text: "'nı ve "),
                        TextSpan(
                          text: 'Gizlilik Politikası',
                          style: link,
                          recognizer: _privacyLinkTap,
                        ),
                        const TextSpan(text: "'nı okudum, kabul ediyorum."),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (!_termsAccepted)
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 2),
            child: Text(
              'Devam etmek için koşulları kabul etmelisin.',
              key: const Key('auth_terms_hint'),
              style: AppTypography.body(size: 12.5, color: AppColors.cream2),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Apple girişi yalnız iOS'ta anlamlı. Google artık iOS'ta da görünür
    // (Apple girişi sunulduğu için App Store Guideline 4.8 karşılanıyor),
    // ancak client ID yoksa buton gösterilmez — aksi halde StateError atardı.
    final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
    final showApple = isIOS;
    // iOS'ta WEB client ID tek başına YETMEZ: `GoogleSignIn.initialize` iOS'ta
    // ayrıca `clientId` ister, yoksa butona basıldığında atar. `hasGoogleSignIn`
    // yalnız web ID'ye baktığı için, GOOGLE_IOS_CLIENT_ID tanımsız derlenen bir
    // iOS build'inde buton görünür ama HER dokunuşta hata verirdi. Eksik env
    // değişkeni bozuk buton değil, gizli buton üretsin.
    // Doğrulama: flutter test test/auth_navigation_test.dart \
    //   --dart-define=GOOGLE_WEB_CLIENT_ID=test
    final showGoogle =
        AppConfig.hasGoogleSignIn &&
        (!isIOS || AppConfig.googleIosClientId.isNotEmpty);

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppHeader(title: _isSignUp ? 'Kayıt Ol' : 'Giriş Yap'),
            Expanded(
              child: Form(
                key: _formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    TextFormField(
                      key: const Key('auth_email_field'),
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.email],
                      validator: _validateEmail,
                      decoration: const InputDecoration(
                        hintText: 'E-posta',
                        labelText: 'E-posta',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('auth_password_field'),
                      controller: _password,
                      obscureText: true,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      validator: _validatePassword,
                      onFieldSubmitted: (_) {
                        if (_canSubmit) _submit();
                      },
                      decoration: const InputDecoration(
                        hintText: 'Parola',
                        labelText: 'Parola',
                      ),
                    ),
                    if (!_isSignUp)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          key: const Key('auth_forgot_password'),
                          onPressed: _busy ? null : _resetPassword,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 44),
                          ),
                          child: Text(
                            'Şifremi unuttum',
                            style: AppTypography.body(
                              size: 14,
                              color: AppColors.goldInk,
                            ),
                          ),
                        ),
                      ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        key: const Key('auth_error_text'),
                        style: AppTypography.body(
                          size: 13,
                          color: AppColors.danger,
                        ),
                      ),
                    ],
                    if (_info != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _info!,
                        key: const Key('auth_info_text'),
                        style: AppTypography.body(
                          size: 13,
                          color: AppColors.success,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    _termsConsent(),
                    const SizedBox(height: 12),
                    FilledButton(
                      key: const Key('auth_submit_button'),
                      onPressed: _canSubmit ? _submit : null,
                      child: _busy
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_isSignUp ? 'Kayıt Ol' : 'Giriş Yap'),
                    ),
                    if (showApple || showGoogle) ...[
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(child: Divider(color: AppColors.line)),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              'veya',
                              style: AppTypography.body(
                                size: 13,
                                color: AppColors.muted,
                              ),
                            ),
                          ),
                          Expanded(child: Divider(color: AppColors.line)),
                        ],
                      ),
                      const SizedBox(height: 18),
                      // Onay kutusu ayracın üstünde kaldığı için, gören
                      // kullanıcı da butonların neden soluk olduğunu burada
                      // görür (ekran okuyucu aynı metni hint olarak duyar).
                      if (!_termsAccepted) ...[
                        Text(
                          _kSocialTermsRequiredHint,
                          key: const Key('auth_social_terms_hint'),
                          style: AppTypography.body(
                            size: 12.5,
                            color: AppColors.cream2,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (showApple)
                        _socialButton(
                          key: const Key('auth_apple_button'),
                          svg: _kAppleLogoSvg,
                          label: 'Apple ile devam et',
                          background: Colors.black,
                          foreground: Colors.white,
                          border: AppColors.line,
                          onPressed: _appleSignIn,
                        ),
                      if (showApple && showGoogle) const SizedBox(height: 12),
                      if (showGoogle)
                        _socialButton(
                          key: const Key('auth_google_button'),
                          svg: _kGoogleLogoSvg,
                          label: 'Google ile devam et',
                          // Google marka kılavuzu: beyaz zemin, #1F1F1F metin,
                          // #747775 kenarlık. (`onGold` yeni temada BEYAZ →
                          // beyaz buton üstünde beyaz yazı olmuştu.)
                          background: Colors.white,
                          foreground: const Color(0xFF1F1F1F),
                          border: const Color(0xFF747775),
                          onPressed: _googleSignIn,
                        ),
                    ],
                    const SizedBox(height: 10),
                    TextButton(
                      key: const Key('auth_toggle_mode'),
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _isSignUp = !_isSignUp;
                              _error = null;
                              _info = null;
                            }),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 44),
                      ),
                      child: Text(
                        _isSignUp
                            ? 'Zaten hesabım var'
                            : 'Hesabım yok, kayıt ol',
                        style: AppTypography.body(
                          size: 14,
                          color: AppColors.goldInk,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Parola sıfırlama bağlantısından sonra açılır (router `passwordRecoveryPending`
/// iken buraya yönlendirir). Oturum bağlantıyla açılmıştır; yalnız yeni parola
/// kaydedilir.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key});
  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _leave() {
    passwordRecoveryPending.value = false;
    context.go('/home');
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(authRepositoryProvider).updatePassword(_password.text);
    } catch (e) {
      final msg = authErrorMessage(e);
      if (mounted) setState(() => _error = msg);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    messenger.showSnackBar(
      const SnackBar(content: Text('Yeni parolan kaydedildi.')),
    );
    if (mounted) _leave();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppHeader(title: 'Yeni Parola'),
            Expanded(
              child: Form(
                key: _formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    TextFormField(
                      key: const Key('reset_password_field'),
                      controller: _password,
                      obscureText: true,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.newPassword],
                      validator: (v) => (v ?? '').length < 6
                          ? 'Parola en az 6 karakter olmalı.'
                          : null,
                      decoration: const InputDecoration(
                        hintText: 'Yeni parola',
                        labelText: 'Yeni parola',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('reset_confirm_field'),
                      controller: _confirm,
                      obscureText: true,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.newPassword],
                      validator: (v) =>
                          v != _password.text ? 'Parolalar eşleşmiyor.' : null,
                      onFieldSubmitted: (_) {
                        if (!_busy) _save();
                      },
                      decoration: const InputDecoration(
                        hintText: 'Yeni parola (tekrar)',
                        labelText: 'Yeni parola (tekrar)',
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: AppTypography.body(
                          size: 13,
                          color: AppColors.danger,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const Key('reset_save_button'),
                      onPressed: _busy ? null : _save,
                      child: _busy
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Parolayı Kaydet'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _busy ? null : _leave,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 44),
                      ),
                      child: const Text('Vazgeç'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
