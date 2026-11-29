import 'package:flutter/material.dart';

import '../../domain/studio_layers.dart';
import '../../ui/core/app_icons.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';

/// Katman zaman çizelgesi: katman başına bir iz. Çubuğun gövdesini sürükle =
/// kaydır; uçlarındaki tutamaçlar = başlangıç / bitiş. Dikey çizgi oynatma
/// konumudur; boş ize dokunmak oraya atlar.
///
/// İzler en üstteki katmandan başlar (katman listesiyle aynı sıra).
class LayerTimeline extends StatelessWidget {
  const LayerTimeline({
    super.key,
    required this.layers,
    required this.durationSec,
    required this.positionSec,
    required this.onTimes,
    this.selectedId,
    this.onSelect,
    this.onSeek,
  });

  final List<StudioLayer> layers;
  final double durationSec;
  final double positionSec;
  final String? selectedId;
  final void Function(String id, double start, double end) onTimes;
  final ValueChanged<String>? onSelect;
  final ValueChanged<double>? onSeek;

  static const double trackHeight = 44;
  static const double labelWidth = 64;

  @override
  Widget build(BuildContext context) {
    if (layers.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'Katman eklediğinde her biri burada kendi zaman izinde görünür.',
          textAlign: TextAlign.center,
          style: AppTypography.body(size: 13, color: AppColors.muted),
        ),
      );
    }
    final rows = layers.reversed.toList();
    return LayoutBuilder(
      builder: (context, c) {
        final trackW = (c.maxWidth - labelWidth).clamp(40.0, double.infinity);
        final pxPerSec = durationSec <= 0 ? 0.0 : trackW / durationSec;
        return Stack(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final l in rows)
                  _Track(
                    key: Key('layer_track_${l.id}'),
                    layer: l,
                    pxPerSec: pxPerSec,
                    trackWidth: trackW,
                    durationSec: durationSec,
                    selected: l.id == selectedId,
                    onTimes: onTimes,
                    onSelect: onSelect,
                    onSeek: onSeek,
                  ),
              ],
            ),
            // Oynatma çizgisi.
            Positioned(
              left: labelWidth + positionSec.clamp(0, durationSec) * pxPerSec,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Container(width: 2, color: AppColors.gold),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Track extends StatefulWidget {
  const _Track({
    super.key,
    required this.layer,
    required this.pxPerSec,
    required this.trackWidth,
    required this.durationSec,
    required this.selected,
    required this.onTimes,
    this.onSelect,
    this.onSeek,
  });

  final StudioLayer layer;
  final double pxPerSec;
  final double trackWidth;
  final double durationSec;
  final bool selected;
  final void Function(String id, double start, double end) onTimes;
  final ValueChanged<String>? onSelect;
  final ValueChanged<double>? onSeek;

  @override
  State<_Track> createState() => _TrackState();
}

enum _Drag { start, end, body }

class _TrackState extends State<_Track> {
  _Drag? _drag;
  double _s0 = 0, _e0 = 0, _dx = 0;

  static const double _handleHit = 22; // iki yanda 22 → 44 px dokunma hedefi

  void _begin(_Drag d) {
    widget.onSelect?.call(widget.layer.id);
    _drag = d;
    _s0 = widget.layer.frame.startSec;
    _e0 = widget.layer.frame.endSec;
    _dx = 0;
  }

  void _update(double deltaPx) {
    if (_drag == null || widget.pxPerSec <= 0) return;
    _dx += deltaPx;
    final dt = _dx / widget.pxPerSec;
    final span = _e0 - _s0;
    final (s, e) = switch (_drag!) {
      _Drag.start => (_s0 + dt, _e0),
      _Drag.end => (_s0, _e0 + dt),
      _Drag.body => () {
        final s = (_s0 + dt).clamp(0.0, widget.durationSec - span).toDouble();
        return (s, s + span);
      }(),
    };
    widget.onTimes(widget.layer.id, s, e);
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.layer.frame;
    final left = f.startSec * widget.pxPerSec;
    final width = ((f.endSec - f.startSec) * widget.pxPerSec).clamp(
      8.0,
      widget.trackWidth,
    );
    final color = widget.selected ? AppColors.gold : AppColors.goldSoft;
    return SizedBox(
      height: LayerTimeline.trackHeight,
      child: Row(
        children: [
          SizedBox(
            width: LayerTimeline.labelWidth,
            child: Row(
              children: [
                Icon(layerIcon(widget.layer), size: 16, color: AppColors.muted),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    widget.layer.typeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body(
                      size: 11.5,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // Boş ize dokun → oraya atla.
              onTapUp: (d) => widget.pxPerSec <= 0
                  ? null
                  : widget.onSeek?.call(d.localPosition.dx / widget.pxPerSec),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    top: 14,
                    bottom: 14,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.line,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  // Çubuk gövdesi.
                  Positioned(
                    left: left,
                    width: width,
                    top: 8,
                    bottom: 8,
                    child: Semantics(
                      label:
                          '${widget.layer.typeLabel} katmanı, '
                          '${f.startSec.toStringAsFixed(1)} ile '
                          '${f.endSec.toStringAsFixed(1)} saniye arası',
                      child: GestureDetector(
                        key: Key('layer_bar_${widget.layer.id}'),
                        onTap: () => widget.onSelect?.call(widget.layer.id),
                        onHorizontalDragStart: (_) => _begin(_Drag.body),
                        onHorizontalDragUpdate: (d) => _update(d.delta.dx),
                        onHorizontalDragEnd: (_) => _drag = null,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: color, width: 1.5),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Tutamaçlar (çubuğun iki ucu, 44 px dokunma alanı).
                  _handle(left, _Drag.start, 'start'),
                  _handle(left + width, _Drag.end, 'end'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _handle(double x, _Drag kind, String name) => Positioned(
    left: x - _handleHit,
    width: _handleHit * 2,
    top: 0,
    bottom: 0,
    child: GestureDetector(
      key: Key('layer_${name}_${widget.layer.id}'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => _begin(kind),
      onHorizontalDragUpdate: (d) => _update(d.delta.dx),
      onHorizontalDragEnd: (_) => _drag = null,
      child: Center(
        child: Container(
          width: 6,
          height: 26,
          decoration: BoxDecoration(
            color: widget.selected ? AppColors.gold : AppColors.goldSoft,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    ),
  );
}

/// Katman türünün ikonu (liste + zaman çizelgesi).
IconData layerIcon(StudioLayer l) => switch (l) {
  TextLayer _ => PhosphorIconsRegular.textT,
  AyahLayer _ => PhosphorIconsRegular.bookOpen,
  ImageLayer _ => PhosphorIconsRegular.image,
  VideoLayer _ => PhosphorIconsRegular.videoCamera,
  AudioLayer _ => PhosphorIconsRegular.speakerHigh,
  StickerLayer _ => PhosphorIconsRegular.sparkle,
  BoxLayer _ => PhosphorIconsRegular.square,
};
