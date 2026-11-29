import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/explore.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../../ui/core/widgets.dart';

/// Reels yayın formlarının ortak etiket seçicisi (Video Edit, "+ Yeni Reel"). Hazır listeden [kMinReelTags]–[kMaxReelTags] seçim;
/// sınırı sunucu da zorlar (feed_posts_tags_guard).
///
/// Açılır-kapanır: kapalıyken yalnız başlık + seçilenlerin özeti (21 çip
/// formda çok yer kaplıyordu); başlığa dokununca liste açılır.
class ReelTagPicker extends ConsumerStatefulWidget {
  const ReelTagPicker({
    super.key,
    required this.selected,
    required this.onChanged,
    this.initiallyExpanded = false,
  });

  final List<String> selected;
  final ValueChanged<List<String>> onChanged;
  final bool initiallyExpanded;

  @override
  ConsumerState<ReelTagPicker> createState() => _ReelTagPickerState();
}

class _ReelTagPickerState extends ConsumerState<ReelTagPicker> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final tags = ref.watch(reelTagsProvider).value ?? kFallbackReelTags;
    final selected = widget.selected;
    final full = selected.length >= kMaxReelTags;
    final summary = selected.isEmpty
        ? 'Etiket seç — ilgilenenlere daha çok gösterilir'
        : selected.map((s) => '#${reelTagLabel(s, tags)}').join('  ');
    return Column(
      key: const Key('reel_tag_picker'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            key: const Key('reel_tag_picker_toggle'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              // ≥44 px dokunma hedefi.
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Etiketler ($kMinReelTags–$kMaxReelTags)',
                          style: AppTypography.body(
                            size: 14,
                            weight: FontWeight.w600,
                            color: AppColors.cream,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          summary,
                          key: const Key('reel_tag_summary'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.body(
                            size: 12.5,
                            color: selected.isEmpty
                                ? AppColors.muted
                                : AppColors.goldInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${selected.length}/$kMaxReelTags',
                    key: const Key('reel_tag_count'),
                    style: AppTypography.body(
                      size: 13,
                      color: selected.isEmpty
                          ? AppColors.muted
                          : AppColors.goldInk,
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.expand_more,
                      color: AppColors.muted,
                      semanticLabel: _open ? 'Kapat' : 'Aç',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        full
                            ? 'En fazla $kMaxReelTags etiket seçebilirsin.'
                            : 'Bir etiketi kaldırmak için tekrar dokun.',
                        style: AppTypography.body(
                          size: 12.5,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final t in tags)
                            GoldChip(
                              key: Key('reel_tag_${t.slug}'),
                              label: t.label,
                              selected: selected.contains(t.slug),
                              // Dolunca seçili olmayanlar pasif — 4. seçim yok.
                              onTap: selected.contains(t.slug)
                                  ? () => widget.onChanged([
                                      for (final s in selected)
                                        if (s != t.slug) s,
                                    ])
                                  : full
                                  ? null
                                  : () =>
                                        widget.onChanged([...selected, t.slug]),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// Reels üzerinde gösterilen `#Etiket` satırı (medya üstünde, beyaz).
class ReelTagChips extends ConsumerWidget {
  const ReelTagChips({super.key, required this.tags});
  final List<String> tags;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (tags.isEmpty) return const SizedBox.shrink();
    final all = ref.watch(reelTagsProvider).value ?? kFallbackReelTags;
    return Wrap(
      key: const Key('reel_tag_chips'),
      spacing: 10,
      runSpacing: 4,
      children: [
        for (final t in tags)
          Text(
            '#${reelTagLabel(t, all)}',
            style:
                AppTypography.body(
                  size: 13,
                  weight: FontWeight.w600,
                  color: Colors.white,
                ).copyWith(
                  shadows: const [Shadow(blurRadius: 6, color: Colors.black54)],
                ),
          ),
      ],
    );
  }
}
