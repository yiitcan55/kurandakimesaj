import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:image_picker/image_picker.dart';
import '../../data/ayah_audio.dart';
import '../../domain/studio_card.dart';
import '../../domain/studio_layers.dart';
import '../studio/layer_stack.dart';
import 'reel_ayah_layers.dart';
import 'reel_tags.dart';
import 'reel_upload_queue.dart';
import '../../ui/core/app_icons.dart';
import 'package:video_player/video_player.dart';

import '../../data/ads.dart';
import '../../data/explore.dart'
    show ReelViewTracker, reelViewTrackerProvider, kMinReelTags;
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
import '../../domain/turkish_text.dart';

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
      icon: Icon(
        PhosphorIconsRegular.dotsThreeVertical,
        color: AppColors.muted,
      ),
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

/// Reels ses durumu — sesli başlar; kullanıcı videoyu duraklatıp play
/// ikonunun üstündeki ses tuşuyla kapatabilir. Tüm reels'e uygulanır.
class ReelsMutedNotifier extends Notifier<bool> {
  @override
  bool build() => false; // varsayılan: sesli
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
    this.authorAvatarUrl,
    this.authorUsername,
    this.likeCount,
    this.commentCount,
    this.liked = false,
    this.canModerate = false,
    this.isOwn = false,
    this.isPending = false,
    this.mealCues = const [],
    this.mealCueStyle = MealCueStyle.standard,
    this.recitation = false,
    this.mealOverlay = false,
    this.cardStyle,
    this.layers = const [],
    this.durationSec,
    this.audioStartSec = 0,
    this.bgFx = LayerFx.none,
    this.tags = const [],
    this.square = false,
    this.videoAudio = false,
  });

  /// Kare (1:1) Video Edit gönderisi: arka plan ve katmanlar ortalanmış kare
  /// kutuda çizilir (stüdyonun 360×360 tuvali).
  final bool square;

  /// Arka plan videosunun sesi müzik/tilavetle birlikte çalar.
  final bool videoAudio;

  /// Video arka planın efekti (stüdyodaki ile aynı çizici: [FxBackground]).
  final LayerFx bgFx;

  /// Keşfet etiketleri (slug); küratörlükte boş.
  final List<String> tags;

  /// Müzik bu saniyeden başlar (Video Edit ses kesme).
  final double audioStartSec;

  /// Video Edit katmanları — oynatıcı zamanına göre çizilir.
  final List<StudioLayer> layers;

  /// Gönderi süresi (sn); durağan reel'de katman saati bununla döner.
  final double? durationSec;

  final String id;
  final bool isCuration;

  /// Video Edit: Alafasy tilaveti `mealCues` sırasıyla çalar.
  final bool recitation;

  /// Okunan ayetin meali kart stiliyle üstte çizilir.
  final bool mealOverlay;
  final CardStyle? cardStyle;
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
  final String? authorAvatarUrl; // bulut; null → baş harf
  final String? authorUsername; // bulut; null → görünen isim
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
  /// `solid:AARRGGBB` (Video Edit düz renk arka planı) da çözülür.
  static VideoTemplate templateFor(String? id) {
    if (id != null && id.startsWith('solid:')) {
      final v = int.tryParse(id.substring(6), radix: 16);
      if (v != null) {
        return VideoTemplate(id, 'Düz renk', [Color(v), Color(v)], '');
      }
    }
    return kTemplates.firstWhere(
      (t) => t.id == id,
      orElse: () => kTemplates.first,
    );
  }
}

/// Reels sekmesi — tam ekran dikey PageView. Oturum açıksa bulut (kind='video'),
/// değilse küratörlük ayetlerinden kompozisyon reels üretilir (sekme boş kalmaz).
class _ReelsView extends ConsumerStatefulWidget {
  const _ReelsView({this.posts, this.initialPage = 0});

  /// Verilirse akış yerine bu gönderiler oynatılır (profil ızgarası,
  /// Kaydedilenler) ve [initialPage]'den başlanır.
  final List<FeedPost>? posts;
  final int initialPage;

  @override
  ConsumerState<_ReelsView> createState() => _ReelsViewState();
}

class _ReelsViewState extends ConsumerState<_ReelsView> {
  // İşlenen beğeni istekleri (post id) — çift dokunma ikinci isteği başlatmasın.
  final _inFlight = <String>{};
  // Optimistik beğeni override'ı: post id → son niyet edilen durum.
  final _optimistic = <String, bool>{};

  /// Akışın ilk sırası (Keşfet). Beğeni/yorum sonrası yeniden çekimde liste
  /// yeniden sıralanırsa sayfa kullanıcının altından kayardı → sıra bu görünüm
  /// boyunca korunur, yeni gönderiler sona eklenir. Yeni sıralama: sonraki açılış.
  List<String>? _order;

