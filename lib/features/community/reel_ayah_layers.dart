import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../data/seed/seed_data.dart' show kSurahSeed;
import '../../data/tafsir.dart';
import '../../domain/meal_cues.dart';
import '../../domain/studio_card.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../quran/quran_screens.dart' show surahAyahsProvider;
import '../studio/studio_fonts.dart';
import 'community_screens.dart' show surahNameKey;

typedef ReelAyah = ({int surah, int ayah});

/// Gönderinin ayetleri: önce zaman kodlu cue'lar, yoksa künye
/// ("Bakara, 153" ya da "Bakara, 1-5"). Çözülemezse boş → düğmeler gizli.
List<ReelAyah> reelAyahs({
  required List<MealCue> cues,
  required String reference,
}) {
  if (cues.isNotEmpty) {
    final seen = <String>{};
    return [
      for (final c in cues)
        if (seen.add('${c.surah}:${c.ayah}')) (surah: c.surah, ayah: c.ayah),
    ];
  }
  final m = RegExp(
    r'^\s*(.+?)\s*,\s*(\d+)(?:\s*[-–]\s*(\d+))?\s*$',
  ).firstMatch(reference);
  if (m == null) return const [];
  // Sunucu künyesi ASCII ("Fatiha"), tohum şapkalı ("Fâtiha"): anahtarla eşle.
  final key = surahNameKey(m.group(1)!);
  final no = kSurahSeed
      .where((s) => surahNameKey(s.$2) == key)
      .map((s) => s.$1)
      .firstOrNull;
  if (no == null) return const [];
  final from = int.parse(m.group(2)!);
  final to = int.tryParse(m.group(3) ?? '') ?? from;
  if (to < from || to - from >= kMealCueMax) return const [];
  return [for (var a = from; a <= to; a++) (surah: no, ayah: a)];
}

/// Tilavet çalarken okunan ayetin Arapçası + meali, kart stiliyle (font,
/// renk, boyut, konum). Arapça her zaman Amiri Quran + RTL.
class ReelRecitationOverlay extends ConsumerWidget {
  const ReelRecitationOverlay({
    super.key,
    required this.player,
    required this.cues,
    this.style,
  });

  final AudioPlayer player;
  final List<MealCue> cues;
  final CardStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = style;
    final color = s == null ? Colors.white : Color(s.color);
    final size = s?.size ?? 22;
    final align = switch (s?.pos ?? CardTextPos.center) {
      CardTextPos.top => Alignment.topCenter,
      CardTextPos.center => Alignment.center,
      CardTextPos.bottom => Alignment.bottomCenter,
    };
    return IgnorePointer(
      child: StreamBuilder<Duration>(
        stream: player.positionStream,
        builder: (context, _) {
          final sec = recitationSec(cues, player.currentIndex, player.position);
          final cue = cueAt(cues, sec) ?? cues.first;
          final ayahs = ref.watch(surahAyahsProvider(cue.surah)).value;
          final a = ayahs
              ?.where((x) => x.numberInSurah == cue.ayah)
              .firstOrNull;
          if (a == null) return const SizedBox.shrink();
          const shadow = [
            Shadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 2)),
          ];
          return Align(
            alignment: align,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 90, 96, 150),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: Column(
                  key: ValueKey('${cue.surah}:${cue.ayah}'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Directionality(
                      textDirection: TextDirection.rtl,
                      child: Text(
                        a.arabic,
                        textAlign: TextAlign.center,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: arabicStyle(
                          size: size * 1.3,
                          color: color,
                        ).copyWith(shadows: shadow),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      a.meal,
                      textAlign: TextAlign.center,
                      maxLines: 8,
                      overflow: TextOverflow.ellipsis,
                      style: studioFont(
                        s?.font ?? 'DM Sans',
                        TextStyle(
                          fontSize: size,
                          color: color,
                          height: 1.4,
                          shadows: shadow,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// "Meal" ya da "Tefsir" sayfası: gönderideki her ayet için Arapça + meal,
/// tefsirde Muhtasar metni ve kaynak satırı.
Future<void> showReelAyahSheet(
  BuildContext context,
  List<ReelAyah> ayahs, {
  required bool tafsir,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  // Alt menünün üstünde açılsın (Reels sekmesi kabuk içinde).
  useRootNavigator: true,
  builder: (_) => _ReelAyahSheet(ayahs: ayahs, tafsir: tafsir),
);

class _ReelAyahSheet extends ConsumerWidget {
  const _ReelAyahSheet({required this.ayahs, required this.tafsir});
  final List<ReelAyah> ayahs;
  final bool tafsir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tf = tafsir ? ref.watch(tafsirProvider).value : null;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: [
          Text(
            tafsir ? 'Tefsir' : 'Meal',
            style: AppTypography.display(size: 26),
          ),
          const SizedBox(height: 12),
          for (final a in ayahs) ...[
            _AyahBlock(
              ayah: a,
              tafsirText: tf?.of(a.surah, a.ayah),
              tafsir: tafsir,
            ),
            const SizedBox(height: 18),
          ],
          if (tafsir && tf != null)
            Text(
              'Kaynak: ${tf.title} · ${tf.source}',
              style: AppTypography.body(size: 12, color: AppColors.muted),
            ),
        ],
      ),
    );
  }
}

class _AyahBlock extends ConsumerWidget {
  const _AyahBlock({required this.ayah, required this.tafsir, this.tafsirText});
  final ReelAyah ayah;
  final bool tafsir;
  final String? tafsirText;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(surahAyahsProvider(ayah.surah)).value;
    final a = all?.where((x) => x.numberInSurah == ayah.ayah).firstOrNull;
    final name =
        kSurahSeed
            .where((s) => s.$1 == ayah.surah)
            .map((s) => s.$2)
            .firstOrNull ??
        'Sure ${ayah.surah}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$name, ${ayah.ayah}',
          style: AppTypography.body(
            size: 13,
            weight: FontWeight.w700,
            color: AppColors.goldInk,
          ),
        ),
        const SizedBox(height: 6),
        if (a == null)
          const LinearProgressIndicator()
        else ...[
          Directionality(
            textDirection: TextDirection.rtl,
            child: Text(a.arabic, style: arabicStyle(size: 22)),
          ),
          const SizedBox(height: 8),
          Text(
            tafsir ? (tafsirText ?? 'Bu ayet için tefsir bulunamadı.') : a.meal,
            style: AppTypography.body(size: 15, color: AppColors.cream),
          ),
        ],
      ],
    );
  }
}
