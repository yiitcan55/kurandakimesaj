import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../domain/studio_card.dart' show kMaxPostSec;
import '../../domain/studio_layers.dart';
import '../../ui/core/app_icons.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../meal_edit/ayah_range_sheet.dart';
import 'color_palette.dart';
import 'layer_stack.dart' show kStickers;
import 'layer_timeline.dart';
import 'studio_fonts.dart';
import 'studio_layers_controller.dart';

/// Araç çubuğundan eklenebilen katman türleri.
enum NewLayerKind { text, ayah, image, video, sticker, box }

/// Galeriden seçilmiş (gerekirse kırpılmış) video: yol, en/boy, süre (sn).
typedef PickedLayerVideo = ({String path, double aspect, double sec});

/// Yeni katman ekler (Ayet / Görsel / Çıkartma önce kendi seçicisini açar).
/// Eklenen katman seçili olur ve Katmanlar panelinde görünür. Eklendiyse true.
Future<bool> addStudioLayer(
  BuildContext context,
  WidgetRef ref,
  NewLayerKind kind,
  double durationSec, {
  Future<PickedLayerVideo?> Function()? pickVideo,
}) async {
  LayerFrame frame({double y = 0.5}) =>
      LayerFrame(id: newLayerId(), startSec: 0, endSec: durationSec, y: y);

  bool add(StudioLayer l) {
    if (ref.read(studioLayersProvider.notifier).add(l)) return true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          l is ImageLayer
              ? 'En fazla $kMaxImageLayers görsel katmanı eklenebilir.'
              : 'En fazla $kMaxLayers katman eklenebilir.',
        ),
      ),
    );
    return false;
  }

  switch (kind) {
    case NewLayerKind.text:
      return add(TextLayer(frame(y: 0.3), text: 'Yazınız'));
    case NewLayerKind.box:
      return add(BoxLayer(frame(y: 0.75)));
    case NewLayerKind.ayah:
      final pick = await showAyahRangeSheet(
        context,
        maxAyahs: kMaxAyahsTogether,
      );
      if (pick == null || !context.mounted) return false;
      final n = pick.to - pick.from + 1;
      final place = await showAyahPlacementSheet(context, durationSec, n);
      if (place == null || !context.mounted) return false;
      if (place.together) {
        return add(
          AyahLayer(
            LayerFrame(
              id: newLayerId(),
              startSec: place.start,
              endSec: place.end,
            ),
            surah: pick.surah,
            ayah: pick.from,
            ayahTo: pick.to,
          ),
        );
      }
      // Sırayla: ayetler seçilen aralığa eşit bölünür (sonra izden ayarlanır).
      final slot = (place.end - place.start) / n;
      var any = false;
      for (var i = 0; i < n; i++) {
        any |= add(
          AyahLayer(
            LayerFrame(
              id: newLayerId(),
              startSec: place.start + i * slot,
              endSec: i == n - 1 ? place.end : place.start + (i + 1) * slot,
            ),
            surah: pick.surah,
            ayah: pick.from + i,
          ),
        );
      }
      return any;
    case NewLayerKind.image:
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1080,
        maxHeight: 1080,
        imageQuality: 85,
      );
      if (file == null || !context.mounted) return false;
      var aspect = 1.0;
      try {
        final img = await decodeImageFromList(
          await File(file.path).readAsBytes(),
        );
        aspect = (img.width / img.height).clamp(0.2, 5.0);
        img.dispose();
      } catch (_) {
        // Ölçü okunamazsa kare kabul edilir; görsel yine çizilir.
      }
      if (!context.mounted) return false;
      return add(ImageLayer(frame(), url: file.path, aspect: aspect));
    case NewLayerKind.video:
      final v = await pickVideo?.call();
      if (v == null || !context.mounted) return false;
      return add(
        VideoLayer(
          LayerFrame(
            id: newLayerId(),
            startSec: 0,
            // Kırpılmaz: Reels süresi en uzun öğeye göre uzar.
            endSec: v.sec.clamp(kMinLayerSpan, kMaxPostSec).toDouble(),
          ),
          url: v.path,
          aspect: v.aspect.clamp(0.2, 5.0),
          durationSec: v.sec.clamp(0.1, 600.0),
        ),
      );
    case NewLayerKind.sticker:
      final key = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => GridView.count(
          crossAxisCount: 5,
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            for (final e in kStickers.entries)
              IconButton(
                key: Key('sticker_${e.key}'),
                tooltip: e.key,
                onPressed: () => Navigator.of(ctx).pop(e.key),
                icon: Icon(e.value, size: 32, color: const Color(0xFFE8C66A)),
              ),
          ],
        ),
      );
      if (key == null || !context.mounted) return false;
      return add(StickerLayer(frame(y: 0.3), key: key));
  }
}

