import 'dart:async';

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
import '../../data/backend_repositories.dart';
import '../../data/repositories.dart';
import '../../data/services.dart';
import '../../data/widget_sync_service.dart';
import '../../domain/models.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../../ui/core/widgets.dart';
import '../community/community_screens.dart' show CreatePostSheet;
import '../daily_ayah/daily_ayah_screen.dart';
import '../dhikr/dhikr_screens.dart';
import '../prayer/prayer_screen.dart';
import '../progress/progress_screens.dart';

FeatureDef _feature(String route) =>
    kFeatures.firstWhere((f) => f.route == route);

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
              'Ayet Bul',
              'Görselden ayeti bul',
              '/ayah-finder',
            ),
            _createItem(
              ctx,
              PhosphorIconsRegular.filmSlate,
              'Video Edit',
              'Şablon + tilavet + meal',
              '/studio',
            ),
            _createItem(
              ctx,
              PhosphorIconsRegular.subtitles,
              'Meal Düzenle',
              'Videodaki tilavete meal altyazısı ekle',
              '/meal-edit',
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

/// Ana Sayfa — uygulamanın çekirdek döngüsünü ("Anla → Düşün → Paylaş")
/// yansıtan üç bölüm: **Bugün** (vakit + hedef), **Günün Ayeti** (tek baskın
/// hero + AI girişi), **Keşfet** (metin öncelikli kısayol satırları).
///
/// Eskiden burada 8 hücreli bir ikon-kutusu ızgarası vardı. Üç yapısal sorunu
/// birden taşıyordu ve kaldırıldı:
///  1. DESIGN.md'nin adıyla yasakladığı desen ("ikon-daire ızgarası yok"),
///  2. 8 kısayolun 4'ü (namaz, zikir, kıble, günün ayeti) sayfanın üstüyle
///     birebir mükerrerdi,
///  3. `mainAxisExtent: 120` sabit hücre yüksekliğiydi; 1.15× yazı ölçeğinde
///     360dp ekranda başlıklar 2 satıra sarınca aynı anda 7 hücre taşıyordu.
/// Yerine gelen satırların sabit yüksekliği yoktur ve `FeatureDef.description`
/// alanlarını gösterir (26 açıklama yazılıydı, hiçbir ekranda görünmüyordu).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Veri hazır oldukça telefon ana ekran widget'larını besle.
    _syncHomeWidgets(ref);
    final greg = DateFormat('d MMMM yyyy', 'tr').format(DateTime.now());
    final finder = _feature('/ayah-finder');
    return Scaffold(
      // FAB `HomeShell`e değil, bu ekranın KENDİ `Scaffold`'una takılır —
      // `HomeShell`/`BottomBar` build 3'ü bozan hatanın düzeltmesini taşıyor,
      // oraya dokunulmaz.
      //
      // `heroTag` ZORUNLU: `FeedScreen`in FAB'ı (`feed_create_fab`) tag'siz ve
      // `StatefulShellRoute.indexedStack` her iki dalı da ağaçta canlı tutuyor
      // → iki tag'siz FAB "multiple heroes share the same tag" ile patlar.
      // `.small` (40 px, dokunma hedefi 48): eski 56'lık FAB içeriğe göre iriydi.
      floatingActionButton: FloatingActionButton.small(
        key: const Key('home_ai_fab'),
        heroTag: 'home_ayah_finder_fab',
        tooltip: 'Ayet Bul',
        onPressed: () => context.push('/ayah-finder'),
        child: const Icon(PhosphorIconsFill.sparkle, size: 20),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.startFloat,
      body: SafeArea(
        child: ListView(
          // Alt boşluk 24 → 96: FAB son satırın üstünü örtmesin.
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
          children: [
            // Selamlama + sağ üstte soluk cami (dekoratif, dokunma almaz).
            Stack(
              clipBehavior: Clip.none,
              children: [
                const Positioned(
                  right: -24,
                  top: -20,
                  child: Illustration.mosqueHeader(width: 210),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 18),
                    Text(
                      'Selamünaleyküm',
                      style: AppTypography.display(size: 38),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Hayırlı günler dileriz.',
                      style: AppTypography.body(
                        size: 16,
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 34),
                  ],
                ),
              ],
            ),

            // ── Bugün ────────────────────────────────────────────────────
            const SectionLabel(title: 'Bugün', eyebrow: 'VAKİT'),
            const SizedBox(height: 12),
            _HomeRow(
              icon: PhosphorIconsRegular.calendarBlank,
              title: WidgetSyncService.hijriToday(),
              subtitle: greg,
              onTap: () => context.push('/holy-days'),
            ),
            const SizedBox(height: 10),
            const _PrayerStrip(),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _HomeRow(
                    icon: PhosphorIconsFill.compass,
                    title: 'Kıble',
                    trailing: const SizedBox.shrink(),
                    onTap: () => context.push('/qibla'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _HomeRow(
                    icon: PhosphorIconsRegular.mosque,
                    title: 'En Yakın Cami',
                    trailing: const SizedBox.shrink(),
                    onTap: () => context.push('/mosque'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const _ReadingGoalCard(),
            const SizedBox(height: 10),
            const _HomeStats(),
            const SizedBox(height: 28),

            // ── Ayet ─────────────────────────────────────────────────────
            const SectionLabel(
              title: 'Günün Ayeti',
              eyebrow: 'ANLA · DÜŞÜN · PAYLAŞ',
            ),
            const SizedBox(height: 12),
            const _DailyAyahHero(),
            const SizedBox(height: 10),
            // Bölümün mantıklı devamı: kullanıcı bir ayet GÖRDÜ → elindeki
            // görselden/bağlantıdan onu bulsun. Alt bardaki altın FAB ve
            // "Ayet Bul" sheet öğesiyle yarışmaz, onları tamamlar — yeni
            // yetenek değil, var olanın tek belirgin girişi.
            _HomeRow(
              icon: finder.icon,
              title: finder.title,
              subtitle: finder.description,
              onTap: () => context.push(finder.route),
            ),
            const SizedBox(height: 28),

            // ── Keşfet ───────────────────────────────────────────────────
            const SectionLabel(title: 'Keşfet', eyebrow: 'KISAYOLLAR'),
            const SizedBox(height: 12),
            // Kademeli ızgara animasyonu (delay + scale(spring) + slideY)
            // slop hissinin parçasıydı; blok tek ve sakin bir fade ile girer.
            Column(
              children: [
                for (final f in kQuickActionRoutes.map(_feature))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _HomeRow(
                      icon: f.icon,
                      title: f.title,
                      subtitle: f.description,
                      onTap: () => context.push(f.route),
                    ),
                  ),
                _HomeRow(
                  icon: PhosphorIconsRegular.squaresFour,
                  title: 'Tüm Özellikler',
                  subtitle:
                      '${kFeatures.length} özelliğin tamamı, modüllere ayrılmış.',
                  onTap: () => context.push('/features'),
                ),
              ],
            ).animate().fadeIn(duration: AppDurations.normal),
          ],
        ),
      ),
    );
  }
}

/// Ana sayfa satırı: beyaz kart, solda yeşil tonlu ikon kutusu, başlık + açıklama.
///
/// [AppCard]'ın gradyanı burada BİLİNÇLİ kullanılmaz — sayfada tek baskın
/// yüzey Günün Ayeti hero'su olsun diye satırlar yalnızca hairline kenarlıkla
/// çizilir (görsel ağırlık farkı). Sabit yükseklik de yoktur: doğal yükseklik
/// 16+16 dolgu + max(ikon 20, başlık ~23) ≈ 52px (≥44px dokunma hedefi) ve
/// yazı ölçeği büyüdükçe satır içerikle birlikte uzar, taşmaz.
class _HomeRow extends StatelessWidget {
  const _HomeRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String title;

  /// Genelde [FeatureDef.description].
  final String? subtitle;
  final VoidCallback onTap;

  /// Verilmezse chevron çizilir. Dar (yarım genişlik) satırlarda
  /// `SizedBox.shrink()` geçilerek metne yer bırakılır.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        children: [
          IconTile(icon: icon, size: 42, iconSize: 21),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.body(
                    size: 16.5,
                    weight: FontWeight.w600,
                    color: AppColors.cream,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: AppTypography.body(
                      size: 13.5,
                      color: AppColors.muted,
                    ),
                  ),
              ],
            ),
          ),
          trailing ??
              Icon(
                PhosphorIconsRegular.caretRight,
                color: AppColors.cream2,
                size: 20,
              ),
        ],
      ),
    );
  }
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