  List<FeedPost> _stableOrder(List<FeedPost> posts) {
    final order = _order;
    if (order == null) {
      _order = [for (final p in posts) p.id];
      return posts;
    }
    final rank = {for (var i = 0; i < order.length; i++) order[i]: i};
    final known = [
      for (final p in posts)
        if (rank.containsKey(p.id)) p,
    ]..sort((a, b) => rank[a.id]!.compareTo(rank[b.id]!));
    final fresh = [
      for (final p in posts)
        if (!rank.containsKey(p.id)) p,
    ];
    final out = [...known, ...fresh];
    _order = [for (final p in out) p.id];
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final fixed = widget.posts;
    if (fixed != null) {
      return fixed.isEmpty ? const _ReelsEmpty() : _cloudPager(fixed);
    }
    if (ref.watch(isSignedInProvider)) {
      final async = ref.watch(cloudReelsProvider);
      return async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) =>
            EmptyState(icon: PhosphorIconsRegular.warningCircle, message: '$e'),
        data: (posts) {
          if (posts.isEmpty) return const _ReelsEmpty();
          return _cloudPager(posts);
        },
      );
    }
    return _curationPager();
  }

  Widget _cloudPager(List<FeedPost> input) {
    // Sabit liste (profil/Kaydedilenler) zaten kullanıcının sırası.
    final posts = widget.posts == null ? _stableOrder(input) : input;
    final myId = ref.read(supabaseGatewayProvider).client?.auth.currentUser?.id;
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
            authorAvatarUrl: p.authorAvatarUrl,
            authorUsername: p.authorUsername,
            // Optimistik niyet sunucudan farklıysa sayıyı da ±1 kaydır (sabit
            // listede yeniden çekim olmadığından sayı aksi halde donardı).
            likeCount: switch ((p.likeCount, _optimistic[p.id])) {
              (final n, final want?) when want != p.likedByMe =>
                want ? n + 1 : (n > 0 ? n - 1 : 0),
              (final n, _) => n,
            },
            commentCount: p.commentCount,
            liked: _optimistic[p.id] ?? p.likedByMe,
            canModerate: p.authorId != myId,
            isOwn: myId != null && p.authorId == myId,
            isPending: p.isPending,
            mealCues: p.mealCues,
            mealCueStyle: p.mealCueStyle,
            recitation: p.recitation,
            mealOverlay: p.mealOverlay,
            cardStyle: p.cardStyle,
            layers: p.layers,
            durationSec: p.durationSec,
            audioStartSec: p.audioStartSec,
            bgFx: p.bgFx,
            square: p.square,
            videoAudio: p.videoAudio,
            tags: p.tags,
          );
        })
        .toList(growable: false);
    return _ReelsPager(
      reels: reels,
      // Sabit liste (profil/Kaydedilenler) kullanıcının seçtiği içerik → reklamsız.
      adInterval: widget.posts == null ? _adInterval : null,
      initialPage: widget.initialPage.clamp(0, reels.length - 1),
      onLike: (reel) => _toggleLike(reel.id, reel.liked),
      onComment: (reel) => _openComments(reel),
      onReport: (reel) =>
          _reportContent(context, ref, targetId: reel.id, isComment: false),
      onBlock: (reel) {
        if (reel.authorId != null && reel.authorId != myId) {
          _blockAuthor(context, ref, reel.authorId!);
        }
      },
      onDelete: _deleteReel,
    );
  }

  /// Oturum yok → küratörlük ayetlerinden kompozisyon reels (video yok).
  Widget _curationPager() {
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
        return _ReelsPager(reels: reels, adInterval: _adInterval);
      },
    );
  }

  /// Kaç reelste bir sponsorlu sayfa; null → reklam yok.
  int? get _adInterval => ref.watch(reelAdIntervalProvider).value;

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
      // Sabit listede (profil/Kaydedilenler) silinen sayfa kalmasın → geri dön.
      // (Izgara dönüşte kendini tazeler — bkz. _PostGrid.)
      if (widget.posts != null) Navigator.of(context).maybePop();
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
    this.adInterval,
    this.initialPage = 0,
    this.onLike,
    this.onComment,
    this.onReport,
    this.onBlock,
    this.onDelete,
  });

  final List<_Reel> reels;

  /// Kaç reelste bir sponsorlu sayfa; null → reklamsız akış.
  final int? adInterval;
  final int initialPage;
  final void Function(_Reel reel)? onLike;
  final void Function(_Reel reel)? onComment;
  final void Function(_Reel reel)? onReport;
  final void Function(_Reel reel)? onBlock;
  final void Function(_Reel reel)? onDelete;

  @override
  State<_ReelsPager> createState() => _ReelsPagerState();
}

class _ReelsPagerState extends State<_ReelsPager> with WidgetsBindingObserver {
  late final _controller = PageController(initialPage: widget.initialPage);
  late int _current = widget.initialPage;
  bool _foreground = true;

  /// Akış öğeleri: [_Reel] ya da yüklenmiş [NativeAd]. Reklam yalnız
  /// YÜKLENDİKTEN sonra ve görünen sayfanın ilerisine eklenir → boş reklam
  /// sayfası olmaz, kullanıcının konumu kaymaz.
  late List<Object> _items = [...widget.reels];
  bool _adLoading = false;

