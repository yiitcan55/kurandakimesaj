import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../ui/core/app_icons.dart';
import 'package:video_player/video_player.dart';

import '../../data/backend_repositories.dart';
import '../../data/local/app_database.dart';
import '../../data/repositories.dart';
import '../../domain/meal_cues.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../../ui/core/widgets.dart';
import '../meal_edit/meal_subtitle_overlay.dart';
import '../quran/quran_screens.dart';
import '../studio/studio_screens.dart';

enum _ModerationAction { report, block, delete }

Future<bool> _confirmModeration(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    ) ??
    false;

Future<void> _reportContent(
  BuildContext context,
  WidgetRef ref, {
  required String targetId,
  required bool isComment,
}) async {
  final confirmed = await _confirmModeration(
    context,
    title: 'İçeriği bildir',
    message:
        'Bu içeriği topluluk kurallarına aykırı olduğu için bildirmek istiyor musunuz?',
    confirmLabel: 'Bildir',
  );
  if (!confirmed || !context.mounted) return;
  try {
    final repo = ref.read(socialRepositoryProvider);
    if (isComment) {
      await repo.reportComment(targetId);
    } else {
      await repo.reportPost(targetId);
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Bildiriminiz alındı. Teşekkür ederiz.')),
    );
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Bildirim gönderilemedi. Lütfen tekrar deneyin.'),
      ),
    );
  }
}

Future<bool> _blockAuthor(
  BuildContext context,
  WidgetRef ref,
  String authorId,
) async {
  final confirmed = await _confirmModeration(
    context,
    title: 'Kullanıcıyı engelle',
    message:
        'Bu kullanıcının gönderileri ve yorumları artık size gösterilmeyecek.',
    confirmLabel: 'Engelle',
  );
  if (!confirmed || !context.mounted) return false;
  try {
    await ref.read(socialRepositoryProvider).blockUser(authorId);
    ref.invalidate(cloudReelsProvider);
    if (!context.mounted) return true;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Kullanıcı engellendi.')));
    return true;
  } catch (_) {
    if (!context.mounted) return false;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Kullanıcı engellenemedi. Lütfen tekrar deneyin.'),
      ),
    );
    return false;
  }
}

/// İçerik seçenekleri menüsü. Başkasının içeriğinde Bildir/Engelle, kendi
/// içeriğinde Sil görünür — üçü de bağımsız opsiyoneldir; hiçbiri
/// verilmezse çağıran menüyü hiç çizmez.
class _ModerationMenuButton extends StatelessWidget {
  const _ModerationMenuButton({
    super.key,
    this.onReport,
    this.onBlock,
    this.onDelete,
  });

