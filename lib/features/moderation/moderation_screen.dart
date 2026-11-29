import 'package:flutter/material.dart';
import '../../ui/core/app_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/backend_repositories.dart';
import '../../data/explore.dart';
import '../community/reel_tags.dart';
import '../../data/repositories.dart' show reelAudioServiceProvider;
import '../../domain/meal_cues.dart';
import '../../domain/studio_layers.dart';
import '../quran/quran_screens.dart' show surahAyahsProvider;
import '../studio/layer_stack.dart';
import '../studio/layer_timeline.dart' show layerIcon;
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../../ui/core/widgets.dart';

/// Moderasyon yüzeyleri:
/// * [ModerationScreen] — yönetici kuyruğu (bekleyen içerik + şikâyetler).
///   App Store UGC şartı: bildirilen içeriğe 24 saat içinde aksiyon alınabilmeli.
/// * [BlockedUsersScreen] — kullanıcının kendi engel listesi; engel geri alınabilir.
///
/// İkisi de repository'yi provider üzerinden çağırır; doğrudan Supabase erişimi yok.

String _errorText(Object e) =>
    e is StateError ? e.message : 'İşlem tamamlanamadı. Lütfen tekrar deneyin.';

/// Supabase gömülü satırı (`feed_posts`, `comments`, `profiles`) güvenli okuma.
Map<String, dynamic>? _embedded(Map<String, dynamic> row, String key) {
  final value = row[key];
  return value is Map ? value.cast<String, dynamic>() : null;
}

/// Yönetici "görülen ile gösterilen"i karşılaştırabilsin diye cue özeti:
/// ayet sayısı · sure:ayet(ler) · süre aralığı. Ardışık ayetler aralık, değilse
/// virgüllü liste. ponytail: ardışıklık yalnız ilk cue'nun suresine göre bakılır;
/// karışık sure listesi `s:a` çiftleriyle yazılır.
String _cueSummary(List<MealCue> cues) {
  String clock(double sec) {
    final s = sec.round();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  final surah = cues.first.surah;
  final sameSurah = cues.every((c) => c.surah == surah);
  final ayahs = [for (final c in cues) c.ayah];
  final consecutive = [
    for (var i = 1; i < ayahs.length; i++) ayahs[i] == ayahs[i - 1] + 1,
  ].every((b) => b);
  final verses = !sameSurah
      ? [for (final c in cues) '${c.surah}:${c.ayah}'].join(',')
      : ayahs.length == 1
      ? '$surah:${ayahs.first}'
      : consecutive
      ? '$surah:${ayahs.first}–${ayahs.last}'
      : '$surah:${ayahs.join(',')}';
  return 'Zaman kodlu altyazı: ${cues.length} ayet · $verses · '
      '${clock(cues.first.startSec)}–${clock(cues.last.endSec)}';
}

/// Yıkıcı işlem onayı — yanlışlıkla dokunmayı engeller.
Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.dangerSurface,
            foregroundColor: AppColors.onDanger,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Yükleniyor / hata / boş üçlüsü — üç listede de aynı davranış.
Widget _asyncList<T>(
  AsyncValue<List<T>> async, {
  required IconData emptyIcon,
  required String emptyMessage,
  required Widget Function(List<T> items) builder,
}) => async.when(
  loading: () => const Center(child: CircularProgressIndicator()),
  error: (e, _) => EmptyState(
    icon: PhosphorIconsRegular.warningCircle,
    message: _errorText(e),
  ),
  data: (items) => items.isEmpty
      ? EmptyState(icon: emptyIcon, message: emptyMessage)
      : builder(items),
);

Future<void> _setStatus(
  BuildContext context,
  WidgetRef ref,
  String postId,
  String status,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(socialRepositoryProvider).setPostStatus(postId, status);
    ref
      ..invalidate(pendingPostsProvider)
      ..invalidate(reportsProvider)
      ..invalidate(cloudReelsProvider);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          status == 'approved'
              ? 'İçerik onaylandı ve yayına alındı.'
              : 'İçerik yayından kaldırıldı.',
        ),
      ),
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(_errorText(e))));
  }
}