/// Ayet aralığı nasıl görünsün: [together] → tek kutuda birlikte; değilse
/// ayetler [start]–[end] arasında sırayla akar.
typedef AyahPlacement = ({bool together, double start, double end});

Future<AyahPlacement?> showAyahPlacementSheet(
  BuildContext context,
  double durationSec,
  int count,
) {
  var together = false;
  var range = RangeValues(0, durationSec);
  return showModalBottomSheet<AyahPlacement>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Ayetler nasıl görünsün?',
              style: AppTypography.display(size: 20),
            ),
            const SizedBox(height: 12),
            if (count > 1)
              SegmentedButton<bool>(
                key: const Key('ayah_place_mode'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Sırayla aksın')),
                  ButtonSegment(value: true, label: Text('Hepsi birlikte')),
                ],
                selected: {together},
                onSelectionChanged: (v) => setSheet(() => together = v.first),
              ),
            const SizedBox(height: 14),
            Text(
              together || count == 1
                  ? 'Ekranda kalacağı aralık'
                  : '$count ayet bu aralıkta sırayla akar',
              style: AppTypography.body(size: 13, color: AppColors.muted),
            ),
            RangeSlider(
              key: const Key('ayah_place_range'),
              values: range,
              max: durationSec,
              labels: RangeLabels(
                '${range.start.toStringAsFixed(1)} sn',
                '${range.end.toStringAsFixed(1)} sn',
              ),
              divisions: (durationSec * 10).round().clamp(1, 6000),
              onChanged: (v) {
                if (v.end - v.start >= kMinLayerSpan) setSheet(() => range = v);
              },
            ),
            Text(
              '${range.start.toStringAsFixed(1)} sn – '
              '${range.end.toStringAsFixed(1)} sn',
              textAlign: TextAlign.center,
              style: AppTypography.body(size: 13),
            ),
            const SizedBox(height: 14),
            FilledButton(
              key: const Key('ayah_place_ok'),
              onPressed: () => Navigator.of(ctx).pop((
                together: together && count > 1,
                start: range.start,
                end: range.end,
              )),
              child: const Text('Ekle'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Medya satırı (arka plan videosu / videonun sesi / ayrılan ses): katman
/// satırı görünümünde, yalnız sil düğmeli.
class StudioMediaRow extends StatelessWidget {
  const StudioMediaRow({
    super.key,
    required this.icon,
    required this.label,
    this.deleteTooltip = 'Sil',
    this.onDelete,
    this.onEdit,
    this.actions = const [],
  });
  final IconData icon;
  final String label;
  final String deleteTooltip;

  /// null → işlem sürüyor (düğme kilitli).
  final VoidCallback? onDelete;

  /// Öğenin düzenlendiği paneli açar (null → düğme yok).
  final VoidCallback? onEdit;

  /// Satırın altında küçük eylem düğmeleri (ses aç/kapa, sesi ayır…).
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        height: 48,
        child: Row(
          children: [
            const SizedBox(width: 40),
            Icon(icon, size: 18, color: AppColors.goldInk),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.body(size: 13.5, color: AppColors.cream),
              ),
            ),
            if (onEdit != null)
              IconButton(
                tooltip: 'Düzenle',
                onPressed: onEdit,
                icon: const Icon(PhosphorIconsRegular.pencilSimple, size: 20),
              ),
            IconButton(
              tooltip: deleteTooltip,
              onPressed: onDelete,
              icon: Icon(
                PhosphorIconsRegular.trash,
                size: 20,
                color: AppColors.danger,
              ),
            ),
          ],
        ),
      ),
      if (actions.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(left: 66, bottom: 4),
          child: Wrap(spacing: 6, runSpacing: 4, children: actions),
        ),
    ],
  );
}