  final VoidCallback? onReport;
  final VoidCallback? onBlock;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_ModerationAction>(
      tooltip: 'İçerik seçenekleri',
      icon: Icon(PhosphorIconsRegular.dotsThreeVertical, color: AppColors.muted),
      onSelected: (action) {
        switch (action) {
          case _ModerationAction.report:
            onReport?.call();
          case _ModerationAction.block:
            onBlock?.call();
          case _ModerationAction.delete:
            onDelete?.call();
        }
      },
      itemBuilder: (_) => [
        if (onReport != null)
          const PopupMenuItem(
            value: _ModerationAction.report,
            child: ListTile(
              leading: Icon(PhosphorIconsRegular.flag),
              title: Text('Bildir'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (onBlock != null)
          const PopupMenuItem(
            value: _ModerationAction.block,
            child: ListTile(
              leading: Icon(PhosphorIconsRegular.userMinus),
              title: Text('Kullanıcıyı engelle'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (onDelete != null)
          const PopupMenuItem(
            value: _ModerationAction.delete,
            child: ListTile(
              leading: Icon(PhosphorIconsRegular.trash),
              title: Text('Sil'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
      ],
    );
  }
}

/// Reels ses durumu — Instagram gibi sessiz başlar; tüm reels'e uygulanır.
class ReelsMutedNotifier extends Notifier<bool> {
  @override
  bool build() => true; // varsayılan: sessiz
  void toggle() => state = !state;
}

final reelsMutedProvider = NotifierProvider<ReelsMutedNotifier, bool>(
  ReelsMutedNotifier.new,
);

/// Topluluk akışı içeriği — şu an seed ayetlerden derlenir. Supabase
/// yapılandırıldığında 'feed_posts' tablosu + Realtime ile beslenecek.
final feedProvider = FutureProvider<List<TopicalAyah>>((ref) async {
  final repo = ref.read(contentRepositoryProvider);
  final topics = await repo.topics();
  final all = <TopicalAyah>[];
  for (final t in topics) {
    all.addAll(await repo.topicalByTopic(t));
  }
  return all;
});

/// Akış ekranı — tek yüzey: tam ekran dikey Reels. Ayrı "Gönderiler" sekmesi
/// yoktur; 'video' (mp4) ve 'still' (stüdyo görseli) aynı akışta akar
/// (bkz. [FeedPost.kind]). Ekranın kendi mutable durumu yoktur.
class FeedScreen extends ConsumerWidget {
  const FeedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supabaseReady = ref.watch(supabaseGatewayProvider).isAvailable;
    // Reel paylaşımı alt menünün ortak "+" sheet'inde (`showCreateSheet`);
    // burada ayrı FAB yok — sağ aksiyon rayıyla çakışıyordu.
    return Scaffold(
      // Reels tam ekran akar; zemin videonun letterbox rengiyle aynı olsun.
      // `onGold` DEĞİL: o rol "altın yüzey üstündeki metin"dir, yüzey değil.
      backgroundColor: AppColors.mediaLetterbox,
      body: Stack(
        children: [
          const Positioned.fill(child: _ReelsView()),
          const Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: IgnorePointer(child: SafeArea(child: _ReelsTitle())),
          ),
          // Başlık şeridi yok (reels tam kanar); yalnız dürüst çevrimdışı işareti.
          // Positioned ŞART: aksi halde Stack'in tek konumsuz çocuğu olur ve
          // Stack 38×34'e büzülüp Reels'i görünmez kılar.
          if (!supabaseReady)
            const Positioned(
              left: 0,
              top: 0,
              child: SafeArea(
                child: Padding(
                  padding: EdgeInsets.only(left: 18, top: 14),
                  child: Tooltip(
                    message:
                        'Canlı topluluk akışı için Supabase bağlantısı gerekli',
                    child: Icon(
                      PhosphorIconsRegular.cloudSlash,
                      color: Colors.white70,
                      size: 20,
                      semanticLabel: 'Çevrimdışı: canlı akış kullanılamıyor',
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Reels üst başlığı: uygulama adı + ince süs çizgisi (video üstünde, sabit
/// açık renk + gölge — zemin her zaman medya).
class _ReelsTitle extends StatelessWidget {
  const _ReelsTitle();

  static const _shadow = [Shadow(color: Color(0x99000000), blurRadius: 10)];

  @override
  Widget build(BuildContext context) {
    Widget line(Alignment from) => Container(
      width: 56,
      height: 1.2,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: from,
          end: -from,
          colors: const [Color(0x00F3EADB), AppColors.onMedia],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "Kur'an'da ki Mesaj",
            style: AppTypography.display(
              size: 24,
              weight: FontWeight.w700,
              color: AppColors.onMedia,
            ).copyWith(shadows: _shadow),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              line(Alignment.centerLeft),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Icon(
                  PhosphorIconsRegular.sparkle,
                  size: 11,
                  color: AppColors.onMedia,
                  shadows: _shadow,
                ),
              ),
              line(Alignment.centerRight),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Reels (dikey video) ──────────────────────────────────────────────────────

/// Bir reel sayfasının görünüm modeli — bulut gönderisi ve küratörlük fallback'i
/// ortak tek tipe maplenir. Dürüstlük: küratörlükte yazar/sayı atfedilmez.
class _Reel {
  const _Reel({
    required this.id,
    required this.isCuration,
    required this.arabic,
    required this.meal,
    required this.caption,
    required this.reference,
    required this.topic,
    required this.template,
    this.videoUrl,
    this.thumbnailUrl,
    this.audioUrl,
    this.authorName,
    this.authorId,
    this.authorInitial,
    this.likeCount,
    this.commentCount,
    this.liked = false,
    this.canModerate = false,
    this.isOwn = false,
    this.isPending = false,
    this.mealCues = const [],
    this.mealCueStyle = MealCueStyle.standard,
  });

  final String id;
  final bool isCuration;
  final String arabic;
  final String meal;

  /// Kullanıcının yazdığı açıklama. Boşsa `meal`e düşülür — bugün iki yayın
  /// yolu da ikisine aynı metni yazıyor, ayrıştıkları an doğrusu gösterilir.
  final String caption;
  final String reference;
  final String topic;
  final VideoTemplate template; // gradyan fallback için (her zaman çözülür)
  final String? videoUrl; // null → 'still' görseli ya da gradyan kompozisyon
  /// Stüdyo görseli (kind='still') veya videonun poster karesi. Her ikisi de
  /// `thumbnail_url`/`media_url` kolonundan gelir.
  final String? thumbnailUrl;

  /// Küratörlü arka plan müziği (FK ile kilitli kütüphaneden). Doluysa videonun
  /// KENDİ sesi susturulur — iki ses üst üste binmez.
  final String? audioUrl;
  final String? authorName; // bulut
  final String? authorId; // bulut
  final String? authorInitial; // bulut
  final int? likeCount; // bulut: gerçek sayı; küratörlükte null
  final int? commentCount; // bulut: gerçek sayı; küratörlükte null
  final bool liked;

  /// Başkasının içeriği mi? (Bildir/Engelle yalnız burada anlamlı.)
  final bool canModerate;

  /// Kullanıcının kendi içeriği mi? (Sil yalnız burada anlamlı.)
  final bool isOwn;

  /// Yönetici onayı bekliyor mu? Yalnız yazarına görünür → "Onay bekliyor" rozeti.
  final bool isPending;

  /// Zaman kodlu meal altyazısı (boşsa altyazı yok, eski davranış).
  final List<MealCue> mealCues;
  final MealCueStyle mealCueStyle;

  /// Şablon kimliğinden kTemplates gradyanını çöz (yoksa ilk şablon).
  static VideoTemplate templateFor(String? id) =>
      kTemplates.firstWhere((t) => t.id == id, orElse: () => kTemplates.first);
}

/// Reels sekmesi — tam ekran dikey PageView. Oturum açıksa bulut (kind='video'),
/// değilse küratörlük ayetlerinden kompozisyon reels üretilir (sekme boş kalmaz).
class _ReelsView extends ConsumerStatefulWidget {
  const _ReelsView();

  @override
  ConsumerState<_ReelsView> createState() => _ReelsViewState();
}

class _ReelsViewState extends ConsumerState<_ReelsView> {
  // İşlenen beğeni istekleri (post id) — çift dokunma ikinci isteği başlatmasın.
  final _inFlight = <String>{};
  // Optimistik beğeni override'ı: post id → son niyet edilen durum.
  final _optimistic = <String, bool>{};

  @override
  Widget build(BuildContext context) {
    if (ref.watch(isSignedInProvider)) {
      final async = ref.watch(cloudReelsProvider);
      return async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) =>
            EmptyState(icon: PhosphorIconsRegular.warningCircle, message: '$e'),
        data: (posts) {
          if (posts.isEmpty) return const _ReelsEmpty();
          final myId = ref
              .read(supabaseGatewayProvider)
              .client
              ?.auth
              .currentUser
              ?.id;
          final reels = posts
              .map((p) {
                // Sunucu gerçeği optimistik niyetle uzlaştıysa override'ı bırak.
                if (_optimistic[p.id] == p.likedByMe) _optimistic.remove(p.id);
                return _Reel(
                  id: p.id,
                  isCuration: false,
                  arabic: p.arabic,
                  meal: p.meal,
                  caption: p.caption,
                  reference: p.reference,
                  topic: p.topic,
                  template: _Reel.templateFor(p.templateId),
                  videoUrl: p.videoUrl,
                  thumbnailUrl: p.thumbnailUrl,
                  audioUrl: p.audioUrl,
                  authorName: p.authorName,
                  authorId: p.authorId,
                  authorInitial: p.authorName.isNotEmpty
                      ? p.authorName.characters.first
                      : '?',
                  likeCount: p.likeCount,
                  commentCount: p.commentCount,
                  liked: _optimistic[p.id] ?? p.likedByMe,
                  canModerate: p.authorId != myId,
                  isOwn: myId != null && p.authorId == myId,
                  isPending: p.isPending,
                  mealCues: p.mealCues,
                  mealCueStyle: p.mealCueStyle,
                );
              })
              .toList(growable: false);
          return _ReelsPager(
            reels: reels,
            onLike: (reel) => _toggleLike(reel.id, reel.liked),
            onComment: (reel) => _openComments(reel),
            onReport: (reel) => _reportContent(
              context,
              ref,
              targetId: reel.id,
              isComment: false,
            ),
            onBlock: (reel) {
              if (reel.authorId != null && reel.authorId != myId) {
                _blockAuthor(context, ref, reel.authorId!);
              }
            },
            onDelete: _deleteReel,
          );
        },
      );
    }

    // Oturum yok → küratörlük ayetlerinden kompozisyon reels (video yok).
    final async = ref.watch(feedProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) =>
          EmptyState(icon: PhosphorIconsRegular.warningCircle, message: '$e'),
      data: (items) {
        if (items.isEmpty) return const _ReelsEmpty();
        final reels = <_Reel>[
          for (var i = 0; i < items.length; i++)
            _Reel(
              id: 'curation-$i',
              isCuration: true,
              arabic: items[i].arabic,
              meal: items[i].meal,
              // Küratörlük içeriğinde kullanıcı açıklaması yok → meal gösterilir.
              caption: '',
              reference: items[i].reference,
              topic: items[i].topic,
              // Küratörlük: şablonu döngüsel ata (görsel çeşitlilik).
              template: kTemplates[i % kTemplates.length],
            ),
        ];
        return _ReelsPager(reels: reels);
      },
    );
  }

  /// Beğeni: in-flight guard (çift dokunma engellenir) + optimistik ikon.
  Future<void> _toggleLike(String postId, bool currentlyLiked) async {
    if (_inFlight.contains(postId)) return; // istek sürüyor → yok say.
    _inFlight.add(postId);
    setState(() => _optimistic[postId] = !currentlyLiked); // optimistik ikon.
    try {
      await ref
          .read(socialRepositoryProvider)
          .toggleLike(postId, currentlyLiked);
      if (!mounted) return;
      ref.invalidate(cloudReelsProvider);
    } catch (_) {
      if (mounted) setState(() => _optimistic.remove(postId));
    } finally {
      _inFlight.remove(postId);
    }
  }

  /// Kendi reel'ini sil — yıkıcı işlem, önce onay diyalogu.
  /// Hata yutulmaz: RLS reddi/ağ hatası kullanıcıya gösterilir.
  Future<void> _deleteReel(_Reel reel) async {
    final confirmed = await _confirmModeration(
      context,
      title: 'Reel’i sil',
      message:
          'Bu içerik kalıcı olarak silinecek. Bu işlem geri alınamaz. Emin misiniz?',
      confirmLabel: 'Sil',
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(socialRepositoryProvider).deletePost(reel.id);
      if (!mounted) return;
      ref.invalidate(cloudReelsProvider);
      messenger.showSnackBar(const SnackBar(content: Text('Reel silindi.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Silinemedi: $e')));
    }
  }

  /// Yorum sheet'ini aç (yalnız bulut reel'lerinde çağrılır).
  void _openComments(_Reel reel) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CommentsSheet(postId: reel.id),
    );
  }
}

class _ReelsEmpty extends StatelessWidget {
  const _ReelsEmpty();
  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: PhosphorIconsRegular.filmSlate,
      message: 'Henüz reel yok.\nStüdyoda ilk ayet görselini üreterek başla.',
      action: FilledButton.icon(
        key: const Key('reels_empty_studio_cta'),
        onPressed: () => context.push('/studio'),
        icon: const Icon(PhosphorIconsRegular.sparkle, size: 18),
        label: const Text('Stüdyoyu aç'),
      ),
    );
  }
}

/// Dikey sayfalayıcı. Yalnız görünür sayfanın videosu oynar; sayfa değişince
/// öncekinin oynatıcısı duraklatılır. Oynatıcı yaşam döngüsü tek tek sayfada
/// ([_ReelPage]) yönetilir → görünmeyen sayfalar bellek tutmaz (dispose edilir).
class _ReelsPager extends StatefulWidget {
  const _ReelsPager({
    required this.reels,
    this.onLike,
    this.onComment,
    this.onReport,
    this.onBlock,
    this.onDelete,
  });

  final List<_Reel> reels;
  final void Function(_Reel reel)? onLike;
  final void Function(_Reel reel)? onComment;
  final void Function(_Reel reel)? onReport;
  final void Function(_Reel reel)? onBlock;
  final void Function(_Reel reel)? onDelete;

  @override
  State<_ReelsPager> createState() => _ReelsPagerState();
}

class _ReelsPagerState extends State<_ReelsPager> with WidgetsBindingObserver {
  final _controller = PageController();
  int _current = 0;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  // Uygulama arka plana geçince video + müzik durur (JustAudioBackground
  // aksi halde kilit ekranında çalmayı sürdürürdü).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final fg = state == AppLifecycleState.resumed;
    if (fg != _foreground) setState(() => _foreground = fg);
  }

  @override
  Widget build(BuildContext context) {
    // StatefulShellRoute dalı sekme değişince dispose OLMAZ, yalnız Offstage +
    // TickerMode(enabled: false) olur; üstüne rota açılınca da aynısı olur.
    // `isActive` yalnız PageView konumundan gelirse sekme dışında ses sürer.
    final visible = TickerMode.valuesOf(context).enabled && _foreground;
    return PageView.builder(
      controller: _controller,
      scrollDirection: Axis.vertical,
      itemCount: widget.reels.length,
      onPageChanged: (i) => setState(() => _current = i),
      itemBuilder: (context, i) {
        final reel = widget.reels[i];
        return _ReelPage(
          // Anahtar: sayfa kimliği → controller'lar sayfaya bağlı yeniden kurulmaz.
          key: ValueKey(reel.id),
          reel: reel,
          isActive: visible && i == _current,
          onLike: widget.onLike == null ? null : () => widget.onLike!(reel),
          onComment: widget.onComment == null
              ? null
              : () => widget.onComment!(reel),
          onReport: widget.onReport == null || !reel.canModerate
              ? null
              : () => widget.onReport!(reel),
          onBlock: widget.onBlock == null || !reel.canModerate
              ? null
              : () => widget.onBlock!(reel),
          onDelete: widget.onDelete == null || !reel.isOwn
              ? null
              : () => widget.onDelete!(reel),
          onShare: () => _shareReel(context, reel),
        );
      },
    );
  }

  void _shareReel(BuildContext context, _Reel reel) {
    // shareService ProviderScope üzerinden okunur; burada Builder ihtiyacı yok
    // çünkü _ReelPage zaten ref taşımıyor → en yakın ConsumerWidget _ReelsView.
    final reader = ProviderScope.containerOf(context, listen: false);
    reader
        .read(shareServiceProvider)
        .shareText('${reel.meal}\n(${reel.reference})');
  }
}

/// Tek bir reel sayfası. videoUrl varsa gerçek video, yoksa 'still' görseli
/// (kırpılmadan sığdırılır), o da yoksa şablon gradyanı + Arapça + meal
/// (dürüst fallback).
class _ReelPage extends ConsumerStatefulWidget {
  const _ReelPage({
    super.key,
    required this.reel,
    required this.isActive,
    this.onLike,
    this.onShare,
    this.onComment,
    this.onReport,
    this.onBlock,
    this.onDelete,
  });

  final _Reel reel;
  final bool isActive;
  final VoidCallback? onLike;
  final VoidCallback? onShare;
  final VoidCallback? onComment;
  final VoidCallback? onReport;
  final VoidCallback? onBlock;
  final VoidCallback? onDelete;

  @override
  ConsumerState<_ReelPage> createState() => _ReelPageState();
}

class _ReelPageState extends ConsumerState<_ReelPage> {
  VideoPlayerController? _video;
  bool _initialized = false;
  bool _userPaused = false;
  bool _disposed = false;
  bool _showHeart = false; // çift dokun beğeni kalp animasyonu
  bool _saved = false; // bu oturumda koleksiyona kaydedildi mi (efemer)
  bool _immersive = false; // tam ekran: yalnız video + ilerleme çubuğu

  bool get _hasVideo =>
      widget.reel.videoUrl != null && widget.reel.videoUrl!.isNotEmpty;

  String? get _poster {
    final url = widget.reel.thumbnailUrl;
    return (url == null || url.isEmpty) ? null : url;
  }

  @override
  void initState() {
    super.initState();
    // BELLEK: controller yalnız GÖRÜNÜR sayfada kurulur. PageView sürükleme
    // sırasında komşu sayfaları da inşa eder; koşulsuz kurulsaydı aynı anda
    // 2-3 video decoder canlı kalır, kare düşerdi. Aynı anda tek controller.
    if (_hasVideo && widget.isActive) _initVideo();
  }

  Future<void> _initVideo() async {
    final url = widget.reel.videoUrl!;
    final c = VideoPlayerController.networkUrl(Uri.parse(url));
    _video = c;
    try {
      await c.initialize();
      // KİMLİK KONTROLÜ (her await sonrası): bu arada sayfa bırakılıp yerine
      // YENİ bir controller kurulmuş olabilir — hızlı ileri-geri kaydırma +
      // yavaş ağ, reels'te sık görülen bir birleşim. `_disposed`/`mounted`
      // bunu görmez, ikisi de hâlâ "canlı" der. Artık bizim değilsek kendi
      // kaynağımızı bırakıp sessizce çekiliyoruz (dispose idempotent).
      if (!identical(_video, c)) return await c.dispose();
      if (_disposed || !mounted) return;
      await c.setLooping(true);
      // Instagram gibi sessiz başlar; kullanıcı sessize-alma düğmesiyle açar.
      await c.setVolume(ref.read(reelsMutedProvider) ? 0 : 1);
      if (!identical(_video, c)) return await c.dispose();
      if (_disposed || !mounted) return;
      setState(() => _initialized = true);
      if (widget.isActive && !_userPaused) await c.play();
    } catch (_) {
      // Ağ/format hatası → dürüstçe poster/kompozisyon fallback'ine düş.
      // (Yutulan bir hata değil: kullanıcı fallback kompozisyonu görür.)
      //
      // Koşulsuz `_video = null` yazmak, o sırada _video'nun işaret ettiği
      // YENİ ve canlı controller'ın TEK referansını silerdi → native decoder
      // dispose edilmeden sızar (düşük RAM'li cihazda oturum başına birkaç
      // "hayalet" decoder = OOM riski). Bizim değilse dokunma.
      if (!identical(_video, c)) return await c.dispose();
      _video = null;
      await c.dispose();
      if (_disposed || !mounted) return;
      setState(() => _initialized = false);
    }
  }

  /// Controller'ı bırak — sayfa görünürlükten çıkınca ya da reel değişince.
  void _releaseVideo() {
    _video?.dispose();
    _video = null;
    _initialized = false;
    _userPaused = false;
  }

  @override
  void didUpdateWidget(covariant _ReelPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Aynı slota farklı videoUrl'li reel gelirse (liste invalidate sonrası):
    // eski controller'ı dispose edip yeniden kur — orphan controller kalmaz.
    // NOT: burada setState yok — didUpdateWidget'ı build zaten izler.
    if (oldWidget.reel.videoUrl != widget.reel.videoUrl) {
      _releaseVideo();
      if (_hasVideo && widget.isActive) _initVideo();
      return;
    }
    if (widget.isActive == oldWidget.isActive) return;
    if (widget.isActive) {
      // Sayfa görünür oldu → controller'ı şimdi kur (initState'te kurulmadı).
      if (_hasVideo && _video == null) _initVideo();
    } else {
      // Sayfa görünmez oldu → decoder'ı serbest bırak (pil + bellek) ve
      // arka plan müziğini durdur (bir sonraki sayfa kendi parçasını açar).
      _releaseVideo();
      ref.read(reelAudioServiceProvider).pause();
    }
  }

  /// Küratörlü arka plan müziğini sayfanın görünürlüğüyle senkronla.
  ///
  /// `build`ten çağrılır çünkü hem `isActive` hem `muted` değişimini izlemesi
  /// gerekiyor. Oynatıcı AYRI bir örnek (`reelAudioServiceProvider`) — akışı
  /// kaydırmak kullanıcının süren tilavetini öldürmez.
  void _syncBackgroundAudio(bool muted) {
    final url = widget.reel.audioUrl;
    final audio = ref.read(reelAudioServiceProvider);
    if (!widget.isActive || url == null || muted || _userPaused) {
      audio.pause();
      return;
    }
    audio.playUrl(
      url,
      title: widget.reel.reference.isEmpty
          ? 'Reels müziği'
          : widget.reel.reference,
    );
  }

  @override
  void dispose() {
    // Önce işaretle: devam eden _initVideo async'i disposed controller'a dokunmasın.
    _disposed = true;
    _video?.dispose();
    super.dispose();
  }

  /// "Yasin, 58" → ('Yasin', 58). Ayrıştırılamazsa null → künye tıklanamaz.
  static (String, int)? _parseReference(String reference) {
    final m = RegExp(r'^\s*(.+?)\s*,\s*(\d+)').firstMatch(reference);
    if (m == null) return null;
    return (m.group(1)!, int.parse(m.group(2)!));
  }

  /// Ayet künyesine dokunma → sureyi otoriter listeden çöz, okuyucuyu o ayete
  /// kaydırarak aç (Ayet Bulucu'daki `_openInReader` kalıbının aynısı).
  Future<void> _openReference() async {
    final parsed = _parseReference(widget.reel.reference);
    if (parsed == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final surahs = await ref.read(surahsProvider.future);
    final name = surahNameKey(parsed.$1);
    final hits = surahs.where((s) => surahNameKey(s.nameTr) == name);
    if (!mounted) return;
    if (hits.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Bu sûre okuyucuda bulunamadı.')),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            SurahReaderScreen(surah: hits.first, initialAyah: parsed.$2),
      ),
    );
  }

  void _togglePlay() {
    final c = _video;
    if (c == null || !_initialized) return;
    setState(() {
      if (c.value.isPlaying) {
        c.pause();
        _userPaused = true;
      } else {
        c.play();
        _userPaused = false;
      }
    });
  }

  /// Kaydet → ayeti Koleksiyonlar'a ekler (Günün Ayeti / Ayet Bul ile aynı
  /// depo). Hata yutulmaz: kullanıcı neden kaydedilmediğini görür.
  Future<void> _save() async {
    if (_saved) return;
    final reel = widget.reel;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(collectionsRepositoryProvider)
          .add(reference: reel.reference, arabic: reel.arabic, meal: reel.meal);
      if (!mounted) return;
      setState(() => _saved = true);
      messenger.showSnackBar(
        const SnackBar(content: Text('Koleksiyonlarına kaydedildi.')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Kaydedilemedi: $e')));
    }
  }

  /// Çift dokun → beğen + ortada kalp animasyonu (Instagram imza hareketi).
  void _onDoubleTap() {
    widget.onLike?.call();
    setState(() => _showHeart = true);
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _showHeart = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final reel = widget.reel;
    // Sessize-alma durumu global; değişince oynayan videoya anında uygula.
    final muted = ref.watch(reelsMutedProvider);
    // Arka plan müziği varken videonun KENDİ sesi susar: küratörlü parça
    // duyulsun, iki ses üst üste binmesin.
    if (_video != null && _initialized) {
      _video!.setVolume(muted || reel.audioUrl != null ? 0 : 1);
    }
    _syncBackgroundAudio(muted);

    return GestureDetector(
      onTap: _hasVideo ? _togglePlay : null,
      onDoubleTap: widget.onLike == null ? null : _onDoubleTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Arka plan: gerçek video (hazır) veya şablon kompozisyonu.
          RepaintBoundary(child: _background()),
          // Okunurluk için üst + alt scrim (tam ekranda da kalır: ilerleme
          // çubuğu ve süre okunmalı).
          const _BottomScrim(),
          // Çift dokun beğeni kalbi.
          if (_showHeart)
            const Center(
                  child: Icon(
                    PhosphorIconsFill.heart,
                    size: 110,
                    color: Colors.white,
                  ),
                )
                .animate()
                .scale(
                  duration: 300.ms,
                  curve: Curves.easeOutBack,
                  begin: const Offset(0.4, 0.4),
                  end: const Offset(1, 1),
                )
                .fadeIn(duration: 150.ms)
                .then(delay: 350.ms)
                .fadeOut(duration: 250.ms),
          // Alt-sol bilgi + sağ dikey aksiyonlar.
          _ReelOverlay(
            reel: reel,
            onLike: widget.onLike,
            onShare: widget.onShare,
            onComment: widget.onComment,
            onReport: widget.onReport,
            onBlock: widget.onBlock,
            onDelete: widget.onDelete,
            onOpenReference: _parseReference(reel.reference) == null
                ? null
                : _openReference,
            muted: muted,
            onToggleMute: () => ref.read(reelsMutedProvider.notifier).toggle(),
            // Kaydet yalnız künyesi olan reel'de anlamlı (koleksiyon kaydı künyeli).
            onSave: reel.reference.isEmpty ? null : _save,
            saved: _saved,
            video: _hasVideo && _initialized ? _video : null,
            immersive: _immersive,
            onToggleImmersive: () => setState(() => _immersive = !_immersive),
            showPlayIcon: _hasVideo && _initialized && _userPaused,
            subtitle:
                reel.mealCues.isNotEmpty &&
                    _hasVideo &&
                    _initialized &&
                    _video != null
                ? ReelSubtitle(
                    position: _video!,
                    cues: reel.mealCues,
                    style: reel.mealCueStyle,
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Widget _background() {
    if (_hasVideo && _initialized && _video != null) {
      return _VideoFill(video: _video!);
    }
    final poster = _poster;
    if (poster != null) {
      // Video posteri (ilk kare gelene kadar) VEYA 'still' reel'in kendisi.
      return _StillBackground(
        url: poster,
        fallback: _ReelComposition(reel: widget.reel),
      );
    }
    // Kompozisyon fallback (medya yok / yükleniyor / hata): şablon gradyanı.
    return _ReelComposition(
      reel: widget.reel,
      // videoUrl var ama henüz initialize değilse → "yükleniyor".
      loading: _hasVideo && !_initialized,
    );
  }
}

/// Reel videosu: ekran HER ZAMAN dolu, video hiç kırpılmaz.
///
/// Arkada aynı videonun ekranı kaplayan (cover) bulanık kopyası; önde video
/// genişliğe sığdırılmış hâlde. Video ekranın [shortFraction]'ından uzunsa
/// ÜSTE yaslanır (alttaki boşlukta bulanık kopya görünür); daha kısaysa
/// (yatay video) ORTALANIR, üstte ve altta bulanık kopya kalır. Aynı
/// controller iki `VideoPlayer`a verilir — ikisi aynı dokuyu (texture)
/// gösterir, ikinci bir decoder AÇILMAZ.
@visibleForTesting
class VideoFillLayout {
  const VideoFillLayout._();

  /// Genişliğe sığan yükseklik ekranın bu kesrinden kısaysa ortalanır.
  static const double shortFraction = 0.6;

  static Alignment alignmentFor({
    required double aspectRatio,
    required Size screen,
  }) {
    final fittedHeight = screen.width / aspectRatio;
    return fittedHeight < screen.height * shortFraction
        ? Alignment.center
        : Alignment.topCenter;
  }
}

class _VideoFill extends StatelessWidget {
  const _VideoFill({required this.video});
  final VideoPlayerController video;

  @override
  Widget build(BuildContext context) {
    final value = video.value;
    final ar = value.aspectRatio;
    return LayoutBuilder(
      builder: (context, box) => Stack(
        fit: StackFit.expand,
        children: [
          // Bulanık dolgu: ekranı kaplar (kırpılabilir, yalnız zemin).
          ColoredBox(
            color: AppColors.mediaLetterbox,
            child: ClipRect(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: FittedBox(
                  fit: BoxFit.cover,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                    width: value.size.width,
                    height: value.size.height,
                    child: VideoPlayer(video),
                  ),
                ),
              ),
            ),
          ),
          // Bulanığı çok hafif karart: asıl video ayrışsın ama bulanık kopya
          // GÖRÜNÜR kalsın (0x40 + koyu scrim onu yeşil bir düz alana
          // çeviriyordu).
          const ColoredBox(color: Color(0x1A000000)),
          Align(
            alignment: VideoFillLayout.alignmentFor(
              aspectRatio: ar,
              screen: box.biggest,
            ),
            // Alt ve üst kenar ~48 px'te bulanık kopyaya yumuşakça erir;
            // keskin bir "kesim" çizgisi kalmaz.
            child: AspectRatio(
              aspectRatio: ar,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 48 / rect.height, 1 - 48 / rect.height, 1],
                  colors: const [
                    Color(0x00FFFFFF),
                    Color(0xFFFFFFFF),
                    Color(0xFFFFFFFF),
                    Color(0x00FFFFFF),
                  ],
                ).createShader(rect),
                child: VideoPlayer(video),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tam ekran görsel arka plan (stüdyo 'still' reel'i veya video posteri).
///
/// Görsel KIRPILMAZ ([BoxFit.contain]): 9:16 stüdyo görseli uzun iPhone
/// ekranında iki yandan kesilirdi. Boşluk, videonun letterbox'ıyla aynı zemin
/// ([AppColors.mediaLetterbox]) ile dolar. Hareket/ölçek animasyonu yok —
/// büyüyen görsel kırpmayı geri getirirdi. Görsel yüklenemezse dürüstçe
/// [fallback] kompozisyona düşer — boş siyah ekran gösterilmez.
class _StillBackground extends StatelessWidget {
  const _StillBackground({required this.url, required this.fallback});

  final String url;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.mediaLetterbox,
      child: Image.network(
        url,
        fit: BoxFit.contain,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (context, error, stack) => fallback,
      ),
    );
  }
}

/// Video olmayan reel için tam ekran kompozisyon: gradyan + RTL Arapça + meal
/// + "Video hazırlanıyor" / "Yükleniyor" rozeti. Asla boş/bozuk görünmez.
/// Reels açıklaması — 2 satırda kırpılır, dokununca 8 satıra açılır.
///
/// "…devamı" affordance'ı YALNIZ metin gerçekten taşıyorsa gösterilir
/// (`TextPainter.didExceedMaxLines`); kısa bir açıklamada tıklayacak bir şey
/// yokken "devamı" yazmak kullanıcıya yalan söylerdi.
///
/// Genişleme EFEMER bir UI durumu — sayfa değişince sıfırlanması DOĞRU
/// davranış, bu yüzden Notifier'a taşımak gereksiz soyutlama olurdu.
///
/// Renk: bu katman her zaman koyu bir yüzeyin (video / koyu şablon gradyanı +
/// `_BottomScrim`) üstünde durur → tema DÖNEN roller (`cream`/`muted`)
/// kullanılamaz, sabit `onMedia`/`gold` kullanılır.
@visibleForTesting
class ReelCaption extends StatefulWidget {
  const ReelCaption({super.key, required this.text});
  final String text;

  static const int collapsedLines = 2;
  static const int expandedLines = 8;

  @override
  State<ReelCaption> createState() => _ReelCaptionState();
}

class _ReelCaptionState extends State<ReelCaption> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.body(
      size: 14.5,
      color: AppColors.onMedia,
    ).copyWith(shadows: kReelTextShadow);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: ReelCaption.collapsedLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        painter.dispose();

        final body = Text(
          widget.text,
          key: const Key('reel_caption_text'),
          maxLines: _expanded
              ? ReelCaption.expandedLines
              : ReelCaption.collapsedLines,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
        if (!overflows) return body;

        return Semantics(
          button: true,
          label: _expanded
              ? 'Açıklamayı kısalt'
              : 'Açıklamanın devamını göster',
          child: GestureDetector(
            key: const Key('reel_caption_toggle'),
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _expanded = !_expanded),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                body,
                const SizedBox(height: 2),
                Text(
                  _expanded ? 'daha az' : '…devamı',
                  style: AppTypography.body(
                    size: 13,
                    weight: FontWeight.w600,
                    color: AppColors.gold,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ReelComposition extends StatelessWidget {
  const _ReelComposition({required this.reel, this.loading = false});
  final _Reel reel;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: reel.template.colors,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(28, 60, 28, 120),
      // Şablon gradyanlarının (kTemplates) HEPSİ koyudur; bu yüzden buradaki
      // metin tema DÖNMEYEN rollerle yazılır. `arabicStyle`ın varsayılanı
      // `goldInk`, gövde metni ise `cream`di — ikisi de açık temada koyulaşıp
      // koyu gradyan üstünde okunamaz hale geliyordu.
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (reel.arabic.isNotEmpty)
            Directionality(
              textDirection: TextDirection.rtl,
              child: Text(
                reel.arabic,
                textAlign: TextAlign.center,
                style: arabicStyle(size: 30, color: AppColors.leafOnMedia),
              ),
            ),
          if (reel.meal.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              reel.meal,
              textAlign: TextAlign.center,
              // Sınırsızdı: uzun bir meal `Column`u taşırıyordu (latent
              // overflow — kompozisyon sabit yükseklikli bir karede çizilir).
              maxLines: 10,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.body(size: 17, color: AppColors.onMedia),
            ),
          ],
          // Rozet YALNIZ yüklenirken. Eskiden burada "Video hazırlanıyor"
          // yazıyordu; gerçek video render'ı kapsam dışı olduğu için bu artık
          // yanıltıcı bir vaat olurdu — kompozisyonun kendisi nihai içeriktir.
          if (loading) ...[
            const SizedBox(height: 22),
            const _ReelBadge(
              icon: PhosphorIconsRegular.hourglassHigh,
              label: 'Yükleniyor',
            ),
          ],
        ],
      ),
    );
  }
}

/// Küçük altın rozet (dürüst durum etiketi).
class _ReelBadge extends StatelessWidget {
  const _ReelBadge({
    super.key,
    required this.icon,
    required this.label,
    this.semanticsLabel,
  });
  final IconData icon;
  final String label;

  /// Ekran okuyucuya bildirilen tam cümle (rozet metni kısaltılmış olabilir).
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticsLabel ?? label,
      excludeSemantics: semanticsLabel != null,
      child: _pill(),
    );
  }

  Widget _pill() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.goldFaint,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.gold),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.gold),
          const SizedBox(width: 6),
          Text(
            label,
            style: AppTypography.body(
              size: 12,
              weight: FontWeight.w600,
              color: AppColors.gold,
            ),
          ),
        ],
      ),
    );
  }
}

/// Alt karartma gradyanı — overlay metnini okunur kılar.
class _BottomScrim extends StatelessWidget {
  const _BottomScrim();
  @override
  Widget build(BuildContext context) {
    // Üstte başlık için hafif karartma, altta zümrüt tonlu derin geçiş
    // (premium tasarım: yazı + aksiyonlar yeşil bir sisin içinden okunur).
    return const IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            // Alt yarı hafif: videonun bulanık kopyası görünür kalsın; metin
            // okunurluğu için yalnız en alt şerit yoğunlaşır.
            stops: [0, 0.14, 0.62, 0.88, 1],
            colors: [
              Color(0x73000000),
              Color(0x00000000),
              Color(0x00000000),
              Color(0x59000000),
              Color(0x99000000),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reels video altyazısı: [MealSubtitleOverlay] içerik kadar yer kaplar (aktif
/// cue yokken 0 yükseklik), sola hizalanır; sığmazsa kırpılmaz, ekran
/// yüksekliğinin %30'u tavanına kadar ölçeklenip küçülür. Sabit 16/20/22 pt'lik
/// uzun bir altyazı, tavan olmadan videoyu örter ve sol-alt sütunu ekranın
/// dışına iterdi. ([FittedMealSubtitle] Meal Düzenle'ye özeldir: tavanı hep
/// doldurur ve ortalar.)
@visibleForTesting
class ReelSubtitle extends StatelessWidget {
  const ReelSubtitle({
    super.key,
    required this.position,
    required this.cues,
    required this.style,
  });

  final ValueListenable<VideoPlayerValue> position;
  final List<MealCue> cues;
  final MealCueStyle style;

  /// Ekran yüksekliğinin en çok bu kesri.
  static const double maxHeightFraction = 0.3;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * maxHeightFraction,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.bottomLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: box.maxWidth),
          child: MealSubtitleOverlay(
            position: position,
            cues: cues,
            style: style,
          ),
        ),
      ),
    ),
  );
}

const _surahKeyFold = {
  'ı': 'i', 'â': 'a', 'î': 'i', 'û': 'u', //
  'ç': 'c', 'ğ': 'g', 'ö': 'o', 'ş': 's', 'ü': 'u',
};

/// Sure adı eşleştirme anahtarı. Künye sunucuda ASCII ("Fatiha", "Tahrim",
/// "Al-i Imran" — `matcher.ts` SURAH_NAMES), uygulama tohumunda şapkalı
/// ("Fâtiha", "Tahrîm", "Âl-i İmrân") yazılır; yalnız İ/I katlamak 114 surenin
/// 75'ini eşleştirmiyordu. Önce Türkçe küçültme (`toLowerCase` tek başına 'İ'
/// için birleşik nokta üretir), sonra harf katlama, sonra [a-z0-9] dışı atılır.
/// Tohumdaki parantezli takma ad ("Mü'min (Gâfir)", "Tebbet (Mesed)") atılır:
/// künye yalnız ana adı taşır.
@visibleForTesting
String surahNameKey(String s) {
  var k = s
      .replaceAll(RegExp(r'\(.*?\)'), '')
      .replaceAll('İ', 'i')
      .replaceAll('I', 'ı')
      .toLowerCase();
  _surahKeyFold.forEach((from, to) => k = k.replaceAll(from, to));
  return k.replaceAll(RegExp('[^a-z0-9]'), '');
}

/// Reel açıklama metni: boşsa meal'e düşer — ama cue'lu reel'de altyazı zaten
/// meali gösterir, sabit meal ikinci kez basılmaz.
@visibleForTesting
String reelCaptionText({
  required String caption,
  required String meal,
  required bool hasCues,
}) => caption.isNotEmpty ? caption : (hasCues ? '' : meal);

/// Video üstü metin gölgesi: scrim hafif tutulduğu için (alttaki bulanık
/// kopya görünsün) açık renkli karelerde ad/açıklama okunur kalsın.
const kReelTextShadow = [
  Shadow(color: Color(0xB3000000), blurRadius: 8),
  Shadow(color: Color(0x66000000), blurRadius: 2, offset: Offset(0, 1)),
];

/// Reel üstündeki bilgi + aksiyon katmanı (sol-alt + sağ dikey + alt ilerleme).
///
/// Premium tasarım (2026-11-18): cam (blur) yuvarlak aksiyonlar, yeşil halkalı
/// avatar + "Takip Et", kitap ikonlu künye çipi, sürüklenebilir yeşil ilerleme
/// çubuğu + süre + tam ekran. Bildir/Engelle/Sil BİLEREK raydaki etiketli
/// butonlar olarak kalır ("⋯" menüsüne gömülmez): App Store Guideline 1.2
/// inceleme notunda böyle beyan edildi.
class _ReelOverlay extends StatelessWidget {
  const _ReelOverlay({
    required this.reel,
    this.onLike,
    this.onShare,
    this.onComment,
    this.onReport,
    this.onBlock,
    this.onDelete,
    this.onOpenReference,
    this.onSave,
    this.saved = false,
    this.video,
    this.immersive = false,
    this.onToggleImmersive,
    this.muted = true,
    this.onToggleMute,
    this.showPlayIcon = false,
    this.subtitle,
  });

  final _Reel reel;
  final VoidCallback? onLike;
  final VoidCallback? onShare;
  final VoidCallback? onComment;
  final VoidCallback? onReport;
  final VoidCallback? onBlock;
  final VoidCallback? onDelete;

  /// Ayet künyesine dokunulunca okuyucuyu açar. Künye ayrıştırılamıyorsa null
  /// → chip tıklanamaz görünür (yalnız renkle değil, etkileşimle de ayrışır).
  final VoidCallback? onOpenReference;

  /// Koleksiyona kaydet; null → buton gizli (künyesiz reel).
  final VoidCallback? onSave;
  final bool saved;

  /// Hazır video oynatıcısı; null → ilerleme satırı yok (durağan reel).
  final VideoPlayerController? video;

  /// Tam ekran: aksiyon rayı + bilgi sütunu gizlenir, ilerleme satırı kalır.
  final bool immersive;
  final VoidCallback? onToggleImmersive;
  final bool muted;
  final VoidCallback? onToggleMute;
  final bool showPlayIcon;

  /// Zaman kodlu altyazı; doluysa sol-alt sütunun ilk çocuğu.
  final Widget? subtitle;

  /// Güvenli alan: üstte ses tuşu ve "Onay bekliyor" rozeti durum çubuğunun
  /// altında kalmasın; altta (HomeShell.extendBody) içerik alt menünün
  /// arkasına düşmesin. Ortadaki duraklatma ikonu SafeArea DIŞINDA: çift-dokun
  /// kalbi gibi ekranın gerçek ortasında dursun.
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (showPlayIcon)
        const Center(
          child: Icon(
            PhosphorIconsFill.play,
            size: 56,
            color: Colors.white70,
          ),
        ),
      SafeArea(child: _stack(context)),
    ],
  );

  Widget _stack(BuildContext context) {
    final captionText = reelCaptionText(
      caption: reel.caption,
      meal: reel.meal,
      hasCues: reel.mealCues.isNotEmpty,
    );
    final v = video;
    // İlerleme satırının kapladığı yer: aksiyonlar ve bilgi sütunu bunun üstünde.
    final bottomInset = v == null ? 16.0 : 52.0;
    return Stack(
      children: [
        // Sol üst: moderasyon şeffaflığı — bekleyen içerik yalnız yazarına görünür.
        if (reel.isPending)
          const Positioned(
            left: 14,
            top: 14,
            child: Tooltip(
              message: 'Onay bekliyor — yalnız sana görünür',
              child: _ReelBadge(
                key: Key('reel_pending_badge'),
                icon: PhosphorIconsRegular.hourglassHigh,
                label: 'Onay bekliyor',
                semanticsLabel:
                    'Bu içerik onay bekliyor, yalnız sana görünür yayında değil',
              ),
            ),
          ),
        // Sağ üst: sessize alma (yalnız gerçek video reel'lerinde anlamlı).
        if (onToggleMute != null)
          Positioned(
            right: 14,
            top: 14,
            child: _MuteButton(muted: muted, onTap: onToggleMute!),
          ),
        if (!immersive) ...[
          Positioned(right: 12, bottom: bottomInset + 8, child: _actionRail()),
          Positioned(
            left: 16,
            right: 88,
            bottom: bottomInset,
            child: _infoColumn(captionText),
          ),
        ],
        if (v != null)
          Positioned(
            left: 16,
            right: 6,
            bottom: 4,
            child: _ReelProgressRow(
              video: v,
              immersive: immersive,
              onToggleImmersive: onToggleImmersive,
            ),
          ),
      ],
    );
  }

  Widget _actionRail() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      _ActionButton(
        icon: reel.liked ? PhosphorIconsFill.heart : PhosphorIconsRegular.heart,
        color: reel.liked ? const Color(0xFFFF5A6E) : Colors.white,
        // Bulut: gerçek sayı; küratörlük: sayı yok (dürüstlük).
        label: reel.likeCount?.toString(),
        tooltip: reel.liked ? 'Beğeniyi geri al' : 'Beğen',
        onTap: onLike,
      ),
      // Yorum: yalnız gerçek (bulut) gönderilerde; küratörlükte yorumlanamaz.
      if (onComment != null)
        _ActionButton(
          icon: PhosphorIconsRegular.chatCircle,
          color: Colors.white,
          label: reel.commentCount?.toString(),
          tooltip: 'Yorumlar',
          onTap: onComment,
        ),
      _ActionButton(
        icon: PhosphorIconsFill.shareFat,
        color: Colors.white,
        tooltip: 'Paylaş',
        onTap: onShare,
      ),
      if (onSave != null)
        _ActionButton(
          key: const Key('reel_save_action'),
          icon: saved
              ? PhosphorIconsFill.bookmarkSimple
              : PhosphorIconsRegular.bookmarkSimple,
          color: saved ? AppColors.leafOnMedia : Colors.white,
          tooltip: saved ? 'Kaydedildi' : 'Koleksiyona kaydet',
          onTap: onSave,
        ),
      if (onReport != null)
        _ActionButton(
          icon: PhosphorIconsRegular.flag,
          color: Colors.white,
          label: 'Bildir',
          tooltip: 'Bu içeriği bildir',
          onTap: onReport,
        ),
      if (onBlock != null)
        _ActionButton(
          icon: PhosphorIconsRegular.userMinus,
          color: Colors.white,
          label: 'Engelle',
          tooltip: 'Kullanıcıyı engelle',
          onTap: onBlock,
        ),
      // Kendi içeriği → Sil (yıkıcı; onay diyalogu çağıranda).
      if (onDelete != null)
        _ActionButton(
          key: const Key('reel_delete_action'),
          icon: PhosphorIconsRegular.trash,
          color: Colors.white,
          label: 'Sil',
          tooltip: 'Bu reel’i sil',
          onTap: onDelete,
        ),
    ],
  );

  // Bu katmanın TAMAMI daima koyu bir yüzeyin (video / koyu şablon gradyanı +
  // `_BottomScrim`) üstünde durur → tema DÖNEN metin rolleri (`cream`/`muted`)
  // kullanılamaz; sabit `onMedia` / `leafOnMedia` kullanılır.
  Widget _infoColumn(String captionText) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (subtitle != null) ...[subtitle!, const SizedBox(height: 12)],
      Row(
        children: [
          _ReelAvatar(reel: reel),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              reel.isCuration
                  ? 'Günün Seçkileri'
                  : (reel.authorName ?? 'Kullanıcı'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.body(
                size: 15,
                weight: FontWeight.w700,
                color: AppColors.onMedia,
              ).copyWith(shadows: kReelTextShadow),
            ),
          ),
          // Takip: yalnız başkasının bulut içeriğinde.
          if (reel.canModerate && reel.authorId != null) ...[
            const SizedBox(width: 10),
            _FollowPill(userId: reel.authorId!),
          ],
        ],
      ),
      if (captionText.isNotEmpty) ...[
        const SizedBox(height: 10),
        ReelCaption(text: captionText),
      ],
      if (reel.reference.isNotEmpty) ...[
        const SizedBox(height: 10),
        _ReferenceChip(reference: reel.reference, onTap: onOpenReference),
      ],
    ],
  );
}

/// Yazar avatarı: yeşil halka + koyu iç daire (küratörlükte kitap ikonu).
class _ReelAvatar extends StatelessWidget {
  const _ReelAvatar({required this.reel});
  final _Reel reel;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      padding: const EdgeInsets.all(2),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: AppColors.leafGradient,
      ),
      child: CircleAvatar(
        backgroundColor: const Color(0xFF0B2A17),
        child: reel.isCuration
            ? const Icon(
                PhosphorIconsRegular.bookOpen,
                color: AppColors.leafOnMedia,
                size: 16,
              )
            : Text(
                reel.authorInitial ?? '?',
                style: AppTypography.body(
                  size: 13.5,
                  weight: FontWeight.w700,
                  color: AppColors.leafOnMedia,
                ),
              ),
      ),
    );
  }
}