/// Günün ayeti hero kartı — gerçek seed verisinden (deterministik).
class _DailyAyahHero extends ConsumerWidget {
  const _DailyAyahHero();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(dailyAyahProvider);
    return HeroCard(
      child: async.when(
        // Spinner yerine hero içeriğinin yerleşimini taklit eden shimmer
        // iskeleti — uygulama genelindeki yükleme diliyle tutarlı.
        loading: () => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            ShimmerSkeleton(height: 22, width: 160),
            SizedBox(height: 14),
            ShimmerSkeleton(height: 14),
            SizedBox(height: 8),
            ShimmerSkeleton(height: 14, width: 220),
          ],
        ),
        error: (_, _) => Text(
          'Günün ayeti yüklenemedi.',
          style: AppTypography.body(color: AppColors.muted),
        ),
        data: (data) {
          if (data == null) {
            return Text('Günün ayeti', style: AppTypography.display(size: 22));
          }
          final (ayah, surah) = data;
          final ref0 = '${surah?.nameTr ?? 'Sure'}, ${ayah.numberInSurah}';
          final shareText = '${ayah.meal}\n($ref0)\n\nKur\'an\'da ki Mesaj';
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Başlık artık bölüm etiketinde ("Günün Ayeti") — hero içinde
              // tekrarlanmıyor. Arapça, elle RTL kurmak yerine paylaşılan
              // AyetFrame ile render edilir (RTL + Amiri Quran garanti).
              AyetFrame(arabic: ayah.arabic, fontSize: 24),
              const SizedBox(height: 12),
              Text(
                ayah.meal,
                style: AppTypography.body(size: 15, color: AppColors.cream),
              ),
              const SizedBox(height: 8),
              Text(
                ref0,
                style: AppTypography.body(size: 12.5, color: AppColors.goldInk),
              ),
              const SizedBox(height: 8),
              AyetActionBar(
                onUnderstand: () => context.push('/daily-ayah'),
                onReflect: () => showReflectionSheet(
                  context,
                  reference: ref0,
                  onSave: (note) async {
                    await ref
                        .read(collectionsRepositoryProvider)
                        .add(
                          reference: ref0,
                          arabic: ayah.arabic,
                          meal: ayah.meal,
                          note: note.isEmpty ? null : note,
                        );
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          note.isEmpty
                              ? 'Koleksiyona kaydedildi.'
                              : 'Düşüncen kaydedildi.',
                        ),
                      ),
                    );
                  },
                ),
                onShare: () => ref
                    .read(shareServiceProvider)
                    .shareText(shareText, subject: 'Günün Ayeti'),
              ),
            ],
          );
        },
      ),
    ).animate().fadeIn(duration: AppDurations.normal);
  }
}

