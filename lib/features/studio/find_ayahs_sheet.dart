import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/backend_repositories.dart' show ayahFinderRepositoryProvider;
import '../../domain/meal_cues.dart';
import '../../domain/models.dart';
import '../../ui/core/app_icons.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../ayah_finder/ayah_error_messages.dart';

/// "Ayet ve meal bul" sonucu: videonun saatine göre cue'lar + gösterim biçimi.
typedef FoundAyahs = ({
  List<MealCue> cues,
  MealCueStyle style,
  String reference,
});

/// Videodaki tilaveti CİHAZDA tanır (`findFromVideo`: Android 13+ / iPhone;
/// video yüklenmez), sureyi, ayetleri ve meali gösterir. Kullanıcı Arapça,
/// meal ya da ikisini seçer (en az biri). Vazgeçilirse null.
Future<FoundAyahs?> showFindAyahsSheet(
  BuildContext context, {
  required String videoPath,
  required double videoSec,
}) => showModalBottomSheet<FoundAyahs>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _FindAyahsSheet(videoPath: videoPath, videoSec: videoSec),
);

class _FindAyahsSheet extends ConsumerStatefulWidget {
  const _FindAyahsSheet({required this.videoPath, required this.videoSec});
  final String videoPath;
  final double videoSec;

  @override
  ConsumerState<_FindAyahsSheet> createState() => _FindAyahsSheetState();
}

class _FindAyahsSheetState extends ConsumerState<_FindAyahsSheet> {
  AyahFinderResult? _result;
  bool _arabic = true;
  bool _meal = true;

  @override
  void initState() {
    super.initState();
    ref
        .read(ayahFinderRepositoryProvider)
        .findFromVideo(widget.videoPath)
        .then(
          (r) {
            if (mounted) setState(() => _result = r);
          },
          onError: (_) {
            if (mounted) {
              setState(
                () => _result = const AyahFinderResult(
                  status: AyahFinderStatus.error,
                  errorCode: 'unexpected',
                ),
              );
            }
          },
        );
  }

  bool get _matched {
    final r = _result;
    return r != null &&
        r.status == AyahFinderStatus.matched &&
        r.range != null &&
        r.matches.isNotEmpty;
  }

  void _use() {
    final r = _result!;
    final cues = buildCues(
      ayahs: [
        for (final m in r.matches)
          (surah: m.surah, ayah: m.ayah, weight: m.arabic.length),
      ],
      timeline: r.timeline,
      durationSec: widget.videoSec,
    );
    Navigator.of(context).pop<FoundAyahs>((
      cues: cues.take(kMealCueMax).toList(),
      style: _arabic && _meal
          ? MealCueStyle.arabic
          : _arabic
          ? MealCueStyle.arabicOnly
          : MealCueStyle.standard,
      reference: r.range!.reference,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final Widget body;
    if (r == null) {
      body = Column(
        key: const Key('find_ayahs_loading'),
        mainAxisSize: MainAxisSize.min,
        children: [
          const LinearProgressIndicator(),
          const SizedBox(height: 14),
          Text(
            'Videodaki tilavet dinleniyor… Video yüklenmez, tanıma '
            'telefonunda yapılır.',
            style: AppTypography.body(size: 13, color: AppColors.muted),
          ),
        ],
      );
    } else if (!_matched) {
      final code =
          r.errorCode ??
          switch (r.status) {
            AyahFinderStatus.notFound => 'not_found',
            AyahFinderStatus.ambiguous => 'ambiguous',
            _ => 'unexpected',
          };
      final msg = ayahErrorMessage(code);
      body = Row(
        key: const Key('find_ayahs_error'),
        children: [
          Icon(msg?.$1 ?? PhosphorIconsRegular.warning, color: AppColors.gold),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              msg?.$2 ?? 'Ayetler bulunamadı. Başka bir video dene.',
              style: AppTypography.body(size: 13.5),
            ),
          ),
        ],
      );
    } else {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            r.range!.reference,
            key: const Key('find_ayahs_reference'),
            style: AppTypography.display(size: 20),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.35,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final m in r.matches) ...[
                  Text(
                    m.reference,
                    style: AppTypography.body(size: 12, color: AppColors.muted),
                  ),
                  Directionality(
                    textDirection: TextDirection.rtl,
                    child: Text(
                      m.arabic,
                      textAlign: TextAlign.right,
                      style: arabicStyle(size: 20, color: AppColors.cream),
                    ),
                  ),
                  Text(m.meal, style: AppTypography.body(size: 13.5)),
                  const Divider(height: 18),
                ],
              ],
            ),
          ),
          SwitchListTile(
            key: const Key('find_ayahs_arabic'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Arapça ayet'),
            value: _arabic,
            onChanged: (v) => setState(() => _arabic = v),
          ),
          SwitchListTile(
            key: const Key('find_ayahs_meal'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Meal'),
            value: _meal,
            onChanged: (v) => setState(() => _meal = v),
          ),
          if (!_arabic && !_meal)
            Text(
              'En az birini seç: Arapça ya da meal.',
              style: AppTypography.body(size: 12, color: AppColors.muted),
            ),
        ],
      );
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Ayet ve meal bul', style: AppTypography.display(size: 22)),
            const SizedBox(height: 12),
            body,
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(_matched ? 'Vazgeç' : 'Kapat'),
                ),
                if (_matched) ...[
                  FilledButton(
                    key: const Key('find_ayahs_use'),
                    onPressed: _arabic || _meal ? _use : null,
                    child: const Text('Altyazı olarak kullan'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