/// Şikâyet edilen yorumu kaldırır (RLS: `comments_delete_admin`).
/// `_setStatus` ile aynı akış: onay → repository → liste tazeleme → SnackBar.
/// Yetkisiz çağrıda repository dürüst hata fırlatır, sessizce yutulmaz.
Future<void> _deleteComment(
  BuildContext context,
  WidgetRef ref,
  String commentId,
) async {
  final ok = await _confirm(
    context,
    title: 'Yorumu sil',
    message:
        'Bu yorum kalıcı olarak silinecek ve kimseye görünmeyecek. '
        'İşlemi onaylıyor musunuz?',
    confirmLabel: 'Sil',
  );
  if (!ok || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(socialRepositoryProvider).deleteComment(commentId);
    ref
      ..invalidate(reportsProvider)
      // Yorum sayacı gönderide tutuluyor → akış da tazelensin.
      ..invalidate(cloudReelsProvider);
    messenger.showSnackBar(const SnackBar(content: Text('Yorum silindi.')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(_errorText(e))));
  }
}

/// Yönetici moderasyon kuyruğu. `DefaultTabController` controller'ı kendi
/// State'inde tutar → ayrıca dispose edilecek bir TabController kalmaz.
class ModerationScreen extends StatelessWidget {
  const ModerationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppHeader(title: 'İçerik moderasyonu'),
              TabBar(
                labelColor: AppColors.goldInk,
                unselectedLabelColor: AppColors.muted,
                indicatorColor: AppColors.gold,
                tabs: const [
                  Tab(
                    key: Key('moderation-tab-pending'),
                    icon: Icon(PhosphorIconsRegular.hourglassLow),
                    text: 'Bekleyenler',
                  ),
                  Tab(
                    key: Key('moderation-tab-reports'),
                    icon: Icon(PhosphorIconsRegular.flag),
                    text: 'Şikâyetler',
                  ),
                  Tab(
                    key: Key('moderation-tab-avatars'),
                    icon: Icon(PhosphorIconsRegular.userCircle),
                    text: 'Profil resimleri',
                  ),
                  Tab(
                    key: Key('moderation-tab-untagged'),
                    icon: Icon(PhosphorIconsRegular.listChecks),
                    text: 'Etiketsiz',
                  ),
                ],
              ),
              const Expanded(
                child: TabBarView(
                  children: [
                    _PendingTab(),
                    _ReportsTab(),
                    _AvatarsTab(),
                    _UntaggedTab(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Katmanlı gönderinin yönetici görünümü: kullanıcıların göreceği AYNI
/// çiziciyle önizleme (zaman kaydırıcılı) + EKSİKSİZ katman listesi. Liste
/// asıl güvencedir: her serbest yazı tam metniyle, her görsel küçük resmiyle,
/// her ayet çözülmüş metniyle görünür; hiçbir şey kısaltılmaz.
@visibleForTesting
class LayersReview extends StatefulWidget {
  const LayersReview({
    super.key,
    required this.layers,
    required this.durationSec,
    this.backgroundUrl,
    this.square = false,
  });

  final List<StudioLayer> layers;
  final double durationSec;
  final String? backgroundUrl;

  /// Kare (1:1) gönderi: önizleme ve katmanlar 360×360 tuvalde.
  final bool square;

  @override
  State<LayersReview> createState() => _LayersReviewState();
}

class _LayersReviewState extends State<LayersReview> {
  double _t = 0;

  @override
  Widget build(BuildContext context) {
    final bg = widget.backgroundUrl;
    return Column(
      key: const Key('moderation_layers'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${widget.layers.length} katman',
          style: AppTypography.body(
            size: 13.5,
            weight: FontWeight.w700,
            color: AppColors.cream,
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 180,
              height: widget.square ? 180 : 320,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (bg != null)
                    Image.network(
                      bg,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const ColoredBox(color: Colors.black),
                    )
                  else
                    const ColoredBox(color: Colors.black),
                  FittedBox(
                    child: LayerStack(
                      layers: widget.layers,
                      t: _t,
                      designSize: Size(360, widget.square ? 360 : 640),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Slider(
          key: const Key('moderation_layers_time'),
          value: _t.clamp(0, widget.durationSec),
          max: widget.durationSec,
          activeColor: AppColors.gold,
          onChanged: (v) => setState(() => _t = v),
        ),
        for (final l in widget.layers) _LayerReviewRow(layer: l),
      ],
    );
  }
}

class _LayerReviewRow extends ConsumerWidget {
  const _LayerReviewRow({required this.layer});
  final StudioLayer layer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = layer.frame;
    final time =
        '${f.startSec.toStringAsFixed(1)}–${f.endSec.toStringAsFixed(1)} sn';
    final body = AppTypography.body(size: 13.5, color: AppColors.cream);
    final Widget detail = switch (layer) {
      TextLayer l => Text(l.text, style: body),
      AyahLayer l => () {
        final meals = [
          for (final x
              in ref.watch(surahAyahsProvider(l.surah)).value ?? const [])
            if (x.numberInSurah >= l.ayah && x.numberInSurah <= l.ayahTo)
              x.meal,
        ];
        final label = l.ayahTo == l.ayah
            ? '${l.surah}:${l.ayah}'
            : '${l.surah}:${l.ayah}-${l.ayahTo}';
        return Text(
          '$label · ${l.mode.label}'
          '${meals.isEmpty ? '' : '\n${meals.join(' ')}'}',
          style: body,
        );
      }(),
      ImageLayer l => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          l.url,
          width: 64,
          height: 64,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox.square(dimension: 64),
        ),
      ),
      StickerLayer l => Row(
        children: [
          Icon(kStickers[l.key], color: AppColors.gold, size: 28),
          const SizedBox(width: 8),
          Text('Uygulama çıkartması (${l.key})', style: body),
        ],
      ),
      BoxLayer _ => Text('Renkli kutu (metin yok)', style: body),
      // Katman videosu yukarıdaki önizlemede oynar.
      VideoLayer l => Text(
        'Kullanıcı videosu · ${l.durationSec.toStringAsFixed(1)} sn '
        '${l.sound ? '(sesli) ' : ''}(önizlemede oynar)',
        style: body,
      ),
      AudioLayer l => UserAudioReview(url: l.url),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(layerIcon(layer), size: 18, color: AppColors.goldInk),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${layer.typeLabel} · $time',
                  style: AppTypography.body(size: 12, color: AppColors.muted),
                ),
                const SizedBox(height: 2),
                detail,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Onay bekleyen profil resimleri. Onay → `profiles.avatar_url` (herkese
/// görünür); red → yalnız kuyruktan düşer, kullanıcının mevcut resmi kalır.
class _AvatarsTab extends ConsumerWidget {
  const _AvatarsTab();

  Future<void> _decide(
    BuildContext context,
    WidgetRef ref,
    String userId, {
    required String url,
    required bool approve,
  }) async {
    if (!approve) {
      final ok = await _confirm(
        context,
        title: 'Profil resmini reddet',
        message: 'Bu resim profilde gösterilmeyecek. İşlemi onaylıyor musunuz?',
        confirmLabel: 'Reddet',
      );
      if (!ok || !context.mounted) return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(profileRepositoryProvider)
          .moderateAvatar(userId, url: url, approve: approve);
      ref
        ..invalidate(pendingAvatarsProvider)
        ..invalidate(cloudReelsProvider); // reels avatarı tazelensin
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            approve ? 'Profil resmi onaylandı.' : 'Profil resmi reddedildi.',
          ),
        ),
      );
    } catch (e) {
      // Karar reddedildiyse (ör. kullanıcı yeni resim gönderdi) liste tazelensin.
      ref.invalidate(pendingAvatarsProvider);
      messenger.showSnackBar(SnackBar(content: Text(_errorText(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _asyncList<Map<String, dynamic>>(
      ref.watch(pendingAvatarsProvider),
      emptyIcon: PhosphorIconsFill.sealCheck,
      emptyMessage: 'Bekleyen profil resmi yok.',
      builder: (rows) => RefreshIndicator(
        onRefresh: () async => ref.invalidate(pendingAvatarsProvider),
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          itemCount: rows.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (_, i) {
            final row = rows[i];
            final userId = row['user_id'] as String;
            final url = row['url'] as String;
            final name =
                _embedded(row, 'profiles')?['display_name'] as String? ??
                'Kullanıcı';
            return AppCard(
              key: Key('moderation-avatar-$userId'),
              child: Row(
                children: [
                  ClipOval(
                    child: Image.network(
                      url,
                      width: 72,
                      height: 72,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => SizedBox.square(
                        dimension: 72,
                        child: Icon(
                          PhosphorIconsRegular.warningCircle,
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.body(
                            size: 15,
                            weight: FontWeight.w700,
                            color: AppColors.cream,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton(
                                key: Key('moderation-avatar-approve-$userId'),
                                onPressed: () => _decide(
                                  context,
                                  ref,
                                  userId,
                                  url: url,
                                  approve: true,
                                ),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  backgroundColor: AppColors.success,
                                  foregroundColor: AppColors.onGold,
                                ),
                                child: const Text('Onayla'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton(
                                key: Key('moderation-avatar-reject-$userId'),
                                onPressed: () => _decide(
                                  context,
                                  ref,
                                  userId,
                                  url: url,
                                  approve: false,
                                ),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  side: BorderSide(
                                    color: AppColors.danger.withValues(
                                      alpha: 0.4,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  'Reddet',
                                  style: AppTypography.body(
                                    size: 14,
                                    color: AppColors.danger,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Videodan ayrılan kullanıcı sesini dinlet (moderatör Reels'te çalacak sesi
/// onaydan önce duysun).
class UserAudioReview extends ConsumerStatefulWidget {
  const UserAudioReview({super.key, required this.url});
  final String url;

  @override
  ConsumerState<UserAudioReview> createState() => _UserAudioReviewState();
}

class _UserAudioReviewState extends ConsumerState<UserAudioReview> {
  bool _playing = false;

  Future<void> _toggle() async {
    final audio = ref.read(reelAudioServiceProvider);
    if (_playing) {
      await audio.pause();
      if (mounted) setState(() => _playing = false);
      return;
    }
    setState(() => _playing = true);
    try {
      await audio.playUrl(widget.url, title: 'Moderasyon');
    } catch (_) {
      if (mounted) setState(() => _playing = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    key: const Key('moderation_user_audio'),
    style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
    onPressed: _toggle,
    icon: Icon(
      _playing ? PhosphorIconsFill.pause : PhosphorIconsFill.play,
      size: 18,
    ),
    label: Text(
      _playing ? 'Durdur' : 'Kullanıcının sesini dinle (videodan ayrıldı)',
    ),
  );
}

class _PendingTab extends ConsumerWidget {
  const _PendingTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _asyncList<FeedPost>(
      ref.watch(pendingPostsProvider),
      emptyIcon: PhosphorIconsFill.sealCheck,
      emptyMessage: 'Bekleyen içerik yok.\nKuyruk temiz.',
      builder: (posts) => RefreshIndicator(
        onRefresh: () async => ref.invalidate(pendingPostsProvider),
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          itemCount: posts.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (_, i) {
            final post = posts[i];
            return AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ContentPreview(
                    thumbnailUrl: post.thumbnailUrl,
                    title: post.authorName,
                    subtitle: post.reference.isNotEmpty
                        ? post.reference
                        : (post.isVideo ? 'Video gönderisi' : 'Görsel reel'),
                    body: post.meal,
                  ),
                  if (post.caption.trim().isNotEmpty &&
                      post.caption.trim() != post.meal.trim()) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Açıklama: ${post.caption}',
                      key: const Key('moderation_caption'),
                      style: AppTypography.body(
                        size: 13.5,
                        color: AppColors.cream,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  _TagsEditor(
                    post: post,
                    onSaved: () => ref.invalidate(pendingPostsProvider),
                  ),
                  if (post.userAudioUrl != null) ...[
                    const SizedBox(height: 10),
                    UserAudioReview(url: post.userAudioUrl!),
                  ],
                  if (post.layers.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    LayersReview(
                      layers: post.layers,
                      durationSec: post.durationSec ?? 5,
                      backgroundUrl: post.isVideo ? null : post.thumbnailUrl,
                      square: post.square,
                    ),
                  ],
                  if (post.mealCues.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      _cueSummary(post.mealCues),
                      key: const Key('moderation_cue_summary'),
                      style: AppTypography.body(
                        size: 13,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: Key('moderation-approve-${post.id}'),
                          onPressed: () =>
                              _setStatus(context, ref, post.id, 'approved'),
                          icon: const Icon(
                            PhosphorIconsRegular.check,
                            size: 18,
                          ),
                          label: const Text('Onayla'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            backgroundColor: AppColors.success,
                            foregroundColor: AppColors.onGold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: Key('moderation-reject-${post.id}'),
                          onPressed: () async {
                            final ok = await _confirm(
                              context,
                              title: 'İçeriği reddet',
                              message:
                                  'Bu içerik yayına alınmayacak ve yazarı dışında '
                                  'kimseye görünmeyecek. İşlemi onaylıyor musunuz?',
                              confirmLabel: 'Reddet',
                            );
                            if (!ok || !context.mounted) return;
                            await _setStatus(context, ref, post.id, 'rejected');
                          },
                          icon: Icon(
                            PhosphorIconsRegular.x,
                            size: 18,
                            color: AppColors.danger,
                          ),
                          label: Text(
                            'Reddet',
                            style: AppTypography.body(
                              size: 14,
                              color: AppColors.danger,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            side: BorderSide(
                              color: AppColors.danger.withValues(alpha: 0.4),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ReportsTab extends ConsumerWidget {
  const _ReportsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _asyncList<Map<String, dynamic>>(
      ref.watch(reportsProvider),
      emptyIcon: PhosphorIconsRegular.shieldCheck,
      emptyMessage: 'Bekleyen şikâyet yok.',
      builder: (rows) => RefreshIndicator(
        onRefresh: () async => ref.invalidate(reportsProvider),
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          itemCount: rows.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (_, i) {
            final row = rows[i];
            final post = _embedded(row, 'feed_posts');
            final comment = _embedded(row, 'comments');
            final reporter =
                _embedded(row, 'profiles')?['display_name'] as String? ??
                'Kullanıcı';
            final removed = post?['status'] == 'rejected';
            return AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        PhosphorIconsFill.flag,
                        size: 18,
                        color: AppColors.danger,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          row['reason'] as String? ?? 'Şikâyet',
                          style: AppTypography.body(
                            size: 14,
                            weight: FontWeight.w600,
                            color: AppColors.cream,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Bildiren: $reporter',
                    style: AppTypography.body(size: 12, color: AppColors.muted),
                  ),
                  const SizedBox(height: 12),
                  if (post != null) ...[
                    _ContentPreview(
                      thumbnailUrl: post['thumbnail_url'] as String?,
                      title: post['kind'] == 'video'
                          ? 'Video gönderisi'
                          : 'Görsel reel',
                      subtitle: post['reference'] as String? ?? '',
                      body: (post['caption'] as String?)?.isNotEmpty == true
                          ? post['caption'] as String
                          : post['meal'] as String? ?? '',
                    ),
                    if (post['user_audio_url'] is String) ...[
                      const SizedBox(height: 10),
                      UserAudioReview(url: post['user_audio_url'] as String),
                    ],
                  ] else if (comment != null) ...[
                    // Yazar + tam metin: yönetici kararını görerek versin.
                    // `maxLines` YOK — kırpılan kısım tam da şikâyet edilen
                    // bölüm olabilir.
                    Text(
                      _embedded(comment, 'profiles')?['display_name']
                              as String? ??
                          'Kullanıcı',
                      style: AppTypography.body(
                        size: 13,
                        weight: FontWeight.w600,
                        color: AppColors.cream,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '“${comment['body'] as String? ?? ''}”',
                      style: AppTypography.body(
                        size: 14,
                        color: AppColors.cream2,
                      ),
                    ),
                  ] else
                    Text(
                      'Raporlanan içerik bulunamadı (silinmiş olabilir).',
                      style: AppTypography.body(
                        size: 13,
                        color: AppColors.muted,
                      ),
                    ),
                  const SizedBox(height: 14),
                  if (post != null && !removed)
                    OutlinedButton.icon(
                      key: Key('report-remove-${row['id']}'),
                      onPressed: () async {
                        final ok = await _confirm(
                          context,
                          title: 'İçeriği kaldır',
                          message:
                              'Bu içerik akıştan kaldırılacak. İşlemi onaylıyor musunuz?',
                          confirmLabel: 'Kaldır',
                        );
                        if (!ok || !context.mounted) return;
                        await _setStatus(
                          context,
                          ref,
                          post['id'] as String,
                          'rejected',
                        );
                      },
                      icon: Icon(
                        PhosphorIconsRegular.trash,
                        size: 18,
                        color: AppColors.danger,
                      ),
                      label: Text(
                        'İçeriği kaldır',
                        style: AppTypography.body(
                          size: 14,
                          color: AppColors.danger,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        side: BorderSide(
                          color: AppColors.danger.withValues(alpha: 0.4),
                        ),
                      ),
                    )
                  else if (removed)
                    Row(
                      children: [
                        Icon(
                          PhosphorIconsRegular.checkCircle,
                          size: 18,
                          color: AppColors.success,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Bu içerik kaldırıldı.',
                          style: AppTypography.body(
                            size: 13,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    )
                  else if (comment != null)
                    OutlinedButton.icon(
                      key: Key('report-delete-comment-${row['id']}'),
                      onPressed: () =>
                          _deleteComment(context, ref, comment['id'] as String),
                      icon: Icon(
                        PhosphorIconsRegular.trash,
                        size: 18,
                        color: AppColors.danger,
                      ),
                      label: Text(
                        'Yorumu sil',
                        style: AppTypography.body(
                          size: 14,
                          color: AppColors.danger,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        side: BorderSide(
                          color: AppColors.danger.withValues(alpha: 0.4),
                        ),
                      ),
                    )
                  else
                    // Hedef içerik zaten silinmiş — yukarıda bilgilendirildi,
                    // alınacak bir aksiyon kalmadı.
                    const SizedBox.shrink(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Küçük görsel + başlık/alt başlık + metin önizlemesi — kuyrukta ve şikâyette ortak.
class _ContentPreview extends StatelessWidget {
  const _ContentPreview({
    required this.title,
    required this.subtitle,
    required this.body,
    this.thumbnailUrl,
  });

  final String title;
  final String subtitle;
  final String body;
  final String? thumbnailUrl;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (thumbnailUrl != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(
                  thumbnailUrl!,
                  width: 56,
                  height: 56,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTypography.body(
                      size: 15,
                      weight: FontWeight.w600,
                      color: AppColors.cream,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      style: AppTypography.body(
                        size: 12,
                        color: AppColors.goldInk,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (body.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            body,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.body(size: 14, color: AppColors.cream2),
          ),
        ],
      ],
    );
  }
}

/// Kullanıcının engellediği hesaplar — engel buradan geri alınabilir.
class BlockedUsersScreen extends ConsumerWidget {
  const BlockedUsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppHeader(title: 'Engellenen kullanıcılar'),
            Expanded(
              child: _asyncList<Map<String, dynamic>>(
                ref.watch(blockedUsersProvider),
                emptyIcon: PhosphorIconsRegular.userMinus,
                emptyMessage:
                    'Engellediğiniz kullanıcı yok.\n'
                    'Bir gönderinin sağ üstündeki menüden kullanıcı engelleyebilirsiniz.',
                builder: (rows) => ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (_, i) {
                    final row = rows[i];
                    final userId = row['blocked_id'] as String;
                    final profile = _embedded(row, 'profiles');
                    final name =
                        profile?['display_name'] as String? ?? 'Kullanıcı';
                    final avatar = profile?['avatar_url'] as String?;
                    return AppCard(
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor: AppColors.goldFaint,
                            backgroundImage: avatar != null
                                ? NetworkImage(avatar)
                                : null,
                            child: avatar == null
                                ? Icon(
                                    PhosphorIconsRegular.user,
                                    size: 20,
                                    color: AppColors.goldInk,
                                  )
                                : null,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              name,
                              style: AppTypography.body(
                                size: 15,
                                color: AppColors.cream,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            key: Key('unblock-$userId'),
                            onPressed: () =>
                                _unblock(context, ref, userId, name),
                            icon: const Icon(
                              PhosphorIconsRegular.lockOpen,
                              size: 18,
                            ),
                            label: const Text('Engeli kaldır'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              foregroundColor: AppColors.goldInk,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _unblock(
    BuildContext context,
    WidgetRef ref,
    String userId,
    String name,
  ) async {
    final ok = await _confirm(
      context,
      title: 'Engeli kaldır',
      message:
          '$name adlı kullanıcının gönderileri akışınızda yeniden görünecek. '
          'İşlemi onaylıyor musunuz?',
      confirmLabel: 'Engeli kaldır',
    );
    if (!ok || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(socialRepositoryProvider).unblockUser(userId);
      ref
        ..invalidate(blockedUsersProvider)
        ..invalidate(cloudReelsProvider);
      messenger.showSnackBar(
        const SnackBar(content: Text('Engel kaldırıldı.')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_errorText(e))));
    }
  }
}

// ── Etiketler (Keşfet) ───────────────────────────────────────────────────────

/// Onaylı ama etiketsiz eski reels'ler: yönetici Keşfet için etiketler.
class _UntaggedTab extends ConsumerWidget {
  const _UntaggedTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _asyncList<FeedPost>(
      ref.watch(untaggedPostsProvider),
      emptyIcon: PhosphorIconsFill.sealCheck,
      emptyMessage: 'Etiketsiz reels yok.',
      builder: (posts) => RefreshIndicator(
        onRefresh: () async => ref.invalidate(untaggedPostsProvider),
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          itemCount: posts.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (_, i) {
            final post = posts[i];
            return AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ContentPreview(
                    thumbnailUrl: post.thumbnailUrl,
                    title: post.authorName,
                    subtitle: post.reference.isNotEmpty
                        ? post.reference
                        : (post.isVideo ? 'Video gönderisi' : 'Görsel reel'),
                    body: post.caption.isNotEmpty ? post.caption : post.meal,
                  ),
                  const SizedBox(height: 10),
                  _TagsEditor(
                    post: post,
                    onSaved: () => ref.invalidate(untaggedPostsProvider),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Gönderinin etiketleri + yöneticiye "Etiketleri düzenle".
class _TagsEditor extends ConsumerWidget {
  const _TagsEditor({required this.post, required this.onSaved});
  final FeedPost post;
  final VoidCallback onSaved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(reelTagsProvider).value ?? kFallbackReelTags;
    return Row(
      children: [
        Expanded(
          child: Text(
            post.tags.isEmpty
                ? 'Etiket yok'
                : post.tags.map((t) => '#${reelTagLabel(t, all)}').join('  '),
            key: Key('moderation-tags-${post.id}'),
            style: AppTypography.body(
              size: 13,
              color: post.tags.isEmpty ? AppColors.muted : AppColors.goldInk,
            ),
          ),
        ),
        TextButton.icon(
          key: Key('moderation-edit-tags-${post.id}'),
          onPressed: () async {
            final saved = await showModalBottomSheet<bool>(
              context: context,
              isScrollControlled: true,
              builder: (_) => _TagEditSheet(post: post),
            );
            if (saved == true) onSaved();
          },
          icon: const Icon(PhosphorIconsRegular.pencilSimple, size: 16),
          label: const Text('Etiketleri düzenle'),
        ),
      ],
    );
  }
}

class _TagEditSheet extends ConsumerStatefulWidget {
  const _TagEditSheet({required this.post});
  final FeedPost post;

  @override
  ConsumerState<_TagEditSheet> createState() => _TagEditSheetState();
}

class _TagEditSheetState extends ConsumerState<_TagEditSheet> {
  late List<String> _tags = [...widget.post.tags];
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    final c = ref.read(supabaseClientProvider);
    if (c == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await updatePostTags(c, widget.post.id, _tags);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Kaydedilemedi: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 20, 20, sheetBottomPadding(context)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Etiketleri düzenle', style: AppTypography.display(size: 20)),
          const SizedBox(height: 14),
          ReelTagPicker(
            initiallyExpanded: true,
            selected: _tags,
            onChanged: _busy ? (_) {} : (t) => setState(() => _tags = t),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: AppTypography.body(size: 13, color: AppColors.danger),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('moderation-save-tags'),
            onPressed: _busy || _tags.length < kMinReelTags ? null : _save,
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
  }
}