/// Ana sayfa istatistik kartları — bugünkü zikir + tamamlanan cüz.
class _HomeStats extends ConsumerWidget {
  const _HomeStats();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final dhikr = ref.watch(dhikrDayTotalProvider(today)).value ?? 0;
    final juzDone =
        ref.watch(juzListProvider).value?.where((j) => j.completed).length ?? 0;
    return Row(
      children: [
        Expanded(
          child: _StreakCard(
            icon: PhosphorIconsBold.circleNotch,
            value: juzDone,
            label: 'Tamamlanan cüz',
            onTap: () => context.push('/juz-tracker'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _StreakCard(
            icon: PhosphorIconsRegular.fingerprint,
            value: dhikr,
            label: 'Bugünkü zikir',
            onTap: () => context.push('/dhikr'),
          ),
        ),
      ],
    );
  }
}

/// Günlük okuma hedefi + streak kartı.
class _ReadingGoalCard extends StatefulWidget {
  const _ReadingGoalCard();

  @override
  State<_ReadingGoalCard> createState() => _ReadingGoalCardState();
}

class _ReadingGoalCardState extends State<_ReadingGoalCard> {
  int _goal = 2;
  int _today = 0;
  int _streak = 0;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final goal = await ReadingGoalService.getDailyGoal();
    final today = await ReadingGoalService.getTodayRead();
    final streak = await ReadingGoalService.getStreak();
    if (mounted) {
      setState(() {
        _goal = goal;
        _today = today;
        _streak = streak;
        _loaded = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Yüklenene kadar `SizedBox.shrink()` dönüyordu: kart ilk karede yok,
    // ikinci karede ~98px → altındaki her şey aşağı ZIPLIYORDU. Aynı kap +
    // aynı yükseklikte shimmer iskeleti yer tutar (satır 24 + 10 + bar 8 +
    // 6 + 18 = 66 + 32 dolgu = 98px, gerçek kartla birebir).
    if (!_loaded) {
      return Card(
        margin: EdgeInsets.zero,
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShimmerSkeleton(height: 24, width: 160),
              SizedBox(height: 10),
              ShimmerSkeleton(height: 8),
              SizedBox(height: 6),
              ShimmerSkeleton(height: 18, width: 110),
            ],
          ),
        ),
      );
    }
    final progress = (_today / _goal).clamp(0.0, 1.0);
    return AppCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(
          children: [
            const Positioned(
              right: -8,
              bottom: -10,
              child: Illustration.quranOpen(width: 140),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        PhosphorIconsFill.flame,
                        color: AppColors.goldInk,
                        size: 26,
                      ),
                      const SizedBox(width: 8),
                      // Expanded (eski `Spacer`+serbest Text değil): büyük yazı
                      // ölçeğinde iki etiket 288px'lik kart genişliğini aşıyor ve
                      // satır yatayda taşıyordu. Sağdaki sayaç doğal genişliğini
                      // korur, soldaki etiket kalan yere sarar.
                      Expanded(
                        child: Text(
                          '$_streak gün streak',
                          style: AppTypography.body(
                            size: 17,
                            weight: FontWeight.w700,
                            color: AppColors.cream,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$_today/$_goal sayfa',
                        style: AppTypography.body(
                          size: 13,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    // Sayaçlarla aynı dilde: bar 0'dan değerine yumuşak dolar, snap'lemez.
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: progress),
                      duration: AppDurations.slow,
                      curve: AppDurations.easeOut,
                      builder: (_, value, _) => LinearProgressIndicator(
                        value: value,
                        minHeight: 10,
                        backgroundColor: const Color(0xFFE6EDE3),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          progress >= 1.0 ? AppColors.success : AppColors.gold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _today >= _goal
                        ? 'Hedef tamamlandı!'
                        : '${_goal - _today} sayfa kaldı',
                    style: AppTypography.body(size: 14, color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ).animate().fadeIn(duration: AppDurations.normal);
  }
}

class _PrayerStrip extends ConsumerStatefulWidget {
  const _PrayerStrip();
  @override
  ConsumerState<_PrayerStrip> createState() => _PrayerStripState();
}

class _PrayerStripState extends ConsumerState<_PrayerStrip> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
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
    final dayAsync = ref.watch(prayerControllerProvider);
    final now = DateTime.now();
    String label = 'Namaz vakitleri';
    String countdown = '—';
    final next = dayAsync.value?.nextAfter(now);
    if (next != null) {
      label = 'Sıradaki: ${next.name}';
      final r = next.time.difference(now);
      countdown =
          '${r.inHours}:${(r.inMinutes % 60).toString().padLeft(2, '0')}:${(r.inSeconds % 60).toString().padLeft(2, '0')}';
    }
    return _HomeRow(
      icon: PhosphorIconsFill.clock,
      title: label,
      onTap: () => context.push('/prayer'),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.goldFaint,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          countdown,
          style: AppTypography.body(
            size: 15,
            weight: FontWeight.w700,
            color: AppColors.goldInk,
          ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ),
    );
  }
}

class _StreakCard extends StatelessWidget {
  const _StreakCard({
    required this.icon,
    required this.value,
    required this.label,
    this.onTap,
  });
  final IconData icon;
  final int value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, color: AppColors.goldInk, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedCounter(
                  value: value,
                  style: AppTypography.body(
                    size: 18,
                    weight: FontWeight.w700,
                    color: AppColors.cream,
                  ),
                ),
                Text(
                  label,
                  style: AppTypography.body(size: 13.5, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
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
class FeaturesCatalogScreen extends StatelessWidget {
  const FeaturesCatalogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppHeader(title: 'Tüm Özellikler'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                children: [
                  for (final cat in FeatureCategory.values) ...[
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
                                    .where((f) => f.category == cat)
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