/// "Takip Et" hap düğmesi. Başlangıç durumu sunucudan okunur (yoksa "Takip
/// Et" kalır); dokunuş iyimser — `ProfileRepository` hataları zaten yutar,
/// bu yüzden durum bir sonraki açılışta sunucu gerçeğiyle yeniden kurulur.
class _FollowPill extends ConsumerStatefulWidget {
  const _FollowPill({required this.userId});
  final String userId;

  @override
  ConsumerState<_FollowPill> createState() => _FollowPillState();
}

class _FollowPillState extends ConsumerState<_FollowPill> {
  bool _following = false;
  bool _busy = false;

  String? get _myId =>
      ref.read(supabaseGatewayProvider).client?.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    final me = _myId;
    if (me == null) return;
    ref.read(profileRepositoryProvider).isFollowing(me, widget.userId).then((
      v,
    ) {
      if (mounted) setState(() => _following = v);
    });
  }

  Future<void> _toggle() async {
    if (_busy || _myId == null) return;
    final next = !_following;
    setState(() {
      _busy = true;
      _following = next;
    });
    final repo = ref.read(profileRepositoryProvider);
    await (next ? repo.follow(widget.userId) : repo.unfollow(widget.userId));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: _following ? 'Takibi bırak' : 'Takip et',
      excludeSemantics: true,
      // Görsel hap küçük (≈28 px); dikey dolgu dokunma hedefini 44'e tamamlar.
      child: GestureDetector(
        key: const Key('reel_follow_pill'),
        onTap: _toggle,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: AnimatedContainer(
            duration: AppDurations.fast,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
            decoration: BoxDecoration(
              color: _following ? const Color(0x33FFFFFF) : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: _following ? Colors.white54 : AppColors.leafOnMedia,
                width: 1.2,
              ),
            ),
            child: Text(
              _following ? 'Takipte' : 'Takip Et',
              style: AppTypography.body(
                size: 12,
                weight: FontWeight.w600,
                color: AppColors.onMedia,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Fâtiha, 2" → "Fâtiha Suresi, 2. Ayet". Ayrıştırılamazsa olduğu gibi.
@visibleForTesting
String reelReferenceLabel(String reference) {
  final m = RegExp(r'^\s*(.+?)\s*,\s*(\d+)\s*$').firstMatch(reference);
  if (m == null) return reference;
  return '${m.group(1)} Suresi, ${m.group(2)}. Ayet';
}

/// Künye çipi: koyu cam hap + kitap ikonu + (dokunulabilirse) ok.
class _ReferenceChip extends StatelessWidget {
  const _ReferenceChip({required this.reference, this.onTap});
  final String reference;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: onTap == null ? reference : '$reference — okuyucuda aç',
      excludeSemantics: true,
      // Görsel hap 32 px; dış dikey dolgu dokunma hedefini 44'e tamamlar.
      child: GestureDetector(
        key: const Key('reel_reference_chip'),
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: DecoratedBox(
            decoration: const ShapeDecoration(
              color: Color(0x4D000000),
              shape: StadiumBorder(side: BorderSide(color: Color(0x26FFFFFF))),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    PhosphorIconsRegular.bookOpen,
                    size: 15,
                    color: AppColors.leafOnMedia,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      reelReferenceLabel(reference),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body(
                        size: 12.5,
                        weight: FontWeight.w500,
                        color: AppColors.onMedia,
                      ),
                    ),
                  ),
                  if (onTap != null) ...[
                    const SizedBox(width: 2),
                    const Icon(
                      PhosphorIconsRegular.caretRight,
                      size: 14,
                      color: AppColors.onMedia,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "0:24 / 2:58" biçimi (saat varsa "1:02:03").
@visibleForTesting
String reelTimeLabel(Duration d) {
  final s = d.inSeconds % 60;
  final m = d.inMinutes % 60;
  final h = d.inHours;
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
}

/// Alt satır: sürüklenebilir yeşil ilerleme + süre + tam ekran düğmesi.
class _ReelProgressRow extends StatelessWidget {
  const _ReelProgressRow({
    required this.video,
    required this.immersive,
    this.onToggleImmersive,
  });

  final VideoPlayerController video;
  final bool immersive;
  final VoidCallback? onToggleImmersive;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: video,
      builder: (context, v, _) {
        final total = v.duration.inMilliseconds;
        final pos = v.position.inMilliseconds.clamp(0, total);
        return Row(
          children: [
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.5,
                  activeTrackColor: AppColors.leafOnMedia,
                  inactiveTrackColor: const Color(0x4DFFFFFF),
                  thumbColor: Colors.white,
                  overlayColor: const Color(0x336CCB45),
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5.5,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 16,
                  ),
                  trackShape: const RoundedRectSliderTrackShape(),
                  padding: EdgeInsets.zero,
                ),
                child: Slider(
                  key: const Key('reel_progress_slider'),
                  value: total == 0 ? 0 : pos / total,
                  onChanged: total == 0
                      ? null
                      : (f) => video.seekTo(
                          Duration(milliseconds: (f * total).round()),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '${reelTimeLabel(v.position)} / ${reelTimeLabel(v.duration)}',
              style: AppTypography.body(
                size: 13,
                weight: FontWeight.w500,
                color: AppColors.onMedia,
              ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            IconButton(
              onPressed: onToggleImmersive,
              tooltip: immersive ? 'Tam ekrandan çık' : 'Tam ekran',
              icon: Icon(
                immersive
                    ? PhosphorIconsRegular.cornersIn
                    : PhosphorIconsRegular.cornersOut,
                color: Colors.white,
                size: 20,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Raydaki minimal aksiyon: 44 px cam (blur) daire + altında küçük etiket.
class _ActionButton extends StatelessWidget {
  const _ActionButton({
    super.key,
    required this.icon,
    required this.color,
    this.label,
    this.tooltip,
    this.onTap,
  });
  final IconData icon;
  final Color color;
  final String? label;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final circle = ClipOval(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Material(
          color: const Color(0x33000000),
          shape: const CircleBorder(side: BorderSide(color: Color(0x1AFFFFFF))),
          child: InkWell(
            onTap: onTap,
            child: SizedBox.square(
              dimension: 44,
              child: Icon(icon, color: color, size: 22),
            ),
          ),
        ),
      ),
    );
    final button = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        tooltip == null ? circle : Tooltip(message: tooltip!, child: circle),
        if (label != null) ...[
          const SizedBox(height: 3),
          Text(
            label!,
            maxLines: 1,
            style: AppTypography.body(
              size: 11,
              weight: FontWeight.w600,
              color: Colors.white,
            ).copyWith(shadows: kReelTextShadow),
          ),
        ],
      ],
    );
    return Padding(padding: const EdgeInsets.only(top: 12), child: button);
  }
}

/// Reels sessize-alma düğmesi — yarı saydam yuvarlak, hoparlör ikonu.
class _MuteButton extends StatelessWidget {
  const _MuteButton({required this.muted, required this.onTap});
  final bool muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0x55000000),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(
            muted ? PhosphorIconsRegular.speakerSlash : PhosphorIconsRegular.speakerHigh,
            color: Colors.white,
            size: 22,
          ),
        ),
      ),
    );
  }
}

// ── Yorumlar Sheet ─────────────────────────────────────────────────────────────

/// Bir gönderinin/reel'in yorumları — liste + giriş alanı. Yorum tablosu deploy
/// edilmemişse boş liste döner (graceful), gönderim sessizce no-op olur.
class CommentsSheet extends ConsumerStatefulWidget {
  const CommentsSheet({super.key, required this.postId});
  final String postId;

  @override
  ConsumerState<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<CommentsSheet> {
  final _controller = TextEditingController();
  late Future<List<Comment>> _future;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _future = ref.read(socialRepositoryProvider).fetchComments(widget.postId);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _reload() {
    setState(() {
      _future = ref.read(socialRepositoryProvider).fetchComments(widget.postId);
    });
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref.read(socialRepositoryProvider).addComment(widget.postId, text);
      _controller.clear();
      if (!mounted) return;
      _reload();
      // Reels yorum sayacı güncellensin.
      ref.invalidate(cloudReelsProvider);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Kendi yorumunu sil — yıkıcı işlem, önce onay diyalogu. Hata yutulmaz.
  Future<void> _deleteComment(Comment comment) async {
    final confirmed = await _confirmModeration(
      context,
      title: 'Yorumu sil',
      message: 'Bu yorum kalıcı olarak silinecek. Emin misiniz?',
      confirmLabel: 'Sil',
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(socialRepositoryProvider).deleteComment(comment.id);
      if (!mounted) return;
      _reload();
      ref.invalidate(cloudReelsProvider);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Silinemedi: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final myId = ref
        .watch(supabaseGatewayProvider)
        .client
        ?.auth
        .currentUser
        ?.id;
    return Padding(
      padding: EdgeInsets.only(bottom: sheetBottomPadding(context, 0)),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.92,
        builder: (context, scrollController) {
          // Tutamak temadan (`showDragHandle`) gelir; burada ikinci kez
          // çiziliyordu.
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Row(
                  children: [
                    Text(
                      'Yorumlar',
                      style: AppTypography.body(
                        size: 16,
                        weight: FontWeight.w600,
                        color: AppColors.cream,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: FutureBuilder<List<Comment>>(
                  future: _future,
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final comments = snap.data ?? const <Comment>[];
                    if (comments.isEmpty) {
                      return const EmptyState(
                        icon: PhosphorIconsRegular.chatCircle,
                        message: 'Henüz yorum yok.\nİlk yorumu sen yaz.',
                      );
                    }
                    return ListView.builder(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      itemCount: comments.length,
                      itemBuilder: (context, i) {
                        final comment = comments[i];
                        final isOwn = myId != null && comment.authorId == myId;
                        return _CommentTile(
                          comment: comment,
                          // Kendi yorumunda yalnız Sil; başkasında Bildir/Engelle.
                          onDelete: isOwn
                              ? () => _deleteComment(comment)
                              : null,
                          onReport: isOwn
                              ? null
                              : () => _reportContent(
                                  context,
                                  ref,
                                  targetId: comment.id,
                                  isComment: true,
                                ),
                          onBlock: isOwn
                              ? null
                              : () async {
                                  if (await _blockAuthor(
                                    context,
                                    ref,
                                    comment.authorId,
                                  )) {
                                    _reload();
                                  }
                                },
                        );
                      },
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          style: AppTypography.body(
                            size: 14,
                            color: AppColors.cream,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Yorum yaz…',
                            hintStyle: AppTypography.body(
                              size: 14,
                              color: AppColors.muted,
                            ),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: _sending ? null : _send,
                        icon: _sending
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.goldInk,
                                ),
                              )
                            : Icon(
                                PhosphorIconsFill.paperPlaneRight,
                                color: AppColors.goldInk,
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    this.onReport,
    this.onBlock,
    this.onDelete,
  });
  final Comment comment;
  final VoidCallback? onReport;
  final VoidCallback? onBlock;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: AppColors.goldFaint,
            child: Text(
              comment.authorName.isNotEmpty
                  ? comment.authorName.characters.first
                  : '?',
              style: AppTypography.body(
                size: 13,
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
                  comment.authorName,
                  style: AppTypography.body(
                    size: 13.5,
                    weight: FontWeight.w600,
                    color: AppColors.cream,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  comment.body,
                  style: AppTypography.body(size: 14, color: AppColors.cream2),
                ),
              ],
            ),
          ),
          if (onReport != null || onBlock != null || onDelete != null)
            _ModerationMenuButton(
              key: const Key('comment_menu'),
              onReport: onReport,
              onBlock: onBlock,
              onDelete: onDelete,
            ),
        ],
      ),
    );
  }
}

// ── Reel Paylaşma Sheet ───────────────────────────────────────────────────────

/// Yeni reel paylaşma sayfası — galeriden dikey bir video (mp4). Serbest
/// fotoğraf yükleme yoktur; akış tek biçimdir (bkz. [FeedPost.kind]).
///
/// Stüdyo çıktısı ARTIK buradan geçmez: stüdyo kendi içeriğini (görsel ya da
/// video arka planlı ayet kartı) doğrudan yayınlar. Eskiden PNG geçici dizine
/// yazılıp burada `ayet_*.png` diye taranıyordu — o dolambaç kaldırıldı.
///
/// Medya [ISocialRepository.uploadPostMedia] ile yüklenir, `feed_posts`
/// tablosuna repository üzerinden kaydedilir. Her yeni içerik 'pending' başlar.
class CreatePostSheet extends ConsumerStatefulWidget {
  const CreatePostSheet({super.key});

  @override
  ConsumerState<CreatePostSheet> createState() => _CreatePostSheetState();
}

class _CreatePostSheetState extends ConsumerState<CreatePostSheet> {
  final _captionController = TextEditingController();
  final _picker = ImagePicker();

  /// Seçili video. null → henüz medya seçilmedi (yayınlanamaz).
  File? _selectedMedia;

  /// Telif beyanı (App Store Guideline 5.2.3) — onaylanmadan yayın yapılamaz.
  bool _rightsAccepted = false;
  bool _uploading = false;

  /// Yayın sonrası onay kuyruğu bilgilendirmesi gösteriliyor mu?
  bool _published = false;

  static const _rightsLabel =
      'Bu içeriğin bana ait olduğunu veya paylaşma hakkım olduğunu onaylıyorum.';

  bool get _canPublish =>
      !_uploading && _selectedMedia != null && _rightsAccepted;

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  Future<void> _pickVideo() async {
    final file = await _picker.pickVideo(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    final picked = File(file.path);
    // BOYUT KAPISI — seçimin hemen ardından, kullanıcı başlık yazmadan önce.
    // `_publish` videoyu `readAsBytes()` ile TAMAMEN belleğe alıyor: birkaç
    // yüz MB'lık bir galeri videosu düşük RAM'li cihazda OOM ile uygulamayı
    // düşürür, mobil veride kullanıcı farkında olmadan yükleme yapar.
    // Ayet Bulucu video yolundaki (`backend_repositories.dart:902`) aynı
    // sınırı kullanıyoruz — iki yol farklı sınır uygularsa biri anlamsız olur.
    // `lengthSync` bilinçli: tek bir stat() çağrısı mikrosaniyeler sürer, ekstra
    // bir async sıçraması kadar bile maliyeti yok — ve kodu await'siz tutar.
    if (picked.lengthSync() > kAyahVideoMaxBytes) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Video çok büyük (en fazla 20 MB). Daha kısa bir video seç.',
          ),
        ),
      );
      return;
    }
    if (!mounted) return;
    setState(() => _selectedMedia = picked);
  }

  void _clearMedia() => setState(() => _selectedMedia = null);

  Future<void> _publish() async {
    if (!ref.read(isSignedInProvider)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Giriş yapmanız gerekiyor')));
      return;
    }
    final media = _selectedMedia;
    if (media == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Paylaşmak için bir video seçin.')),
      );
      return;
    }
    // Telif kapısı butonda zaten kilitli; burada da dursun — buton koşulu
    // ileride değişirse kural sessizce kalkmasın (StudioScreen ile aynı kalıp).
    if (!_rightsAccepted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Yayınlamak için telif beyanını onaylayın.'),
        ),
      );
      return;
    }
    setState(() => _uploading = true);
    try {
      final repo = ref.read(socialRepositoryProvider);
      // Boyut kapısı `uploadPostMedia` içinde (tek yer) — seçim ile yayın
      // arasında dosya değişse bile orada yakalanır.
      final mediaUrl = await repo.uploadPostMedia(
        await media.readAsBytes(),
        isVideo: true,
      );
      final caption = _captionController.text.trim();
      await repo.createPost(
        reference: '',
        arabic: '',
        meal: caption,
        caption: caption,
        kind: 'video',
        videoUrl: mediaUrl,
      );
      ref.invalidate(cloudReelsProvider);
      if (mounted) setState(() => _published = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Hata: $e')));
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, sheetBottomPadding(context)),
      child: _published ? _reviewNotice() : _form(),
    );
  }

  /// Yayın sonrası onay kuyruğu şeffaflığı — kullanıcı içeriğini akışta hemen
  /// göremezse "kayboldu" sanmasın diye açıkça söylüyoruz.
  Widget _reviewNotice() {
    return Column(
      key: const Key('create_post_review_notice'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Icon(
          PhosphorIconsRegular.hourglassHigh,
          size: 44,
          color: AppColors.goldInk,
          semanticLabel: 'İnceleme bekleniyor',
        ),
        const SizedBox(height: 14),
        Text(
          'İçeriğin incelemeye alındı. Onaylandığında Reels’te yayınlanacak.',
          textAlign: TextAlign.center,
          style: AppTypography.body(size: 15.5, color: AppColors.cream),
        ),
        const SizedBox(height: 8),
        Text(
          'O zamana kadar içeriğini “Onay bekliyor” rozetiyle yalnız sen görürsün.',
          textAlign: TextAlign.center,
          style: AppTypography.body(size: 13, color: AppColors.muted),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Tamam'),
        ),
      ],
    );
  }

  Widget _form() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('Yeni Reel', style: AppTypography.display(size: 22)),
            const Spacer(),
            IconButton(
              tooltip: 'Kapat',
              icon: Icon(PhosphorIconsRegular.x, color: AppColors.muted),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        const SizedBox(height: 14),

        TextField(
          key: const Key('create_post_caption'),
          controller: _captionController,
          maxLines: 3,
          style: AppTypography.body(size: 15, color: AppColors.cream),
          decoration: InputDecoration(
            hintText: 'Bir şeyler yaz (isteğe bağlı)…',
            hintStyle: AppTypography.body(size: 15, color: AppColors.muted),
          ),
        ),
        const SizedBox(height: 14),

        // Medya seçimi: yalnız dikey video. Ayet kartı üretmek isteyen
        // kullanıcı stüdyoya gider ve oradan doğrudan yayınlar.
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                key: const Key('create_post_pick_video'),
                icon: Icon(PhosphorIconsRegular.videoCamera, color: AppColors.goldInk),
                label: Text(
                  'Video Seç',
                  style: AppTypography.body(size: 14, color: AppColors.goldInk),
                ),
                onPressed: _uploading ? null : _pickVideo,
              ),
            ),
            Expanded(
              child: TextButton.icon(
                key: const Key('create_post_open_studio'),
                icon: Icon(
                  PhosphorIconsRegular.sparkle,
                  color: AppColors.goldInk,
                ),
                label: Text(
                  'Stüdyoyu Aç',
                  style: AppTypography.body(size: 14, color: AppColors.goldInk),
                ),
                onPressed: _uploading
                    ? null
                    : () {
                        Navigator.of(context).pop();
                        context.push('/studio');
                      },
              ),
            ),
            if (_selectedMedia != null)
              IconButton(
                icon: Icon(
                  PhosphorIconsRegular.trash,
                  color: AppColors.muted,
                ),
                tooltip: 'Seçimi kaldır',
                onPressed: _uploading ? null : _clearMedia,
              ),
          ],
        ),

        if (_selectedMedia != null) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 120,
              width: double.infinity,
              color: AppColors.goldFaint,
              child: Center(
                child: Icon(
                  PhosphorIconsRegular.videoCamera,
                  color: AppColors.goldInk,
                  size: 32,
                  semanticLabel: 'Seçili video',
                ),
              ),
            ),
          ),
        ],

        const SizedBox(height: 14),

        // Telif beyanı — onaylanmadan Yayınla devre dışı (Guideline 5.2.3).
        MergeSemantics(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                label: _rightsLabel,
                child: Checkbox(
                  key: const Key('create_post_rights_checkbox'),
                  value: _rightsAccepted,
                  activeColor: AppColors.gold,
                  checkColor: AppColors.onGold,
                  // İşaretsiz kenarlık tema-duyarlı olmalı — auth ekranındaki
                  // koşul onay kutusuyla aynı düzeltme (home_screens.dart):
                  // sabit `gold` (#D4B25B) açık temada sheet zeminine karşı
                  // 3:1'in altında kalıp kutunun sınırını görünmez kılıyordu
                  // (WCAG 1.4.11). `goldInk` açık temada #8A6A1F'e döner.
                  side: BorderSide(color: AppColors.goldInk, width: 1.6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                  onChanged: _uploading
                      ? null
                      : (v) => setState(() => _rightsAccepted = v ?? false),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  key: const Key('create_post_rights_text'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _uploading
                      ? null
                      : () =>
                            setState(() => _rightsAccepted = !_rightsAccepted),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      _rightsLabel,
                      style: AppTypography.body(
                        size: 13.5,
                        color: AppColors.cream2,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Devre dışı olma nedeni metinle de bildirilir (yalnız renkle ayırma yok).
        if (!_canPublish && !_uploading) ...[
          const SizedBox(height: 4),
          Text(
            _selectedMedia == null
                ? 'Yayınlamak için bir video seçin.'
                : 'Yayınlamak için telif beyanını onaylayın.',
            key: const Key('create_post_publish_hint'),
            style: AppTypography.body(size: 12.5, color: AppColors.muted),
          ),
        ],

        const SizedBox(height: 14),

        FilledButton(
          key: const Key('create_post_publish'),
          onPressed: _canPublish ? _publish : null,
          child: _uploading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.onGold,
                  ),
                )
              : const Text('Yayınla'),
        ),
      ],
    );
  }
}