/// Video Edit "Katmanlar" paneli: eklenen katmanlar (sırala, gizle, sil) +
/// arka plan medyası ([media]), seçili katmanın özellikleri, zaman izi.
/// Katmanlar araç çubuğundan eklenir ([addStudioLayer]).
///
/// Tüm durum [studioLayersProvider]'da; bu widget yalnız gösterir ve
/// denetleyiciyi çağırır.
class StudioLayersPanel extends ConsumerWidget {
  const StudioLayersPanel({
    super.key,
    required this.durationSec,
    required this.positionSec,
    this.onSeek,
    this.media = const [],
    this.onFindAyahs,
    this.onSplitAudio,
  });

  final double durationSec;
  final double positionSec;
  final ValueChanged<double>? onSeek;

  /// Video katmanı için "Ayet ve meal bul" (null → düğme yok).
  final void Function(VideoLayer layer)? onFindAyahs;

  /// Video katmanının sesini ayrı ses katmanına çıkar ([dropVideo]: görüntüyü
  /// sil, ses kalsın). null → düğmeler yok.
  final void Function(VideoLayer layer, {required bool dropVideo})?
  onSplitAudio;

  /// Arka plan medyası satırları ([StudioMediaRow]); katmanların altında.
  final List<Widget> media;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(studioLayersProvider);
    final ctrl = ref.read(studioLayersProvider.notifier);
    final rows = st.layers.reversed.toList(); // en üstteki ilk satırda
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Katmanlar', style: AppTypography.display(size: 20)),
        const SizedBox(height: 10),
        if (rows.isEmpty)
          Text(
            'Üstteki Yazı, Ayet, Görsel, Çıkartma ya da Kutu ile ekle. '
            'Önizlemede sürükleyerek taşı, iki parmakla büyüt ve döndür.',
            style: AppTypography.body(size: 13, color: AppColors.muted),
          )
        else
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: ctrl.reorderFromTop,
            children: [
              for (final (i, l) in rows.indexed)
                _LayerRow(
                  key: ValueKey(l.id),
                  index: i,
                  layer: l,
                  selected: l.id == st.selectedId,
                  hidden: st.hidden.contains(l.id),
                  onTap: () => ctrl.select(l.id),
                  onToggleHidden: () => ctrl.toggleHidden(l.id),
                  onDelete: () => ctrl.remove(l.id),
                ),
            ],
          ),
        ...media,
        if (st.selected != null) ...[
          const SizedBox(height: 12),
          _LayerProperties(
            key: ValueKey('props_${st.selected!.id}'),
            onFindAyahs: onFindAyahs,
            onSplitAudio: onSplitAudio,
          ),
        ],
        const SizedBox(height: 14),
        Text(
          'Zaman · her katmanın başlangıç ve bitişi',
          style: AppTypography.body(
            size: 13,
            weight: FontWeight.w600,
            color: AppColors.cream2,
          ),
        ),
        const SizedBox(height: 6),
        LayerTimeline(
          layers: st.layers,
          durationSec: durationSec,
          positionSec: positionSec,
          selectedId: st.selectedId,
          onSelect: ctrl.select,
          onSeek: onSeek,
          onTimes: (id, s, e) => ctrl.setTimes(id, s, e, durationSec),
        ),
      ],
    );
  }
}

