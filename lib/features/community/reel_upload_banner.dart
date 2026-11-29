import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/core/app_icons.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import 'reel_upload_queue.dart';

/// Ekranın üstünde, arka planda süren Reels yüklemesini gösteren ince hap.
/// `MaterialApp.builder` içinde tüm rotaların ÜSTÜNE çizilir (bkz. app.dart).
/// Yüklenirken/tamamlandıda dokunuşları geçirir; yalnız hata hâlinde
/// "Tekrar dene"/"Kapat" için dokunulabilir olur.
class ReelUploadBanner extends ConsumerWidget {
  const ReelUploadBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uploads = ref.watch(reelUploadProvider);
    // Öncelik: süren yükleme (ilerleme) > bekleyen hata (eylem ister) > tamamlandı.
    ReelUpload? pick(ReelUploadStatus st) =>
        uploads.where((u) => u.status == st).firstOrNull;
    final u =
        pick(ReelUploadStatus.uploading) ??
        pick(ReelUploadStatus.failed) ??
        pick(ReelUploadStatus.done);
    final queued =
        uploads.where((u) => u.status == ReelUploadStatus.uploading).length - 1;
    final interactive = u?.status == ReelUploadStatus.failed;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: IgnorePointer(
        ignoring: !interactive,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: AnimatedSwitcher(
              duration: AppDurations.fast,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, -0.4),
                    end: Offset.zero,
                  ).animate(a),
                  child: child,
                ),
              ),
              child: u == null
                  ? const SizedBox.shrink()
                  : KeyedSubtree(
                      // Yüzde değişiminde değil, yalnız durum değişiminde geçiş.
                      key: ValueKey('${u.id}-${u.status.name}'),
                      child: _Pill(
                        upload: u,
                        queued: queued,
                        onRetry: () =>
                            ref.read(reelUploadProvider.notifier).retry(u.id),
                        onDismiss: () =>
                            ref.read(reelUploadProvider.notifier).dismiss(u.id),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.upload,
    required this.queued,
    required this.onRetry,
    required this.onDismiss,
  });

  final ReelUpload upload;
  final int queued;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final u = upload;
    final pct = (u.progress * 100).round();
    final (IconData icon, Color tint, String title) = switch (u.status) {
      ReelUploadStatus.uploading => (
        PhosphorIconsRegular.uploadSimple,
        AppColors.goldBright,
        'Reels yükleniyor · %$pct',
      ),
      ReelUploadStatus.done => (
        PhosphorIconsRegular.checkCircle,
        AppColors.successSurface,
        'Yükleme tamamlandı',
      ),
      ReelUploadStatus.failed => (
        PhosphorIconsRegular.warning,
        AppColors.warning,
        'Yüklenemedi',
      ),
    };
    final subtitle = switch (u.status) {
      ReelUploadStatus.uploading => queued > 0 ? '$queued reel sırada' : '',
      _ => u.message,
    };

    return Semantics(
      liveRegion: true,
      label: [title, subtitle].where((s) => s.isNotEmpty).join('. '),
      excludeSemantics: u.status != ReelUploadStatus.failed,
      child: Material(
        key: const Key('reel_upload_banner'),
        color: AppColors.mediaLetterbox.withValues(alpha: 0.92),
        elevation: 4,
        shadowColor: Colors.black38,
        borderRadius: AppRadii.smAll,
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              child: Row(
                children: [
                  Icon(icon, size: 18, color: tint),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style:
                              AppTypography.body(
                                size: 13.5,
                                weight: FontWeight.w600,
                                color: AppColors.onMedia,
                              ).copyWith(
                                height: 1.25,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                        if (subtitle.isNotEmpty)
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.body(
                              size: 12,
                              color: AppColors.onMedia.withValues(alpha: 0.75),
                            ).copyWith(height: 1.3),
                          ),
                      ],
                    ),
                  ),
                  if (u.status == ReelUploadStatus.failed) ...[
                    TextButton(
                      key: const Key('reel_upload_retry'),
                      onPressed: onRetry,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.goldBright,
                        minimumSize: const Size(44, 44),
                      ),
                      child: const Text('Tekrar dene'),
                    ),
                    // `tooltip` YOK: bant Navigator'ın (Overlay'in) dışında
                    // çizilir, Tooltip orada "No Overlay" ile çöker.
                    IconButton(
                      key: const Key('reel_upload_dismiss'),
                      onPressed: onDismiss,
                      icon: Icon(
                        PhosphorIconsRegular.x,
                        semanticLabel: 'Kapat',
                        size: 18,
                        color: AppColors.onMedia,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (u.status == ReelUploadStatus.uploading)
              LinearProgressIndicator(
                value: u.progress,
                minHeight: 3,
                backgroundColor: Colors.white12,
                valueColor: const AlwaysStoppedAnimation(AppColors.goldBright),
              ),
          ],
        ),
      ),
    );
  }
}