// ── Mesajlar ────────────────────────────────────────────────────────────────

final conversationsProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  return ref.watch(messagesRepositoryProvider).myConversations();
});

class MessagesScreen extends ConsumerStatefulWidget {
  const MessagesScreen({super.key});

  @override
  ConsumerState<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends ConsumerState<MessagesScreen> {
  @override
  Widget build(BuildContext context) {
    final isSignedIn = ref.watch(isSignedInProvider);

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Profilim ile aynı sekme başlığı dili (serif + süs çizgisi).
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: _ProfileTitle(title: 'Mesajlar'),
            ),
            if (!isSignedIn)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        PhosphorIconsRegular.lock,
                        size: 48,
                        color: AppColors.muted,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Mesajlar için giriş yapın',
                        style: AppTypography.body(
                          size: 16,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () => context.push('/auth'),
                        child: const Text('Giriş Yap'),
                      ),
                    ],
                  ),
                ),
              )
            else
              Expanded(
                child: ref
                    .watch(conversationsProvider)
                    .when(
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (e, _) => Center(
                        child: Text(
                          'Sohbetler yüklenemedi.',
                          style: AppTypography.body(
                            size: 14,
                            color: AppColors.muted,
                          ),
                        ),
                      ),
                      data: (convs) {
                        if (convs.isEmpty) {
                          // Sohbet başlatma yolu artık VAR (profildeki
                          // "Mesaj Gönder"), bu yüzden boş durum kullanıcıya
                          // nereden başlayacağını söylüyor.
                          return EmptyState(
                            icon: PhosphorIconsRegular.envelopeSimple,
                            message:
                                'Henüz sohbet yok. Bir kullanıcının profilinden '
                                '"Mesaj Gönder" ile başlatabilirsin.',
                          );
                        }
                        return ListView.builder(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                          itemCount: convs.length,
                          itemBuilder: (context, i) {
                            final conv = convs[i];
                            final title =
                                conv['conversations']?['title'] as String? ??
                                'Sohbet';
                            final isGroup =
                                conv['conversations']?['is_group'] as bool? ??
                                false;
                            final convId = conv['conversation_id'] as String;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: AppCard(
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => ChatScreen(
                                      title: title,
                                      conversationId: convId,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 24,
                                      backgroundColor: AppColors.goldFaint,
                                      child: Icon(
                                        isGroup
                                            ? PhosphorIconsRegular.usersThree
                                            : PhosphorIconsRegular.user,
                                        color: AppColors.goldInk,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.body(
                                          size: 16,
                                          weight: FontWeight.w600,
                                          color: AppColors.cream,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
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

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({
    super.key,
    required this.title,
    required this.conversationId,
    this.otherUserId,
  });
  final String title;

  /// 1:1 sohbette karşı tarafın id'si — "Kullanıcıyı engelle" için.
  /// Guideline 1.2: mesajlaşma açıyorsan engelleme oradan da erişilebilir
  /// olmalı. Grup sohbetinde null (tek bir "karşı taraf" yok).
  final String? otherUserId;

  /// Tek çağıran (`MessagesScreen`) her zaman gerçek bir id geçiriyor;
  /// nullable imza yalnız ölü bir "çevrimdışı sohbet" dalını besliyordu.
  final String conversationId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

// ── Kullanıcı Profil ────────────────────────────────────────────────────────

class UserProfileScreen extends ConsumerStatefulWidget {
  final String? userId; // null = kendi profili
  const UserProfileScreen({super.key, this.userId});

  @override
  ConsumerState<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends ConsumerState<UserProfileScreen> {
  Map<String, dynamic>? _profile;
  int _followerCount = 0;
  int _followingCount = 0;
  bool _isFollowing = false;
  List<FeedPost> _posts = const [];
  bool _loading = true;
  String? _effectiveUserId;

  /// Yükleme hatası mesajı. `null` = hata yok. Boş liste ile hatayı ayırmak
  /// şart: RLS reddi/ağ hatası "Henüz gönderi yok" diye görünürse kullanıcı
  /// gönderisinin kaybolduğunu sanır.
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final client = ref.read(supabaseClientProvider);
    _effectiveUserId = widget.userId ?? client?.auth.currentUser?.id;
    if (_effectiveUserId == null) {
      setState(() => _loading = false);
      return;
    }
    final repo = ref.read(profileRepositoryProvider);
    try {
      final results = await Future.wait([
        repo.getUserProfile(_effectiveUserId!),
        repo.getFollowerCount(_effectiveUserId!),
        repo.getFollowingCount(_effectiveUserId!),
        repo.getUserPosts(_effectiveUserId!),
      ]);
      bool following = false;
      final myId = client?.auth.currentUser?.id;
      if (myId != null && myId != _effectiveUserId) {
        following = await repo.isFollowing(myId, _effectiveUserId!);
      }
      if (!mounted) return;
      setState(() {
        _profile = results[0] as Map<String, dynamic>?;
        _followerCount = results[1] as int;
        _followingCount = results[2] as int;
        _posts = results[3] as List<FeedPost>;
        _isFollowing = following;
        _error = null;
        _loading = false;
      });
    } catch (_) {
      // `getUserPosts` artık hata yutmuyor → buraya RLS reddi veya ağ hatası
      // düşebilir. Sessizce boş liste göstermek yerine ayırt edip söylüyoruz.
      if (!mounted) return;
      setState(() {
        _error = 'Gönderiler yüklenemedi.';
        _loading = false;
      });
    }
  }

  /// Profilden 1:1 sohbet aç. Repository varsa mevcut sohbeti döndürür,
  /// yoksa iki insert ile oluşturur (RPC yok — mevcut politikalar yetiyor).
  Future<void> _openChat(String displayName) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final convId = await ref
          .read(messagesRepositoryProvider)
          .openDirectConversation(_effectiveUserId!);
      if (convId == null) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Sohbet açılamadı.')),
        );
        return;
      }
      // Sohbet listesi bayat kalmasın (yeni sohbet oluşmuş olabilir).
      ref.invalidate(conversationsProvider);
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => ChatScreen(
            title: displayName,
            conversationId: convId,
            otherUserId: _effectiveUserId,
          ),
        ),
      );
    } catch (_) {
      // Engellenmiş kullanıcıya sohbet açma denemesi de buraya düşer.
      messenger.showSnackBar(
        const SnackBar(content: Text('Sohbet açılamadı. Tekrar deneyin.')),
      );
    }
  }

  Future<void> _retry() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    await _load();
  }

  Future<void> _showEditNameDialog() async {
    // Controller, dialog'un kendi State'inde yaşar ve orada dispose edilir —
    // async helper'da `await showDialog` sonrası manuel dispose, EditableText
    // hâlâ teardown olurken controller'ı erken yok edip InheritedElement
    // deactivation sırasını bozuyordu (aralıklı `_dependents.isEmpty` çökmesi).
    final current = _profile?['display_name'] as String? ?? '';
    final newName = await showDialog<String>(
      context: context,
      builder: (_) => _EditNameDialog(initial: current),
    );
    if (newName == null || newName.isEmpty || newName == current) return;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(profileRepositoryProvider).updateDisplayName(newName);
      if (mounted) await _load();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('İsim güncellenemedi. Tekrar deneyin.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = ref.watch(supabaseClientProvider);
    final myId = client?.auth.currentUser?.id;
    final isOwnProfile = widget.userId == null || widget.userId == myId;

    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_effectiveUserId == null) {
      return Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            children: [
              const _ProfileTitle(title: 'Profil'),
              const SizedBox(height: 56),
              _ProfileEmpty(
                title: 'Profilini görmek için giriş yap',
                message: 'Paylaşımlarını ve takipçilerini burada görürsün.',
                actionLabel: 'Giriş Yap',
                actionIcon: PhosphorIconsBold.signIn,
                onAction: () => context.go('/auth'),
              ),
              const SizedBox(height: 24),
              Illustration.mosqueFooter(
                width: MediaQuery.sizeOf(context).width,
              ),
            ],
          ),
        ),
      );
    }

    final displayName = _profile?['display_name'] as String? ?? 'Kullanıcı';
    final initial = displayName.isNotEmpty
        ? displayName.characters.first.toUpperCase()
        : '?';

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: isOwnProfile
                    ? _ProfileTitle(
                        title: 'Profilim',
                        trailing: IconTile(
                          icon: PhosphorIconsRegular.gearSix,
                          size: 42,
                          iconSize: 21,
                          tooltip: 'Ayarlar',
                          onTap: () => context.push('/settings'),
                        ),
                      )
                    : Row(
                        children: [
                          IconButton(
                            tooltip: 'Geri',
                            icon: Icon(
                              PhosphorIconsRegular.caretLeft,
                              color: AppColors.goldInk,
                              size: 26,
                            ),
                            onPressed: () => context.canPop()
                                ? context.pop()
                                : context.go('/home'),
                          ),
                          Expanded(
                            child: Text(
                              displayName,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.display(size: 30),
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 22),
              Center(child: _ProfileAvatar(initial: initial)),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        displayName,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.body(
                          size: 20,
                          weight: FontWeight.w700,
                          color: AppColors.cream,
                        ),
                      ),
                    ),
                    if (isOwnProfile) ...[
                      const SizedBox(width: 8),
                      IconTile(
                        icon: PhosphorIconsRegular.pencilSimple,
                        size: 32,
                        iconSize: 16,
                        tooltip: 'İsmi düzenle',
                        onTap: _showEditNameDialog,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _ProfileStats(
                  followers: _followerCount,
                  following: _followingCount,
                  posts: _posts.length,
                ),
              ),
              if (!isOwnProfile && myId != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: () async {
                            final repo = ref.read(profileRepositoryProvider);
                            if (_isFollowing) {
                              await repo.unfollow(_effectiveUserId!);
                            } else {
                              await repo.follow(_effectiveUserId!);
                            }
                            setState(() {
                              _isFollowing = !_isFollowing;
                              _followerCount += _isFollowing ? 1 : -1;
                            });
                          },
                          child: Text(
                            _isFollowing ? 'Takibi Bırak' : 'Takip Et',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('profile_send_message'),
                          icon: const Icon(PhosphorIconsRegular.envelopeSimple),
                          label: const Text('Mesaj Gönder'),
                          onPressed: () => _openChat(displayName),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 24),
              Divider(height: 1, thickness: 1, color: AppColors.line),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        key: const Key('profile_posts_retry'),
                        onPressed: _retry,
                        child: const Text('Tekrar dene'),
                      ),
                    ],
                  ),
                )
              else if (_posts.isEmpty) ...[
                const SizedBox(height: 40),
                _ProfileEmpty(
                  illustration: true,
                  title: 'Henüz gönderi yok',
                  message: isOwnProfile
                      ? 'İlk videonu paylaşarak topluluğa katıl!'
                      : 'Bu kullanıcı henüz bir şey paylaşmadı.',
                  actionLabel: isOwnProfile ? 'Video Paylaş' : null,
                  actionIcon: PhosphorIconsBold.plus,
                  onAction: isOwnProfile ? _openCreatePost : null,
                ),
                const SizedBox(height: 20),
                Illustration.mosqueFooter(
                  width: MediaQuery.sizeOf(context).width,
                ),
              ] else
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: _posts.length,
                  itemBuilder: (ctx, i) {
                    final post = _posts[i];
                    // `thumbnailUrl` zaten `thumbnail_url ?? media_url` — stüdyo
                    // gönderileri poster'ı `media_url`'e yazdığı için fallback
                    // ızgarayı dolduran şey (bkz. FeedPost.fromMap).
                    final thumb = post.thumbnailUrl;
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (thumb != null)
                            Image.network(
                              thumb,
                              fit: BoxFit.cover,
                              errorBuilder: (context, err, stack) =>
                                  ColoredBox(color: AppColors.goldFaint),
                            )
                          else
                            ColoredBox(
                              color: AppColors.goldFaint,
                              child: Icon(
                                PhosphorIconsRegular.filmSlate,
                                color: AppColors.goldInk,
                              ),
                            ),
                          // Onay bekleyen gönderi yalnız yazarına görünür
                          // (`feed_select_visible`); "gönderim nerede" sorusunu
                          // ızgarada yanıtlıyoruz.
                          if (post.isPending)
                            Positioned(
                              left: 6,
                              top: 6,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: AppColors.goldSoft,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  child: Text(
                                    'İncelemede',
                                    style: AppTypography.body(
                                      size: 10,
                                      weight: FontWeight.w600,
                                      color: AppColors.onGold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Kendi profilinde "Video Paylaş" → reel paylaşım sheet'i; kapanınca
  /// ızgara yenilenir (yeni gönderi "İncelemede" rozetiyle görünür).
  Future<void> _openCreatePost() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const CreatePostSheet(),
    );
    if (mounted) await _load();
  }
}

/// "Profilim" tarzı büyük serif başlık + süs çizgisi + opsiyonel sağ aksiyon.
class _ProfileTitle extends StatelessWidget {
  const _ProfileTitle({required this.title, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppTypography.display(size: 34)),
              const SizedBox(height: 6),
              const OrnamentDivider(width: 160),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Yeşil degrade halkalı büyük avatar (baş harf, serif).
class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({required this.initial});
  final String initial;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 96,
      height: 96,
      padding: const EdgeInsets.all(2),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: AppColors.leafGradient,
      ),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.goldFaint,
          border: Border.all(color: Colors.white, width: 3),
        ),
        child: Text(
          initial,
          style: AppTypography.display(size: 44, color: AppColors.goldSoft),
        ),
      ),
    );
  }
}