/// Katman satırı: sürükleme tutamağı, tür + kısa etiket, gizle, sil.
class _LayerRow extends StatelessWidget {
  const _LayerRow({
    super.key,
    required this.index,
    required this.layer,
    required this.selected,
    required this.hidden,
    required this.onTap,
    required this.onToggleHidden,
    required this.onDelete,
  });

  final int index;
  final StudioLayer layer;
  final bool selected;
  final bool hidden;
  final VoidCallback onTap;
  final VoidCallback onToggleHidden;
  final VoidCallback onDelete;

  String get _label => switch (layer) {
    TextLayer l => l.text.replaceAll('\n', ' '),
    AyahLayer l =>
      '${l.surah}:${l.ayah}${l.ayahTo == l.ayah ? '' : '-${l.ayahTo}'}'
          ' · ${l.mode.label}',
    ImageLayer _ => 'Galeri görseli',
    VideoLayer l =>
      'Galeri videosu · ${l.durationSec.toStringAsFixed(1)} sn'
          '${l.sound ? ' · sesli' : ''}',
    AudioLayer l => 'Ayrılan ses · ${l.durationSec.toStringAsFixed(1)} sn',
    StickerLayer l => l.key,
    BoxLayer _ => 'Arka plan kutusu',
  };

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.goldFaint : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              ReorderableDragStartListener(
                index: index,
                child: const SizedBox(
                  width: 40,
                  height: 48,
                  child: Icon(PhosphorIconsRegular.dotsSixVertical, size: 20),
                ),
              ),
              Icon(layerIcon(layer), size: 18, color: AppColors.goldInk),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${layer.typeLabel} · $_label',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.body(
                    size: 13.5,
                    color: hidden ? AppColors.muted : AppColors.cream,
                  ),
                ),
              ),
              IconButton(
                tooltip: hidden ? 'Göster' : 'Gizle',
                onPressed: onToggleHidden,
                icon: Icon(
                  hidden
                      ? PhosphorIconsRegular.eyeSlash
                      : PhosphorIconsRegular.eye,
                  size: 20,
                ),
              ),
              IconButton(
                key: Key('layer_delete_${layer.id}'),
                tooltip: 'Katmanı sil',
                onPressed: onDelete,
                icon: Icon(
                  PhosphorIconsRegular.trash,
                  size: 20,
                  color: AppColors.danger,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Seçili katmanın türüne özel ayarları + ortak saydamlık/ölçek.
class _LayerProperties extends ConsumerStatefulWidget {
  const _LayerProperties({super.key, this.onFindAyahs, this.onSplitAudio});
  final void Function(VideoLayer layer)? onFindAyahs;
  final void Function(VideoLayer layer, {required bool dropVideo})?
  onSplitAudio;

  @override
  ConsumerState<_LayerProperties> createState() => _LayerPropertiesState();
}

class _LayerPropertiesState extends ConsumerState<_LayerProperties> {
  // initState'te kurulur: tembel `late` ilk kez dispose'ta (ref artık
  // kullanılamazken) okunursa hata verirdi.
  late final TextEditingController _text;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(
      text: switch (ref.read(studioLayersProvider).selected) {
        TextLayer l => l.text,
        _ => '',
      },
    );
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) => Row(
    children: [
      SizedBox(
        width: 72,
        child: Text(
          label,
          style: AppTypography.body(size: 12.5, color: AppColors.muted),
        ),
      ),
      Expanded(
        child: Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          activeColor: AppColors.gold,
          inactiveColor: AppColors.line,
          onChanged: onChanged,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(studioLayersProvider).selected;
    final ctrl = ref.read(studioLayersProvider.notifier);
    if (l == null) return const SizedBox.shrink();
    // Ses katmanının görüntüsü yok: yalnız zamanı (izden) ve silme var.
    if (l is AudioLayer) {
      return Text(
        'Ayrılan ses · ${l.durationSec.toStringAsFixed(1)} sn. Başlangıcını '
        'aşağıdaki zaman izinden kaydır; silmek için satırdaki çöp kutusu.',
        style: AppTypography.body(size: 13, color: AppColors.muted),
      );
    }
    final f = l.frame;
    final specific = <Widget>[
      ...switch (l) {
        TextLayer t => [
          TextField(
            key: const Key('layer_text_field'),
            controller: _text,
            maxLength: kMaxLayerText,
            maxLines: 3,
            minLines: 1,
            style: AppTypography.body(color: AppColors.cream),
            decoration: const InputDecoration(labelText: 'Yazı'),
            onChanged: (v) {
              if (v.trim().isNotEmpty) ctrl.replace(t.copyWith(text: v));
            },
          ),
          FontQuickRow(
            selected: t.font,
            onSelected: (v) => ctrl.replace(t.copyWith(font: v)),
          ),
          ColorQuickRow(
            popular: kPopularTextColors,
            title: 'Yazı Rengi',
            selected: Color(t.color),
            onSelected: (c) => ctrl.replace(t.copyWith(color: c.toARGB32())),
          ),
          _slider(
            'Boyut',
            t.size,
            12,
            60,
            (v) => ctrl.replace(t.copyWith(size: v)),
          ),
          _slider(
            'Genişlik',
            t.width,
            0.1,
            1,
            (v) => ctrl.replace(t.copyWith(width: v)),
          ),
        ],
        AyahLayer a => [
          SegmentedButton<AyahLayerMode>(
            showSelectedIcon: false,
            segments: [
              for (final m in AyahLayerMode.values)
                ButtonSegment(value: m, label: Text(m.label)),
            ],
            selected: {a.mode},
            onSelectionChanged: (s) => ctrl.replace(a.copyWith(mode: s.first)),
          ),
          FontQuickRow(
            selected: a.font,
            onSelected: (v) => ctrl.replace(a.copyWith(font: v)),
          ),
          ColorQuickRow(
            popular: kPopularTextColors,
            title: 'Yazı Rengi',
            selected: Color(a.color),
            onSelected: (c) => ctrl.replace(a.copyWith(color: c.toARGB32())),
          ),
          _slider(
            'Boyut',
            a.size,
            12,
            60,
            (v) => ctrl.replace(a.copyWith(size: v)),
          ),
          _slider(
            'Genişlik',
            a.width,
            0.1,
            1,
            (v) => ctrl.replace(a.copyWith(width: v)),
          ),
          OutlinedButton.icon(
            key: const Key('ayah_apply_all'),
            onPressed: () {
              // Görünüm + konum kopyalanır; her ayetin kendi zamanı kalır.
              final f = a.frame;
              for (final o
                  in ref
                      .read(studioLayersProvider)
                      .layers
                      .whereType<AyahLayer>()) {
                if (o.id == a.id) continue;
                ctrl.replace(
                  o
                      .copyWith(
                        mode: a.mode,
                        font: a.font,
                        color: a.color,
                        size: a.size,
                        width: a.width,
                      )
                      .withFrame(
                        o.frame.copyWith(
                          x: f.x,
                          y: f.y,
                          scale: f.scale,
                          rotation: f.rotation,
                          opacity: f.opacity,
                        ),
                      ),
                );
              }
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Ayarlar tüm ayet katmanlarına uygulandı.'),
                ),
              );
            },
            icon: const Icon(PhosphorIconsRegular.stack, size: 18),
            label: const Text('Tüm ayet katmanlarına uygula'),
          ),
        ],
        BoxLayer b => [
          ColorQuickRow(
            popular: kPopularBackgroundColors,
            title: 'Kutu Rengi',
            selected: Color(b.color),
            // Seçilen renk mevcut saydamlığı korusun (yazının arkası okunur).
            onSelected: (c) => ctrl.replace(
              b.copyWith(
                color: c.withValues(alpha: Color(b.color).a).toARGB32(),
              ),
            ),
          ),
          _slider(
            'Genişlik',
            b.width,
            0.02,
            1,
            (v) => ctrl.replace(b.copyWith(width: v)),
          ),
          _slider(
            'Yükseklik',
            b.height,
            0.02,
            1,
            (v) => ctrl.replace(b.copyWith(height: v)),
          ),
          _slider(
            'Köşe',
            b.radius,
            0,
            48,
            (v) => ctrl.replace(b.copyWith(radius: v)),
          ),
          _slider(
            'Dolgu',
            Color(b.color).a,
            0.05,
            1,
            (v) => ctrl.replace(
              b.copyWith(color: Color(b.color).withValues(alpha: v).toARGB32()),
            ),
          ),
          _slider(
            'Bulanıklık',
            b.blur,
            0,
            kFxMaxBlur,
            (v) => ctrl.replace(b.copyWith(blur: v)),
          ),
        ],
        ImageLayer m => [
          LayerFxEditor(fx: m.fx, onChanged: (v) => ctrl.replace(m.withFx(v))),
        ],
        VideoLayer m => [
          SwitchListTile(
            key: const Key('layer_video_sound'),
            contentPadding: EdgeInsets.zero,
            value: m.sound,
            onChanged: (v) => ctrl.replace(m.withSound(v)),
            title: Text(
              'Videonun sesi',
              style: AppTypography.body(size: 14, color: AppColors.cream),
            ),
            subtitle: Text(
              m.sound ? 'Diğer seslerle birlikte çalar.' : 'Sessiz oynar.',
              style: AppTypography.body(size: 12, color: AppColors.muted),
            ),
          ),
          if (widget.onSplitAudio != null && m.isLocal)
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('layer_split_audio'),
                  onPressed: () => widget.onSplitAudio!(m, dropVideo: false),
                  icon: const Icon(PhosphorIconsRegular.scissors, size: 18),
                  label: const Text('Sesi ayır'),
                ),
                OutlinedButton.icon(
                  key: const Key('layer_drop_video'),
                  onPressed: () => widget.onSplitAudio!(m, dropVideo: true),
                  icon: const Icon(PhosphorIconsRegular.trash, size: 18),
                  label: const Text('Görüntüyü sil, ses kalsın'),
                ),
              ],
            ),
          if (widget.onFindAyahs != null)
            OutlinedButton.icon(
              key: const Key('layer_find_ayahs'),
              onPressed: () => widget.onFindAyahs!(m),
              icon: const Icon(PhosphorIconsRegular.bookOpen, size: 18),
              label: const Text('Ayet ve meal bul'),
            ),
          LayerFxEditor(fx: m.fx, onChanged: (v) => ctrl.replace(m.withFx(v))),
        ],
        StickerLayer _ => const <Widget>[],
        AudioLayer _ => const <Widget>[],
      },
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...specific,
        _slider(
          'Saydamlık',
          f.opacity,
          0.1,
          1,
          (v) => ctrl.setFrame(l.id, f.copyWith(opacity: v)),
        ),
        _slider(
          'Ölçek',
          f.scale,
          0.2,
          5,
          (v) => ctrl.setFrame(l.id, f.copyWith(scale: v)),
        ),
      ],
    );
  }
}