  /// Doluluk yok/başarısız → bu ana kadar yeni istek yok (AdMob'u yormasın).
  DateTime? _adRetryAfter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _maybeLoadAd();
  }

  @override
  void didUpdateWidget(covariant _ReelsPager old) {
    super.didUpdateWidget(old);
    if (!identical(old.reels, widget.reels)) {
      // Yenilenen reels listesine reklamları eski konumlarında geri koy.
      final next = <Object>[...widget.reels];
      for (var i = 0; i < _items.length; i++) {
        final item = _items[i];
        if (item is NativeAd) {
          if (i <= next.length) {
            next.insert(i, item);
          } else {
            item.dispose();
          }
        }
      }
      _items = next;
    }
    if (old.adInterval != widget.adInterval) _maybeLoadAd();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    // ponytail: reklamlar oturum boyunca tutulur (her `interval` reelste bir
    // küçük nesne); çok uzun oturumda bellek artarsa geride kalanları
    // yer tutucuyla değiştir.
    for (final item in _items) {
      if (item is NativeAd) item.dispose();
    }
    super.dispose();
  }

  void _maybeLoadAd() {
    final interval = widget.adInterval;
    if (interval == null || _adLoading) return;
    if (_adRetryAfter?.isAfter(DateTime.now()) ?? false) return;
    // Önde henüz görülmemiş reklam varsa yenisi yüklenmez (birikmesin;
    // native reklamlar ~1 saatte bayatlar).
    if (_items.indexWhere((e) => e is NativeAd, _current + 1) != -1) return;
    final isAd = [for (final i in _items) i is NativeAd];
    if (nextAdInsertIndex(isAd, _current, interval) == null) return;
    _adLoading = true;
    NativeAd(
      adUnitId: AdsService.nativeUnitId,
      factoryId: kReelAdFactoryId,
      request: const AdRequest(),
      nativeAdOptions: NativeAdOptions(
        mediaAspectRatio: MediaAspectRatio.portrait,
        videoOptions: VideoOptions(startMuted: true),
      ),
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          _adLoading = false;
          final interval = widget.adInterval;
          final at = !mounted || interval == null
              ? null
              : nextAdInsertIndex(
                  [for (final i in _items) i is NativeAd],
                  _current,
                  interval,
                );
          if (at == null) {
            ad.dispose();
            return;
          }
          setState(() => _items.insert(at, ad));
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          _adLoading = false;
          _adRetryAfter = DateTime.now().add(const Duration(seconds: 60));
          debugPrint('Reels reklamı yüklenemedi: ${error.message}');
        },
      ),
    ).load();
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
      itemCount: _items.length,
      onPageChanged: (i) {
        setState(() => _current = i);
        _maybeLoadAd();
      },
      itemBuilder: (context, i) {
        final item = _items[i];
        if (item is NativeAd) {
          return _ReelAdPage(key: ObjectKey(item), ad: item);
        }
        final reel = item as _Reel;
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
  bool _saved = false; // küratörlük: bu oturumda koleksiyona kaydedildi mi
  bool _immersive = false; // tam ekran: yalnız video + ilerleme çubuğu

  /// Yazar profili üstte açık: sayfa hâlâ `isActive`, ama arka plan sesi
  /// yeniden başlamasın (her build `_syncBackgroundAudio` çağırır).
  bool _authorOpen = false;

  /// Bu sayfanın tilavet listesi oynatıcıya yüklendi mi (sayfa gizlenince
  /// sıfırlanır; başka sayfa oynatıcıya kendi sesini yükler).
  bool _recitationLoaded = false;

  /// Keşfet ilgi sinyali: sayfa görünür + oynuyorken geçen süre. Sayfa
  /// görünmez olunca / dispose'da `record_reel_view` ile gönderilir.
  final _watch = Stopwatch();

  /// dispose'da `ref` kullanılamaz → baştan tut.
  late final ReelViewTracker _tracker = ref.read(reelViewTrackerProvider);

  bool get _hasVideo =>
      widget.reel.videoUrl != null && widget.reel.videoUrl!.isNotEmpty;

  String? get _poster {
    final url = widget.reel.thumbnailUrl;
    return (url == null || url.isEmpty) ? null : url;
  }

  /// İzleme süresini gönder ve sıfırla. Küratörlük (kalıcı id yok) ve
  /// kendi gönderileri ilgi sinyali değildir.
  void _flushWatch([_Reel? forReel]) {
    _watch.stop();
    final sec = _watch.elapsedMilliseconds / 1000;
    _watch.reset();
    final reel = forReel ?? widget.reel;
    if (reel.isCuration || reel.isOwn || sec < 1) return;
    final ms = _video?.value.duration.inMilliseconds ?? 0;
    _tracker.record(reel.id, sec, ms > 0 ? ms / 1000 : reel.durationSec);
  }

  @override
  void initState() {
    super.initState();
    _tracker; // late final'ı ref geçerliyken çöz
    // BELLEK: controller yalnız GÖRÜNÜR sayfada kurulur. PageView sürükleme
    // sırasında komşu sayfaları da inşa eder; koşulsuz kurulsaydı aynı anda
    // 2-3 video decoder canlı kalır, kare düşerdi. Aynı anda tek controller.
    if (_hasVideo && widget.isActive) _initVideo();
  }

  Future<void> _initVideo() async {
    final url = widget.reel.videoUrl!;
    // Katman sesleri ve müzikle karışabilsin (ses odağını tek başına almasın).
    final c = VideoPlayerController.networkUrl(
      Uri.parse(url),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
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
      // Sesli başlar; kullanıcı duraklatınca çıkan ses tuşuyla kapatır.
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
    // Slota başka reel geldiyse süre ESKİ reel'e yazılsın (controller'dan
    // süre okunacağı için bırakmadan önce).
    if (oldWidget.reel.id != widget.reel.id) _flushWatch(oldWidget.reel);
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
      // Sayfa görünmez oldu → izleme süresini gönder (süre controller'dan
      // okunur, bırakmadan ÖNCE), decoder'ı serbest bırak (pil + bellek) ve
      // arka plan müziğini durdur (bir sonraki sayfa kendi parçasını açar).
      _flushWatch();
      _releaseVideo();
      _recitationLoaded = false;
      ref.read(reelAudioServiceProvider).pause();
    }
  }

  /// Küratörlü arka plan müziğini sayfanın görünürlüğüyle senkronla.
  ///
  /// `build`ten çağrılır çünkü hem `isActive` hem `muted` değişimini izlemesi
  /// gerekiyor. Oynatıcı AYRI bir örnek (`reelAudioServiceProvider`) — akışı
  /// kaydırmak kullanıcının süren tilavetini öldürmez.
  void _syncBackgroundAudio(bool muted) {
    final reel = widget.reel;
    if (reel.recitation && reel.mealCues.isNotEmpty) {
      final audio = ref.read(reelAudioServiceProvider);
      if (!widget.isActive || muted || _userPaused || _authorOpen) {
        audio.pause();
        return;
      }
      if (!_recitationLoaded) {
        _recitationLoaded = true;
        audio.playPlaylist([
          for (final c in reel.mealCues) ayahAudioUrl(c.surah, c.ayah),
        ], title: reel.reference.isEmpty ? 'Tilavet' : reel.reference);
      } else if (!audio.player.playing) {
        audio.player.play();
      }
      return;
    }
    final url = widget.reel.audioUrl;
    final audio = ref.read(reelAudioServiceProvider);
    if (!widget.isActive ||
        url == null ||
        muted ||
        _userPaused ||
        _authorOpen) {
      audio.pause();
      return;
    }
    final start = widget.reel.audioStartSec;
    audio.playUrl(
      url,
      title: widget.reel.reference.isEmpty
          ? 'Reels müziği'
          : widget.reel.reference,
      start: start > 0 ? Duration(milliseconds: (start * 1000).round()) : null,
    );
  }

  @override
  void dispose() {
    // Önce işaretle: devam eden _initVideo async'i disposed controller'a dokunmasın.
    _disposed = true;
    _flushWatch();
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

  /// Videosu olmayan ama arka plan sesi (müzik/tilavet) çalan reel: duraklatma
  /// yalnız sesi durdurur — yoksa ses tuşuna (duraklatınca görünür) erişilemezdi.
  bool get _hasBackgroundAudio =>
      widget.reel.audioUrl != null ||
      (widget.reel.recitation && widget.reel.mealCues.isNotEmpty);

  bool get _canTogglePlay =>
      (_hasVideo && _initialized) || (!_hasVideo && _hasBackgroundAudio);

  void _togglePlay() {
    final c = _video;
    if (c == null || !_initialized) {
      // Durağan reel: `_syncBackgroundAudio` `_userPaused`'a uyar (build'de).
      if (!_hasVideo && _hasBackgroundAudio) {
        setState(() => _userPaused = !_userPaused);
      }
      return;
    }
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

  /// Yazar adına/avatarına dokunma → profil. Sesli başlangıç yüzünden önce
  /// video + arka plan sesi durdurulur; profil kapanınca kaldığı yerden sürer.
  Future<void> _openAuthor() async {
    final reel = widget.reel;
    if (reel.isOwn) {
      context.go('/profile'); // kendi profili alt sekmede
      return;
    }
    _authorOpen = true;
    _video?.pause();
    ref.read(reelAudioServiceProvider).pause();
    await context.push('/profile/${reel.authorId}');
    if (!mounted) return;
    _authorOpen = false;
    if (widget.isActive && !_userPaused) _video?.play();
    setState(() {}); // build → `_syncBackgroundAudio` sesi geri açar
  }

  /// Kaydet. Bulut reel'i → Kaydedilenler'e ekler/çıkarır (profil sekmesi).
  /// Küratörlük reel'inin kalıcı gönderi id'si yok → ayeti Koleksiyonlar'a
  /// ekler (eski davranış). Hata yutulmaz: kullanıcı nedenini görür.
  Future<void> _save() async {
    final reel = widget.reel;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (reel.isCuration) {
        if (_saved) return;
        await ref
            .read(collectionsRepositoryProvider)
            .add(
              reference: reel.reference,
              arabic: reel.arabic,
              meal: reel.meal,
            );
        if (!mounted) return;
        setState(() => _saved = true);
        messenger.showSnackBar(
          const SnackBar(content: Text('Koleksiyonlarına kaydedildi.')),
        );
        return;
      }
      final nowSaved = await ref
          .read(savedReelsRepositoryProvider)
          .toggle(reel.id);
      messenger.showSnackBar(
        SnackBar(
          content: Text(nowSaved ? 'Kaydedildi.' : 'Kayıtlardan çıkarıldı.'),
        ),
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
    // Arka plan müziği varken videonun KENDİ sesi susar — yazar karışımı
    // seçtiyse (`video_audio`) ikisi birlikte çalar.
    if (_video != null && _initialized) {
      final other = reel.audioUrl != null || reel.recitation;
      _video!.setVolume(muted || (other && !reel.videoAudio) ? 0 : 1);
    }
    _syncBackgroundAudio(muted);
    // İzleme kronometresi: görünür, oynuyor ve profil üstte değilken sayar.
    if (widget.isActive && !_userPaused && !_authorOpen) {
      if (!_watch.isRunning) _watch.start();
    } else if (_watch.isRunning) {
      _watch.stop();
    }
    final ayahs = reelAyahs(cues: reel.mealCues, reference: reel.reference);

    return GestureDetector(
      onTap: _hasVideo || _hasBackgroundAudio ? _togglePlay : null,
      onDoubleTap: widget.onLike == null ? null : _onDoubleTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Arka plan: gerçek video (hazır) veya şablon kompozisyonu.
          RepaintBoundary(child: _background()),
          // Okunurluk için üst + alt scrim (tam ekranda da kalır: ilerleme
          // çubuğu ve süre okunmalı).
          const _BottomScrim(),
          // Video Edit katmanları: stüdyo ve yönetici önizlemesiyle AYNI
          // çizici; saat videodan, tilavetten ya da gönderi süresinden.
          // Videodan bulunan altyazı videosuz gönderide de (video katmanı)
          // gönderi saatiyle çizilir — saat burada.
          if (reel.layers.isNotEmpty || _clockSubtitle(reel))
            _ReelLayers(
              reel: reel,
              video: _hasVideo && _initialized ? _video : null,
              running: widget.isActive && !_userPaused && !_authorOpen,
            ),
          // Video Edit tilaveti: okunan ayetin meali kart stiliyle (eski
          // gönderiler; katmanlı gönderide ayet katmanları bunu üstlenir).
          if (reel.layers.isEmpty &&
              reel.recitation &&
              reel.mealOverlay &&
              reel.mealCues.isNotEmpty)
            ReelRecitationOverlay(
              player: ref.read(reelAudioServiceProvider).player,
              cues: reel.mealCues,
              style: reel.cardStyle,
            ),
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
            // Küratörlükte kayıt koleksiyona gider → künye şart; bulut reel'i
            // id ile kaydedilir.
            onSave: reel.isCuration && reel.reference.isEmpty ? null : _save,
            saved: reel.isCuration
                ? _saved
                : ref.watch(savedReelIdsProvider).value?.contains(reel.id) ??
                      false,
            video: _hasVideo && _initialized ? _video : null,
            immersive: _immersive,
            onToggleImmersive: () => setState(() => _immersive = !_immersive),
            showPlayIcon: _canTogglePlay && _userPaused,
            onOpenAuthor: reel.isCuration || reel.authorId == null
                ? null
                : _openAuthor,
            onMeal: ayahs.isEmpty
                ? null
                : () => showReelAyahSheet(context, ayahs, tafsir: false),
            onTafsir: ayahs.isEmpty
                ? null
                : () => showReelAyahSheet(context, ayahs, tafsir: true),
            subtitle:
                !reel.recitation &&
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

  /// Tilavetsiz cue'lu, arka plan videosu OLMAYAN gönderi: altyazı gönderi
  /// saatiyle [_ReelLayers] içinde çizilir (videolu olanı [ReelSubtitle]).
  bool _clockSubtitle(_Reel reel) =>
      !reel.recitation && reel.mealCues.isNotEmpty && !_hasVideo;

  Widget _background() {
    if (_hasVideo && _initialized && _video != null) {
      final fx = widget.reel.bgFx;
      // Kare gönderi: video ortalanmış kareye kırpılır (stüdyo önizlemesi).
      if (widget.reel.square) {
        final v = _video!;
        Widget cover() => FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox.fromSize(size: v.value.size, child: VideoPlayer(v)),
        );
        if (!fx.isNone) {
          return ColoredBox(
            color: AppColors.mediaLetterbox,
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: ClipRect(
                  child: FxBackground(
                    fx: fx,
                    sourceSize: v.value.size,
                    child: VideoPlayer(v),
                  ),
                ),
              ),
            ),
          );
        }
        return _BlurredFill(aspectRatio: 1, media: (_) => cover());
      }
      // Efektli videoda bulanık dolgu yok: stüdyodaki gibi kartı kaplar.
      if (!fx.isNone) {
        return FxBackground(
          fx: fx,
          sourceSize: _video!.value.size,
          child: VideoPlayer(_video!),
        );
      }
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

/// Reel medyasının yerleşimi: ekran HER ZAMAN dolu, medya hiç kırpılmaz
/// (bkz. [_BlurredFill]).
@visibleForTesting
class VideoFillLayout {
  const VideoFillLayout._();

  /// Medya her zaman dikeyde ORTALANIR (Instagram gibi): bulanık kopya
  /// üstte ve altta eşit kalır. Eskiden dikey video üste yaslanıyordu; tüm
  /// bulanık şerit alt menünün arkasında kalıyordu.
  static Alignment alignmentFor({
    required double aspectRatio,
    required Size screen,
  }) => Alignment.center;
}

/// Instagram tarzı dolgu: arkada medyanın ekranı kaplayan (cover), güçlü
/// bulanık ve hafif karartılmış kopyası; önde medyanın kendisi genişliğe
/// sığmış, ORTADA ve keskin kenarlı. Düz renk kartta arka kopya aynı renk
/// olduğundan kart kesintisiz tam ekran görünür.
class _BlurredFill extends StatelessWidget {
  const _BlurredFill({required this.media, required this.aspectRatio});

  /// Aynı medyanın verilen sığdırma ile çizimi (arka: cover, ön: contain).
  final Widget Function(BoxFit fit) media;
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: AppColors.mediaLetterbox,
            child: ClipRect(
              // 1.15× + aynalı kenar: bulanıklık ekran kenarında koyu saçak
              // (şeffaf piksel örneklemesi) üretmesin.
              child: Transform.scale(
                scale: 1.15,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(
                    sigmaX: 40,
                    sigmaY: 40,
                    tileMode: TileMode.mirror,
                  ),
                  child: media(BoxFit.cover),
                ),
              ),
            ),
          ),
          const ColoredBox(color: Color(0x59000000)),
          Align(
            alignment: VideoFillLayout.alignmentFor(
              aspectRatio: aspectRatio,
              screen: box.biggest,
            ),
            child: AspectRatio(
              aspectRatio: aspectRatio,
              child: media(BoxFit.contain),
            ),
          ),
        ],
      ),
    );
  }
}