/// Takipçi · Takip · Gönderi — ikonlu, ince ayırıcılı tek kart.
class _ProfileStats extends StatelessWidget {
  const _ProfileStats({
    required this.followers,
    required this.following,
    required this.posts,
  });
  final int followers;
  final int following;
  final int posts;

  @override
  Widget build(BuildContext context) {
    Widget divider() => Container(width: 1, height: 44, color: AppColors.line);
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      child: Row(
        children: [
          _StatBadge(PhosphorIconsRegular.users, '$followers', 'Takipçi'),
          divider(),
          _StatBadge(PhosphorIconsRegular.userCheck, '$following', 'Takip'),
          divider(),
          _StatBadge(PhosphorIconsRegular.monitorPlay, '$posts', 'Gönderi'),
        ],
      ),
    );
  }
}

/// Boş / oturumsuz durum: opsiyonel çizim + başlık + açıklama + yeşil buton.
class _ProfileEmpty extends StatelessWidget {
  const _ProfileEmpty({
    required this.title,
    required this.message,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.illustration = false,
  });
  final String title;
  final String message;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final bool illustration;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        children: [
          if (illustration) ...[
            const Illustration.emptyVideo(width: 150),
            const SizedBox(height: 14),
          ],
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppTypography.body(
              size: 18,
              weight: FontWeight.w700,
              color: AppColors.cream,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTypography.body(size: 14, color: AppColors.muted),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onAction,
              icon: Icon(actionIcon),
              label: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

/// İsim düzenleme dialog'u. Controller'ı State'inde sahiplenir; `dispose()`
/// element tam deactive olduktan sonra çalıştığı için teardown yarışı yaşanmaz.
class _EditNameDialog extends StatefulWidget {
  final String initial;
  const _EditNameDialog({required this.initial});

  @override
  State<_EditNameDialog> createState() => _EditNameDialogState();
}

class _EditNameDialogState extends State<_EditNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('İsmi düzenle'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'Görünen adınız'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('İptal'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Kaydet'),
        ),
      ],
    );
  }
}

