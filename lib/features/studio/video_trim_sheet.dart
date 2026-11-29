import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../data/video_trim.dart';
import '../../ui/core/app_icons.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';

/// Kesilmiş video en az bu kadar sürer.
const double kMinTrimSec = 3;

/// Aralığı `[0, total]` içinde ve en az [minSec] uzunlukta tutar. Kısa kalırsa
/// oynatılmayan uç ([movedStart] = başlangıç mı oynatıldı) itilir.
RangeValues clampTrimRange(
  RangeValues v,
  double total, {
  required bool movedStart,
  double minSec = kMinTrimSec,
}) {
  if (total <= minSec) return RangeValues(0, total);
  var s = v.start.clamp(0.0, total);
  var e = v.end.clamp(0.0, total);
  if (e - s < minSec) {
    if (movedStart) {
      s = e - minSec;
    } else {
      e = s + minSec;
    }
    if (s < 0) (s, e) = (0, minSec);
    if (e > total) (s, e) = (total - minSec, total);
  }
  return RangeValues(s, e);
}

String _clock(double sec) {
  final s = sec.floor();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// "Kırp" sayfası: aralık seç → cihazda yeniden kodlamadan kes. Yeni dosyayı
/// döndürür (çağıran eskisini siler); vazgeçilirse null.
Future<VideoTrimResult?> showVideoTrimSheet(
  BuildContext context,
  String path,
) => showModalBottomSheet<VideoTrimResult>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => VideoTrimSheet(path: path),
);

class VideoTrimSheet extends ConsumerStatefulWidget {
  const VideoTrimSheet({super.key, required this.path});
  final String path;

  @override
  ConsumerState<VideoTrimSheet> createState() => _VideoTrimSheetState();
}

class _VideoTrimSheetState extends ConsumerState<VideoTrimSheet> {
  late final VideoPlayerController _c = VideoPlayerController.file(
    File(widget.path),
  );
  bool _ready = false;
  bool _failed = false;
  bool _busy = false;
  String? _error;
  double _total = 0;
  RangeValues _range = const RangeValues(0, 0);

  @override
  void initState() {
    super.initState();
    _c
        .initialize()
        .then((_) {
          if (!mounted) return;
          _total = _c.value.duration.inMilliseconds / 1000;
          _range = RangeValues(0, _total);
          _c.addListener(_loop);
          setState(() => _ready = true);
        })
        .catchError((Object _) {
          if (mounted) setState(() => _failed = true);
        });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Önizleme yalnız seçili aralıkta döner.
  void _loop() {
    final p = _c.value.position.inMilliseconds / 1000;
    if (_c.value.isPlaying && p >= _range.end) _seek(_range.start);
  }

  void _seek(double sec) =>
      _c.seekTo(Duration(milliseconds: (sec * 1000).round()));

  void _onChanged(RangeValues v) {
    final movedStart = v.start != _range.start;
    final r = clampTrimRange(v, _total, movedStart: movedStart);
    _c.pause();
    setState(() => _range = r);
    _seek(movedStart ? r.start : r.end);
  }

  bool get _changed => _range.start > 0.05 || _range.end < _total - 0.05;

  Future<void> _apply() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    await _c.pause();
    try {
      final r = await ref
          .read(videoTrimServiceProvider)
          .trim(
            widget.path,
            startMs: (_range.start * 1000).round(),
            endMs: (_range.end * 1000).round(),
          );
      if (mounted) {
        Navigator.of(context).pop(r);
      } else {
        // Sayfa kesim sürerken kapatıldı: çıktı sahipsiz, önbellekte bırakma.
        try {
          File(r.path).deleteSync();
        } on FileSystemException {
          // yoksa sorun değil
        }
      }
    } on MissingPluginException {
      if (mounted) {
        setState(() => _error = 'Bu cihazda video kesme desteklenmiyor.');
      }
    } on PlatformException {
      if (mounted) {
        setState(() => _error = 'Video kesilemedi. Başka bir aralık dene.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = AppTypography.body(size: 13, color: AppColors.muted);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Videoyu Kırp',
            style: AppTypography.display(size: 24, color: AppColors.cream),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 280,
            child: ColoredBox(
              color: AppColors.mediaLetterbox,
              child: _failed
                  ? Center(
                      child: Text(
                        'Video oynatılamıyor',
                        style: AppTypography.body(color: AppColors.onMedia),
                      ),
                    )
                  : !_ready
                  ? const Center(child: CircularProgressIndicator())
                  : GestureDetector(
                      onTap: () => setState(
                        () => _c.value.isPlaying ? _c.pause() : _c.play(),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          AspectRatio(
                            aspectRatio: _c.value.aspectRatio,
                            child: VideoPlayer(_c),
                          ),
                          ValueListenableBuilder<VideoPlayerValue>(
                            valueListenable: _c,
                            builder: (_, v, _) => v.isPlaying
                                ? const SizedBox.shrink()
                                : const Icon(
                                    PhosphorIconsFill.play,
                                    size: 48,
                                    color: AppColors.onMedia,
                                    semanticLabel: 'Önizlemeyi oynat',
                                  ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          if (_ready) ...[
            RangeSlider(
              key: const Key('trim_range'),
              min: 0,
              max: _total,
              values: _range,
              onChanged: _busy || _total <= kMinTrimSec ? null : _onChanged,
              onChangeEnd: (_) {
                _seek(_range.start);
                _c.play();
              },
            ),
            Text(
              'Başlangıç ${_clock(_range.start)} · Bitiş ${_clock(_range.end)}'
              ' · ${(_range.end - _range.start).toStringAsFixed(1)} sn',
              key: const Key('trim_label'),
              textAlign: TextAlign.center,
              style: AppTypography.body(size: 14, weight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              'Kesim yeniden kodlamadan yapılır: başlangıç en yakın anahtar '
              'kareye kayabilir (genellikle 1–2 sn içinde). En az '
              '${kMinTrimSec.toInt()} sn.',
              textAlign: TextAlign.center,
              style: muted,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: AppTypography.body(size: 13, color: AppColors.danger),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 48),
                  ),
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: const Text('Vazgeç'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  key: const Key('trim_apply'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(44, 48),
                  ),
                  onPressed: _ready && _changed && !_busy ? _apply : null,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(PhosphorIconsRegular.scissors),
                  label: const Text('Kes'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