class _VideoFill extends StatelessWidget {
  const _VideoFill({required this.video});
  final VideoPlayerController video;

  @override
  Widget build(BuildContext context) {
    final value = video.value;
    // Aynı controller iki `VideoPlayer`a verilir — ikisi aynı dokuyu gösterir,
    // ikinci bir decoder AÇILMAZ.
    return _BlurredFill(
      aspectRatio: value.aspectRatio,
      media: (fit) => FittedBox(
        fit: fit,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: value.size.width,
          height: value.size.height,
          child: VideoPlayer(video),
        ),
      ),
    );
  }
}

/// Tam ekran görsel arka plan (stüdyo 'still' reel'i veya video posteri):
/// videoyla aynı bulanık dolgu. Görsel KIRPILMAZ (ön katman contain).
/// En-boy oranı görselin kendisinden okunur; okunana kadar 9:16 varsayılır.
/// Görsel yüklenemezse dürüstçe [fallback] kompozisyona düşer.
class _StillBackground extends StatefulWidget {
  const _StillBackground({required this.url, required this.fallback});

  final String url;
  final Widget fallback;

  @override
  State<_StillBackground> createState() => _StillBackgroundState();
}

class _StillBackgroundState extends State<_StillBackground> {
  double _ar = 9 / 16;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _StillBackground old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _resolve();
  }

  void _resolve() {
    _detach();
    final stream = NetworkImage(
      widget.url,
    ).resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener(
      (info, _) {
        final w = info.image.width, h = info.image.height;
        if (mounted && w > 0 && h > 0) setState(() => _ar = w / h);
      },
      // Hata: `Image.network.errorBuilder` fallback'e düşer; oran gerekmez.
      onError: (_, _) {},
    );
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  void _detach() {
    final l = _listener;
    if (l != null) _stream?.removeListener(l);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _BlurredFill(
      aspectRatio: _ar,
      media: (fit) => Image.network(
        widget.url,
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (context, error, stack) => widget.fallback,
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
/// Reel katmanları + saatleri. Saat kaynağı (öncelik sırasıyla):
/// video konumu → tilavet konumu (`recitationSec`) → müzik konumu (süreye
/// göre döner) → kendi sayacı (süreye göre döner). Duraklatılınca durur.
///
/// Katman alanı (360×640) arka plan medyasıyla AYNI biçimde yerleşir:
/// genişliğe sığdırılıp ortalanır (bkz. [VideoFillLayout]).
class _ReelLayers extends ConsumerStatefulWidget {
  const _ReelLayers({
    required this.reel,
    required this.video,
    required this.running,
  });

  final _Reel reel;
  final VideoPlayerController? video;
  final bool running;

  @override
  ConsumerState<_ReelLayers> createState() => _ReelLayersState();
}

class _ReelLayersState extends ConsumerState<_ReelLayers>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  Duration _elapsed = Duration.zero;
  Duration _base = Duration.zero;
  double _t = 0;

  double get _dur {
    final d = widget.reel.durationSec;
    return d == null || d <= 0 ? kMinPostSec : d;
  }

  @override
  void initState() {
    super.initState();
    if (widget.running) _ticker.start();
  }

  @override
  void didUpdateWidget(covariant _ReelLayers old) {
    super.didUpdateWidget(old);
    if (widget.running && !_ticker.isActive) {
      _base = _elapsed;
      _ticker.start();
    } else if (!widget.running && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration d) {
    _elapsed = _base + d;
    final t = _clock();
    if ((t - _t).abs() > 0.02) setState(() => _t = t);
  }

  double _clock() {
    final v = widget.video;
    if (v != null && v.value.isInitialized) {
      return v.value.position.inMilliseconds / 1000;
    }
    final reel = widget.reel;
    final player = ref.read(reelAudioServiceProvider).player;
    if (reel.recitation && reel.mealCues.isNotEmpty && player.playing) {
      return recitationSec(reel.mealCues, player.currentIndex, player.position);
    }
    if (reel.audioUrl != null && player.playing) {
      return (player.position.inMilliseconds / 1000) % _dur;
    }
    return (_elapsed.inMilliseconds / 1000) % _dur;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reel = widget.reel;
    final subtitle =
        widget.video == null && !reel.recitation && reel.mealCues.isNotEmpty;
    return Positioned.fill(
      child: IgnorePointer(
        child: Center(
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: 360,
              height: reel.square ? 360 : 640,
              child: Stack(
                children: [
                  LayerStack(
                    layers: reel.layers,
                    t: _t,
                    designSize: Size(360, reel.square ? 360 : 640),
                    muted: ref.watch(reelsMutedProvider) || !widget.running,
                  ),
                  if (subtitle)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 24,
                      child: Center(
                        child: MealSubtitleBox(
                          sec: _t,
                          cues: reel.mealCues,
                          style: reel.mealCueStyle,
                        ),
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
              Color(0x40000000),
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
/// dışına iterdi.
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
/// künye yalnız ana adı taşır. (Reels Meal/Tefsir düğmeleri de kullanır.)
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
    this.onMeal,
    this.onTafsir,
    this.onOpenAuthor,
  });

  final _Reel reel;

  /// Yazar adı/avatarı → profil. null → küratörlük (dokunulamaz).
  final VoidCallback? onOpenAuthor;
  final VoidCallback? onLike;
  final VoidCallback? onShare;

  /// Gönderinin ayetlerinin meali / tefsiri (ayet yoksa null → gizli).
  final VoidCallback? onMeal;
  final VoidCallback? onTafsir;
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

  /// Güvenli alan: üstte "Onay bekliyor" rozeti durum çubuğunun altında
  /// kalsın; altta (HomeShell.extendBody) içerik alt menünün arkasına
  /// düşmesin. Ortadaki duraklatma ikonu SafeArea DIŞINDA: çift-dokun kalbi
  /// gibi ekranın gerçek ortasında dursun.
  ///
  /// Ses tuşu YALNIZ duraklatılınca, play ikonunun üstünde görünür; video
  /// oynarken ekranda ses tuşu yoktur. Ses tuşu dokunuşu kendisi yutar
  /// (video oynamaz); play ikonuna dokunuş arkadaki jest katmanına düşer.
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (showPlayIcon)
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onToggleMute != null) ...[
                _MuteButton(muted: muted, onTap: onToggleMute!),
                const SizedBox(height: 16),
              ],
              const Icon(
                PhosphorIconsFill.play,
                size: 56,
                color: Colors.white70,
              ),
            ],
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
      if (onMeal != null)
        _ActionButton(
          key: const Key('reel_meal_action'),
          icon: PhosphorIconsRegular.bookOpen,
          color: Colors.white,
          label: 'Meal',
          tooltip: 'Ayetlerin mealini göster',
          onTap: onMeal,
        ),
      if (onTafsir != null)
        _ActionButton(
          key: const Key('reel_tafsir_action'),
          icon: PhosphorIconsRegular.scroll,
          color: Colors.white,
          label: 'Tefsir',
          tooltip: 'Ayetlerin tefsirini göster',
          onTap: onTafsir,
        ),
      if (onSave != null)
        _ActionButton(
          key: const Key('reel_save_action'),
          icon: saved
              ? PhosphorIconsFill.bookmarkSimple
              : PhosphorIconsRegular.bookmarkSimple,
          color: saved ? AppColors.leafOnMedia : Colors.white,
          tooltip: saved ? 'Kaydedildi' : 'Kaydet',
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
          // Avatar + ad tek dokunma hedefi → yazarın profili.
          Flexible(
            child: Semantics(
              button: onOpenAuthor != null,
              child: GestureDetector(
                key: const Key('reel_author'),
                onTap: onOpenAuthor,
                behavior: HitTestBehavior.opaque,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ReelAvatar(reel: reel),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        // Benzersiz @kullaniciadi: aynı isimliler karışmasın
                        // (göç öncesi kayıtta görünen isme düşer).
                        reel.isCuration
                            ? 'Günün Seçkileri'
                            : (reel.authorUsername != null
                                  ? '@${reel.authorUsername}'
                                  : (reel.authorName ?? 'Kullanıcı')),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.body(
                          size: 15,
                          weight: FontWeight.w700,
                          color: AppColors.onMedia,
                        ).copyWith(shadows: kReelTextShadow),
                      ),
                    ),
                  ],
                ),
              ),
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
      if (reel.tags.isNotEmpty) ...[
        const SizedBox(height: 8),
        ReelTagChips(tags: reel.tags),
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
        // Resim varsa üstte çizilir; yüklenemezse alttaki baş harf görünür.
        foregroundImage:
            !reel.isCuration && (reel.authorAvatarUrl?.isNotEmpty ?? false)
            ? NetworkImage(reel.authorAvatarUrl!)
            : null,
        onForegroundImageError:
            !reel.isCuration && (reel.authorAvatarUrl?.isNotEmpty ?? false)
            ? (_, _) {}
            : null,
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
            // Dolu zemin: içi boş hap açık renkli videolarda kayboluyordu.
            // Takip Et = tema yeşili + koyu yazı; Takipte = koyu cam + açık yazı.
            decoration: BoxDecoration(
              color: _following
                  ? const Color(0x99000000)
                  : AppColors.leafOnMedia,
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
                weight: FontWeight.w700,
                color: _following ? AppColors.onMedia : const Color(0xFF0B2A17),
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
            muted
                ? PhosphorIconsRegular.speakerSlash
                : PhosphorIconsRegular.speakerHigh,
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
                Text.rich(
                  TextSpan(
                    text: comment.authorName,
                    children: [
                      if (comment.authorUsername != null)
                        TextSpan(
                          text: '  @${comment.authorUsername}',
                          style: AppTypography.body(
                            size: 12.5,
                            color: AppColors.muted,
                          ),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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

  /// Video belleğe okunurken (kuyruğa vermeden önce) çift dokunmayı engeller.
  bool _uploading = false;

  static const _rightsLabel =
      'Bu içeriğin bana ait olduğunu veya paylaşma hakkım olduğunu onaylıyorum.';

  /// Keşfet etiketleri (1–3, zorunlu).
  List<String> _tags = const [];

  bool get _canPublish =>
      !_uploading &&
      _selectedMedia != null &&
      _rightsAccepted &&
      _tags.length >= kMinReelTags;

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
    final Uint8List bytes;
    try {
      // Okumadan ÖNCE boyut: dev bir dosya belleğe alınıp OOM'a yol açmasın.
      if (media.lengthSync() > kAyahVideoMaxBytes) {
        throw StateError('Video çok büyük (en fazla 20 MB).');
      }
      bytes = await media.readAsBytes();
    } catch (e) {
      if (mounted) {
        setState(() => _uploading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e is StateError ? e.message : 'Video okunamadı.'),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    // Yükleme arka planda sürer (üst bant ilerlemeyi gösterir); sheet hemen
    // kapanır. Görev yalnız burada yakalanan veriyi kullanır.
    final repo = ref.read(socialRepositoryProvider);
    final caption = _captionController.text.trim();
    final tags = _tags;
    String? uploadedUrl;
    ref
        .read(reelUploadProvider.notifier)
        .enqueue(
          ReelUploadTask(
            run: (report) async {
              // Boyut kapısı `uploadPostMedia` içinde (tek yer).
              // Yüklenen URL saklanır: createPost hatasından sonra
              // "Tekrar dene" videoyu yeniden yüklemez.
              final mediaUrl = uploadedUrl ??= await repo.uploadPostMedia(
                bytes,
                isVideo: true,
                onProgress: (p) => report(p * 0.95),
              );
              await repo.createPost(
                reference: '',
                arabic: '',
                meal: caption,
                caption: caption,
                tags: tags,
                kind: 'video',
                videoUrl: mediaUrl,
              );
            },
          ),
        );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // Kaydırılabilir: etiket seçiciyle form küçük ekranda / klavye açıkken
    // sheet yüksekliğini aşar.
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 20, 20, sheetBottomPadding(context)),
      child: _form(),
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
            hintText: 'Açıklama yaz (isteğe bağlı)…',
            hintStyle: AppTypography.body(size: 15, color: AppColors.muted),
          ),
        ),
        const SizedBox(height: 14),
        ReelTagPicker(
          selected: _tags,
          onChanged: (t) => setState(() => _tags = t),
        ),
        const SizedBox(height: 14),

        // Medya seçimi: yalnız dikey video. Ayet kartı üretmek isteyen
        // kullanıcı stüdyoya gider ve oradan doğrudan yayınlar.
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                key: const Key('create_post_pick_video'),
                icon: Icon(
                  PhosphorIconsRegular.videoCamera,
                  color: AppColors.goldInk,
                ),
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
                icon: Icon(PhosphorIconsRegular.trash, color: AppColors.muted),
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
                : _tags.isEmpty
                ? 'Yayınlamak için en az 1 etiket seçin.'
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
  bool _avatarBusy = false;

  /// Kendi profilinde "Kaydedilenler" sekmesi seçili mi.
  bool _showSaved = false;

  /// Kendi profilinde onay bekleyen resim (yalnız sahibine görünür).
  String? _pendingAvatar;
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
      String? pendingAvatar;
      final myId = client?.auth.currentUser?.id;
      if (myId != null && myId != _effectiveUserId) {
        following = await repo.isFollowing(myId, _effectiveUserId!);
      } else if (myId != null) {
        // Göç uygulanmamışsa tablo yok → bekleyen resim yok say (profil düşmesin).
        pendingAvatar = await repo.myPendingAvatar().catchError((_) => null);
      }
      if (!mounted) return;
      setState(() {
        _profile = results[0] as Map<String, dynamic>?;
        _followerCount = results[1] as int;
        _followingCount = results[2] as int;
        _posts = results[3] as List<FeedPost>;
        _isFollowing = following;
        _pendingAvatar = pendingAvatar;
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

  /// Kullanıcı adı düzenleme. Kural/benzersizlik hatası depodan Türkçe gelir.
  Future<void> _showEditUsernameDialog() async {
    final current = _profile?['username'] as String? ?? '';
    final next = await showDialog<String>(
      context: context,
      builder: (_) => _EditNameDialog(
        initial: current,
        title: 'Kullanıcı adını düzenle',
        hint: 'kullanici_adi',
        prefix: '@',
      ),
    );
    if (next == null || next.isEmpty || next == current || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(profileRepositoryProvider).updateUsername(next);
      if (mounted) await _load();
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Kullanıcı adı güncellenemedi. Tekrar deneyin.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = ref.watch(supabaseClientProvider);
    final myId = client?.auth.currentUser?.id;
    final isOwnProfile = widget.userId == null || widget.userId == myId;
    // Arka plan yüklemesi bitince yeni gönderi ızgarada görünsün.
    ref.listen(reelUploadProvider, (prev, next) {
      final finished = next.any(
        (u) =>
            u.status == ReelUploadStatus.done &&
            !(prev ?? const []).any(
              (p) => p.id == u.id && p.status == ReelUploadStatus.done,
            ),
      );
      if (finished && isOwnProfile && mounted) _load();
    });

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
        ? trUpper(displayName.characters.first)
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
              Center(
                child: _ProfileAvatar(
                  initial: initial,
                  avatarUrl:
                      _pendingAvatar ?? _profile?['avatar_url'] as String?,
                  busy: _avatarBusy,
                  onTap: isOwnProfile ? _changeAvatar : null,
                ),
              ),
              // Moderasyon şeffaflığı: bekleyen resim yalnız sahibine görünür.
              if (isOwnProfile && _pendingAvatar != null) ...[
                const SizedBox(height: 8),
                Center(
                  child: DecoratedBox(
                    key: const Key('profile_avatar_pending'),
                    decoration: BoxDecoration(
                      color: AppColors.goldSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      child: Text(
                        'Profil resmin incelemede — onaylanınca herkese görünür',
                        style: AppTypography.body(
                          size: 11.5,
                          weight: FontWeight.w600,
                          color: AppColors.onGold,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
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
              // Benzersiz kullanıcı adı: aynı isimli hesapları ayırır.
              if (_profile?['username'] case final String username)
                Center(
                  child: InkWell(
                    key: const Key('profile_username'),
                    onTap: isOwnProfile ? _showEditUsernameDialog : null,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '@$username',
                            style: AppTypography.body(
                              size: 14.5,
                              color: AppColors.muted,
                            ),
                          ),
                          if (isOwnProfile) ...[
                            const SizedBox(width: 6),
                            Icon(
                              PhosphorIconsRegular.pencilSimple,
                              size: 14,
                              color: AppColors.muted,
                              semanticLabel: 'Kullanıcı adını düzenle',
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 22),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _ProfileStats(
                  followers: _followerCount,
                  following: _followingCount,
                  posts: _posts.length,
                  onFollowers: () => _showFollowList(followers: true),
                  onFollowing: () => _showFollowList(followers: false),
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
              if (isOwnProfile)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    children: [
                      GoldChip(
                        key: const Key('profile_tab_posts'),
                        label: 'Gönderiler',
                        selected: !_showSaved,
                        onTap: () => setState(() => _showSaved = false),
                      ),
                      const SizedBox(width: 8),
                      GoldChip(
                        key: const Key('profile_tab_saved'),
                        label: 'Kaydedilenler',
                        selected: _showSaved,
                        onTap: () => setState(() => _showSaved = true),
                      ),
                    ],
                  ),
                ),
              if (isOwnProfile && _showSaved)
                const _SavedReelsGrid()
              else if (_error != null)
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
                _PostGrid(posts: _posts, onChanged: _retry),
            ],
          ),
        ),
      ),
    );
  }

  /// Galeriden profil resmi seç → küçült (512 px) → yükle → profili tazele.
  Future<void> _changeAvatar() async {
    final messenger = ScaffoldMessenger.of(context);
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 85,
    );
    if (file == null || !mounted) return; // vazgeçti
    setState(() => _avatarBusy = true);
    try {
      final bytes = await file.readAsBytes();
      await ref
          .read(profileRepositoryProvider)
          .updateAvatar(bytes, ext: file.path.split('.').last);
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Profil resmin incelemeye gönderildi. Onaylanınca herkese görünür.',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Profil resmi güncellenemedi.')),
      );
    }
    if (!mounted) return;
    setState(() => _avatarBusy = false);
    await _load(); // yükleme hatası ayrı: _load kendi hatasını gösterir
  }

  /// Takipçi / Takip sayısına dokunma → hesap listesi. Satır → o profil.
  Future<void> _showFollowList({required bool followers}) async {
    final userId = _effectiveUserId;
    if (userId == null) return;
    final myId = ref.read(supabaseClientProvider)?.auth.currentUser?.id;
    final future = ref
        .read(profileRepositoryProvider)
        .getFollowList(userId, followers: followers);
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => _FollowListSheet(
        title: followers ? 'Takipçiler' : 'Takip Edilenler',
        emptyText: followers
            ? 'Henüz takipçi yok.'
            : 'Henüz kimse takip edilmiyor.',
        future: future,
      ),
    );
    if (picked == null || !mounted) return;
    if (picked == myId) {
      context.go('/profile');
    } else if (picked != userId) {
      await context.push('/profile/$picked');
    }
    if (mounted) await _load(); // sayılar değişmiş olabilir
  }

  /// Kendi profilinde "Video Paylaş" → reel paylaşım sheet'i. Yükleme arka
  /// planda sürer; ızgara iş bitince `build`teki dinleyiciyle yenilenir.
  Future<void> _openCreatePost() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const CreatePostSheet(),
  );
}

/// Takipçi / takip edilen hesap listesi. Dokunulan hesabın id'siyle kapanır.
class _FollowListSheet extends StatelessWidget {
  const _FollowListSheet({
    required this.title,
    required this.emptyText,
    required this.future,
  });
  final String title;
  final String emptyText;
  final Future<List<Map<String, dynamic>>> future;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.6,
      child: Column(
        children: [
          Text(
            title,
            style: AppTypography.body(
              size: 17,
              weight: FontWeight.w700,
              color: AppColors.cream,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return const Center(child: Text('Liste yüklenemedi.'));
                }
                final rows = snap.data ?? const [];
                if (rows.isEmpty) {
                  return Center(
                    child: Text(
                      emptyText,
                      style: AppTypography.body(
                        size: 14,
                        color: AppColors.muted,
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final p = rows[i];
                    final name = p['display_name'] as String? ?? 'Kullanıcı';
                    final url = p['avatar_url'] as String?;
                    final hasUrl = url != null && url.isNotEmpty;
                    final username = p['username'] as String?;
                    return ListTile(
                      subtitle: username == null ? null : Text('@$username'),
                      key: Key('follow_row_${p['id']}'),
                      leading: CircleAvatar(
                        backgroundColor: AppColors.goldFaint,
                        foregroundImage: hasUrl ? NetworkImage(url) : null,
                        child: Text(
                          name.isEmpty ? '?' : trUpper(name.characters.first),
                          style: AppTypography.body(
                            weight: FontWeight.w700,
                            color: AppColors.goldSoft,
                          ),
                        ),
                      ),
                      title: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.of(context).pop(p['id'] as String),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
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

/// Yeşil degrade halkalı büyük avatar: resim varsa resim, yoksa baş harf.
/// `onTap` doluysa (kendi profili) kamera rozeti çizilir ve resim değişir.
class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({
    required this.initial,
    this.avatarUrl,
    this.onTap,
    this.busy = false,
  });
  final String initial;
  final String? avatarUrl;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final letter = Center(
      child: Text(
        initial,
        style: AppTypography.display(size: 44, color: AppColors.goldSoft),
      ),
    );
    final url = avatarUrl;
    final circle = Container(
      width: 96,
      height: 96,
      padding: const EdgeInsets.all(2),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: AppColors.leafGradient,
      ),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.goldFaint,
          border: Border.all(color: Colors.white, width: 3),
        ),
        child: busy
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : (url == null || url.isEmpty)
            ? letter
            : Image.network(
                url,
                fit: BoxFit.cover,
                width: 96,
                height: 96,
                errorBuilder: (_, _, _) => letter,
              ),
      ),
    );
    if (onTap == null) return circle;
    return Semantics(
      button: true,
      label: 'Profil resmini değiştir',
      excludeSemantics: true,
      child: GestureDetector(
        key: const Key('profile_avatar_change'),
        onTap: busy ? null : onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            circle,
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppColors.leafGradient,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: const Icon(
                  PhosphorIconsFill.camera,
                  size: 16,
                  color: Colors.white,
                ),
              ),
            ),
          ],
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
    this.onFollowers,
    this.onFollowing,
  });
  final int followers;
  final int following;
  final int posts;
  final VoidCallback? onFollowers;
  final VoidCallback? onFollowing;

  @override
  Widget build(BuildContext context) {
    Widget divider() => Container(width: 1, height: 44, color: AppColors.line);
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      child: Row(
        children: [
          _StatBadge(
            PhosphorIconsRegular.users,
            '$followers',
            'Takipçi',
            key: const Key('profile_followers'),
            onTap: onFollowers,
          ),
          divider(),
          _StatBadge(
            PhosphorIconsRegular.userCheck,
            '$following',
            'Takip',
            key: const Key('profile_following'),
            onTap: onFollowing,
          ),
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
  final String title;
  final String hint;
  final String? prefix;
  const _EditNameDialog({
    required this.initial,
    this.title = 'İsmi düzenle',
    this.hint = 'Görünen adınız',
    this.prefix,
  });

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
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          hintText: widget.hint,
          prefixText: widget.prefix,
        ),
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
  final VoidCallback? onTap;
  const _StatBadge(this.icon, this.value, this.label, {super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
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
                      icon: Icon(
                        PhosphorIconsRegular.prohibit,
                        color: AppColors.goldInk,
                      ),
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
                    icon: const Icon(
                      PhosphorIconsFill.paperPlaneRight,
                      size: 20,
                    ),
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

// ── Profil ızgarası → Reels oynatıcısı ──────────────────────────────────────

/// 3 sütunlu gönderi ızgarası (profil gönderileri ve Kaydedilenler). Bir
/// kutucuğa dokunmak Reels oynatıcısını o gönderiden başlatır.
class _PostGrid extends StatelessWidget {
  const _PostGrid({required this.posts, this.onChanged});

  final List<FeedPost> posts;

  /// Oynatıcıda beğeni/silme oldu → sahibi listeyi yeniden çeksin.
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: posts.length,
      itemBuilder: (ctx, i) {
        final post = posts[i];
        // `thumbnailUrl` zaten `thumbnail_url ?? media_url` — stüdyo
        // gönderileri poster'ı `media_url`'e yazdığı için fallback
        // ızgarayı dolduran şey (bkz. FeedPost.fromMap).
        final thumb = post.thumbnailUrl;
        return Semantics(
          button: true,
          label: post.reference.isEmpty ? 'Reels' : post.reference,
          child: GestureDetector(
            key: Key('profile_post_$i'),
            behavior: HitTestBehavior.opaque,
            // Dönüşte tazele: beğeni/silme/kayıttan çıkarma ızgaraya yansısın.
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      _PostReelsScreen(posts: posts, initialIndex: i),
                ),
              );
              onChanged?.call();
            },
            child: ClipRRect(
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
            ),
          ),
        );
      },
    );
  }
}

/// Kendi profilinde "Kaydedilenler" sekmesi.
class _SavedReelsGrid extends ConsumerWidget {
  const _SavedReelsGrid();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(savedReelsProvider)
        .when(
          loading: () => const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                const Text(
                  'Kaydedilenler yüklenemedi.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => ref.invalidate(savedReelsProvider),
                  child: const Text('Tekrar dene'),
                ),
              ],
            ),
          ),
          data: (posts) => posts.isEmpty
              ? const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: _ProfileEmpty(
                    illustration: true,
                    title: 'Henüz kaydettiğin reels yok',
                    message:
                        'Reels’te yer imi simgesine dokunarak beğendiklerini buraya kaydet.',
                  ),
                )
              : _PostGrid(
                  posts: posts,
                  onChanged: () => ref.invalidate(savedReelsProvider),
                ),
        );
  }
}

/// Izgaradan açılan tam ekran Reels oynatıcısı (seçilen gönderiden başlar).
class _PostReelsScreen extends StatelessWidget {
  const _PostReelsScreen({required this.posts, required this.initialIndex});

  final List<FeedPost> posts;
  final int initialIndex;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      // StackFit.expand + Positioned geri butonu: aksi halde Stack'in tek
      // konumsuz çocuğu buton olur, Stack ona büzülür ve Reels sol üstte
      // minik bir kutuya sıkışır (bkz. FeedScreen'deki aynı uyarı).
      body: Stack(
        fit: StackFit.expand,
        children: [
          _ReelsView(posts: posts, initialPage: initialIndex),
          // Sağ üst: sol üstte reel'in "Onay bekliyor" rozeti var.
          Positioned(
            right: 0,
            top: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: IconButton(
                  key: const Key('post_reels_back'),
                  tooltip: 'Kapat',
                  style: IconButton.styleFrom(backgroundColor: Colors.black38),
                  icon: const Icon(PhosphorIconsRegular.x, color: Colors.white),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Reels arasındaki sponsorlu sayfa. Görünüm (tam ekran medya, "Sponsorlu"
/// etiketi, reklamveren CTA'sı) native factory'de çizilir — bkz. lib/data/ads.dart.
/// Meal/tefsir/beğeni yok; kaydırınca normal reels gibi geçilir.
class _ReelAdPage extends StatelessWidget {
  const _ReelAdPage({super.key, required this.ad});
  final NativeAd ad;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: Semantics(
        label: 'Sponsorlu içerik',
        container: true,
        // Reels gibi: alt menünün (HomeShell.extendBody) arkasına düşmesin.
        child: SafeArea(child: AdWidget(ad: ad)),
      ),
    );
  }
}