class _StatBadge extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  const _StatBadge(this.icon, this.value, this.label);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 22, color: AppColors.goldInk),
          const SizedBox(height: 4),
          Text(
            value,
            style: AppTypography.body(
              size: 18,
              weight: FontWeight.w700,
              color: AppColors.cream,
            ),
          ),
          Text(
            label,
            style: AppTypography.body(size: 13, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

// ── Sohbet ────────────────────────────────────────────────────────────────────

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _input = TextEditingController();
  bool _sending = false;
  late final Stream<List<ChatMessage>> _messageStream;

  @override
  void initState() {
    super.initState();
    _messageStream = ref
        .read(messagesRepositoryProvider)
        .watchMessages(widget.conversationId);
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  /// Guideline 1.2 gereği mesaj ekranından da engelleme. Onay ister —
  /// yanlışlıkla dokunmak sohbeti sessizce kilitlememelidir.
  Future<void> _confirmBlock() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kullanıcıyı engelle'),
        content: const Text(
          'Engellendiğinde bu kullanıcı sana mesaj gönderemez ve içeriğini '
          'akışta görmezsin.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Engelle'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await ref.read(socialRepositoryProvider).blockUser(widget.otherUserId!);
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Kullanıcı engellendi.')),
      );
      navigator.pop();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Engellenemedi. Tekrar deneyin.')),
      );
    }
  }

  Future<void> _sendOnline() async {
    final t = _input.text.trim();
    if (t.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref.read(messagesRepositoryProvider).send(widget.conversationId, t);
      _input.clear();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final myId = ref.read(supabaseClientProvider)?.auth.currentUser?.id;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            AppHeader(
              title: widget.title,
              trailing: widget.otherUserId == null
                  ? null
                  : IconButton(
                      key: const Key('chat_block_user'),
                      tooltip: 'Kullanıcıyı engelle',
                      icon: Icon(PhosphorIconsRegular.prohibit, color: AppColors.goldInk),
                      onPressed: _confirmBlock,
                    ),
            ),
            Expanded(
              child: StreamBuilder<List<ChatMessage>>(
                stream: _messageStream,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final messages = snap.data ?? const [];
                  if (messages.isEmpty) {
                    return Center(
                      child: Text(
                        'Henüz mesaj yok.',
                        style: AppTypography.body(
                          size: 14,
                          color: AppColors.muted,
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    itemCount: messages.length,
                    itemBuilder: (context, i) {
                      final msg = messages[i];
                      final mine = msg.senderId == myId;
                      return Align(
                        alignment: mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        // Uzun mesaj kenardan kenara uzamasın.
                        child: Container(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.sizeOf(context).width * 0.78,
                          ),
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          // Gelen baloncuk beyaz sayfada beyazdı → soluk yeşil.
                          decoration: BoxDecoration(
                            color: mine ? AppColors.gold : AppColors.goldFaint,
                            borderRadius: AppRadii.chatBubble(mine: mine),
                          ),
                          child: Text(
                            msg.body,
                            style: AppTypography.body(
                              size: 15,
                              color: mine ? AppColors.onGold : AppColors.cream,
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      onSubmitted: (_) => _sendOnline(),
                      decoration: const InputDecoration(
                        hintText: 'Mesaj yaz…',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'Gönder',
                    onPressed: _sending ? null : _sendOnline,
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.gold,
                      foregroundColor: AppColors.onGold,
                      minimumSize: const Size.square(44),
                    ),
                    icon: const Icon(PhosphorIconsFill.paperPlaneRight, size: 20),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