/// Nesne efektleri — eski "Gelişmiş düzenle"nin araçları, artık seçili
/// nesneye (görsel, video, arka plan) uygulanır: Kırp/Döndür · Ayar · Filtre ·
/// Bulanıklık.
class LayerFxEditor extends StatefulWidget {
  const LayerFxEditor({super.key, required this.fx, required this.onChanged});
  final LayerFx fx;
  final ValueChanged<LayerFx> onChanged;

  @override
  State<LayerFxEditor> createState() => _LayerFxEditorState();
}

enum _FxTab {
  crop('Kırp/Döndür', Icons.crop_rotate),
  tune('Ayar', Icons.tune),
  filter('Filtre', Icons.photo_filter),
  blur('Bulanıklık', Icons.blur_on);

  const _FxTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _LayerFxEditorState extends State<LayerFxEditor> {
  _FxTab _tab = _FxTab.crop;

  Widget _slider(
    String label,
    double v,
    double min,
    double max,
    ValueChanged<double> on,
  ) => Row(
    children: [
      SizedBox(
        width: 84,
        child: Text(
          label,
          style: AppTypography.body(size: 12.5, color: AppColors.muted),
        ),
      ),
      Expanded(
        child: Slider(
          value: v.clamp(min, max),
          min: min,
          max: max,
          activeColor: AppColors.gold,
          inactiveColor: AppColors.line,
          onChanged: on,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final fx = widget.fx;
    final on = widget.onChanged;
    final body = switch (_tab) {
      _FxTab.crop => [
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('fx_rotate'),
              onPressed: () =>
                  on(fx.copyWith(quarterTurns: (fx.quarterTurns + 1) % 4)),
              icon: const Icon(Icons.rotate_90_degrees_cw, size: 18),
              label: const Text('Döndür'),
            ),
            OutlinedButton.icon(
              key: const Key('fx_flip'),
              onPressed: () => on(fx.copyWith(flipH: !fx.flipH)),
              icon: const Icon(Icons.flip, size: 18),
              label: const Text('Aynala'),
            ),
          ],
        ),
        _slider(
          'Sol',
          fx.cropL,
          0,
          kFxMaxCrop,
          (v) => on(fx.copyWith(cropL: v)),
        ),
        _slider(
          'Sağ',
          fx.cropR,
          0,
          kFxMaxCrop,
          (v) => on(fx.copyWith(cropR: v)),
        ),
        _slider(
          'Üst',
          fx.cropT,
          0,
          kFxMaxCrop,
          (v) => on(fx.copyWith(cropT: v)),
        ),
        _slider(
          'Alt',
          fx.cropB,
          0,
          kFxMaxCrop,
          (v) => on(fx.copyWith(cropB: v)),
        ),
      ],
      _FxTab.tune => [
        _slider(
          'Parlaklık',
          fx.brightness,
          -1,
          1,
          (v) => on(fx.copyWith(brightness: v)),
        ),
        _slider(
          'Kontrast',
          fx.contrast,
          -1,
          1,
          (v) => on(fx.copyWith(contrast: v)),
        ),
        _slider(
          'Doygunluk',
          fx.saturation,
          -1,
          1,
          (v) => on(fx.copyWith(saturation: v)),
        ),
      ],
      _FxTab.filter => [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final f in FxFilter.values)
              ChoiceChip(
                key: Key('fx_filter_${f.db}'),
                label: Text(f.label),
                selected: fx.filter == f,
                onSelected: (_) => on(fx.copyWith(filter: f)),
              ),
          ],
        ),
      ],
      _FxTab.blur => [
        _slider(
          'Bulanıklık',
          fx.blur,
          0,
          kFxMaxBlur,
          (v) => on(fx.copyWith(blur: v)),
        ),
      ],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final t in _FxTab.values)
              Expanded(
                child: InkWell(
                  key: Key('fx_tab_${t.name}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _tab = t),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      children: [
                        Icon(
                          t.icon,
                          color: _tab == t ? AppColors.gold : AppColors.cream2,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          t.label,
                          textAlign: TextAlign.center,
                          style: AppTypography.body(
                            size: 11.5,
                            color: _tab == t
                                ? AppColors.gold
                                : AppColors.cream2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        ...body,
        if (!fx.isNone)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('fx_reset'),
              onPressed: () => on(LayerFx.none),
              child: const Text('Efektleri sıfırla'),
            ),
          ),
      ],
    );
  }
}
