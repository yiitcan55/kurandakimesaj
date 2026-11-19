import 'package:flutter/material.dart';
import '../../ui/core/app_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local/app_database.dart';
import '../../data/repositories.dart';
import '../../ui/core/painters.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../../ui/core/widgets.dart';

// ── Kur'an İstatistikleri ────────────────────────────────────────────────────

class ProgressScreen extends ConsumerWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final svc = ref.watch(statsServiceProvider);

    // Tek Material AppBar'lı ekrandı → diğer detay sayfaları gibi AppHeader.
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppHeader(title: "Kur'an İstatistiklerim"),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Column(
                  children: [
                    // Ömür boyu istatistikler
                    FutureBuilder<Map<String, int>>(
                      future: svc.getLifetimeStats(),
                      builder: (ctx, snap) {
                        final stats = snap.data ?? {};
                        return Row(
                          children: [
                            _StatCard(
                              'Sure',
                              '${stats['surahCount'] ?? 0}',
                              PhosphorIconsRegular.bookOpen,
                            ),
                            const SizedBox(width: 8),
                            _StatCard(
                              'Ayet',
                              '${stats['ayahCount'] ?? 0}',
                              PhosphorIconsRegular.listNumbers,
                            ),
                            const SizedBox(width: 8),
                            _StatCard(
                              'Dakika',
                              '${stats['minutes'] ?? 0}',
                              PhosphorIconsRegular.timer,
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),

                    // Haftalık çubuk grafik
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Son 7 Gün',
                            style: AppTypography.display(size: 20),
                          ),
                          const SizedBox(height: 12),
                          FutureBuilder<List<int>>(
                            future: svc.getWeeklyAyahCounts(),
                            builder: (ctx, snap) {
                              final data = snap.data ?? List.filled(7, 0);
                              final max = data.isEmpty
                                  ? 1
                                  : (data.reduce(
                                      (a, b) => a > b ? a : b,
                                    )).clamp(1, 999);
                              final days = [
                                'Pzt',
                                'Sal',
                                'Çar',
                                'Per',
                                'Cum',
                                'Cmt',
                                'Paz',
                              ];
                              final today = DateTime.now().weekday; // 1=Pzt
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: List.generate(7, (i) {
                                  final dayIdx = (today - 6 + i - 1 + 7) % 7;
                                  final val = data[i];
                                  return Expanded(
                                    child: Column(
                                      children: [
                                        Container(
                                          height: (val / max * 80).clamp(
                                            2.0,
                                            80.0,
                                          ),
                                          margin: const EdgeInsets.symmetric(
                                            horizontal: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: i == 6
                                                ? AppColors.gold
                                                : AppColors.goldFaint,
                                            border: i == 6
                                                ? null
                                                : Border.all(
                                                    color: AppColors.line,
                                                  ),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          days[dayIdx],
                                          style: AppTypography.body(
                                            size: 11,
                                            color: AppColors.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  const _StatCard(this.label, this.value, this.icon);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: AppCard(
        child: Column(
          children: [
            Icon(icon, size: 22, color: AppColors.goldInk),
            const SizedBox(height: 6),
            Text(
              value,
              style: AppTypography.display(size: 24, color: AppColors.goldInk),
            ),
            Text(
              label,
              style: AppTypography.body(size: 12, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

final memorizationsProvider = StreamProvider<List<Memorization>>(
  (ref) => ref.watch(memorizationRepositoryProvider).watch(),
);

final juzListProvider = StreamProvider<List<JuzProgressData>>(
  (ref) => ref.watch(juzRepositoryProvider).watch(),
);

// ── Sure Ezberi ─────────────────────────────────────────────────────────────

class MemorizeScreen extends ConsumerWidget {
  const MemorizeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(memorizationsProvider);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppHeader(title: 'Sure Ezberi'),
            Expanded(
              child: async.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => EmptyState(
                  icon: PhosphorIconsRegular.warningCircle,
                  message: '$e',
                ),
                data: (items) {
                  final totalAyahs = items.fold<int>(
                    0,
                    (s, m) => s + m.totalAyahs,
                  );
                  final memorized = items.fold<int>(
                    0,
                    (s, m) => s + m.memorizedAyahs,
                  );
                  final pct = totalAyahs == 0 ? 0.0 : memorized / totalAyahs;
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    children: [
                      HeroCard(
                        child: Row(
                          children: [
                            SizedBox(
                              width: 64,
                              height: 64,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  CustomPaint(
                                    size: const Size(64, 64),
                                    painter: CircularProgressPainter(
                                      progress: pct,
                                      strokeWidth: 7,
                                    ),
                                  ),
                                  Text(
                                    '${(pct * 100).round()}%',
                                    style: AppTypography.body(
                                      size: 13,
                                      weight: FontWeight.w700,
                                      color: AppColors.goldInk,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Hıfz İlerlemesi',
                                    style: AppTypography.display(size: 22),
                                  ),
                                  Text(
                                    '$memorized / $totalAyahs ayet ezberlendi',
                                    style: AppTypography.body(
                                      size: 13,
                                      color: AppColors.cream2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      for (final m in items) _MemoCard(item: m),
                    ],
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

class _MemoCard extends ConsumerWidget {
  const _MemoCard({required this.item});
  final Memorization item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(memorizationRepositoryProvider);
    final pct = item.totalAyahs == 0
        ? 0.0
        : item.memorizedAyahs / item.totalAyahs;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.surahName,
                    style: AppTypography.body(
                      size: 16,
                      weight: FontWeight.w600,
                      color: AppColors.cream,
                    ),
                  ),
                ),
                Text(
                  '${item.memorizedAyahs}/${item.totalAyahs}',
                  style: AppTypography.body(size: 14, color: AppColors.goldInk),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 7,
                backgroundColor: AppColors.goldFaint,
                color: AppColors.goldInk,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Bir ayet azalt',
                  icon: Icon(
                    PhosphorIconsRegular.minusCircle,
                    color: AppColors.goldInk,
                  ),
                  onPressed: item.memorizedAyahs <= 0
                      ? null
                      : () =>
                            repo.setMemorized(item.id, item.memorizedAyahs - 1),
                ),
                IconButton(
                  tooltip: 'Bir ayet artır',
                  icon: Icon(
                    PhosphorIconsRegular.plusCircle,
                    color: AppColors.goldInk,
                  ),
                  onPressed: item.memorizedAyahs >= item.totalAyahs
                      ? null
                      : () =>
                            repo.setMemorized(item.id, item.memorizedAyahs + 1),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Cüz / Hizb Takip ────────────────────────────────────────────────────────

class JuzTrackerScreen extends ConsumerWidget {
  const JuzTrackerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(juzListProvider);
    final repo = ref.read(juzRepositoryProvider);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppHeader(title: 'Cüz / Hizb Takip'),
            Expanded(
              child: async.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => EmptyState(
                  icon: PhosphorIconsRegular.warningCircle,
                  message: '$e',
                ),
                data: (juz) {
                  final done = juz.where((j) => j.completed).length;
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    children: [
                      HeroCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'OKUMA HARİTASI',
                              style: AppTypography.eyebrow(),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '$done / 30 cüz',
                              style: AppTypography.display(size: 30),
                            ),
                            Text(
                              'Tamamlanan cüzleri işaretle, hatmini takip et.',
                              style: AppTypography.body(
                                size: 13,
                                color: AppColors.cream2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: 5,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        children: [
                          for (final j in juz)
                            // Renk Material'da, InkWell İÇİNDE → dolu hücrede
                            // de ripple görünür.
                            Material(
                              color: j.completed
                                  ? AppColors.gold
                                  : Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: AppRadii.smAll,
                                side: BorderSide(
                                  color: j.completed
                                      ? AppColors.gold
                                      : AppColors.line,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => repo.setCompleted(
                                  j.juzNumber,
                                  !j.completed,
                                ),
                                child: Center(
                                  child: Text(
                                    '${j.juzNumber}',
                                    style: AppTypography.body(
                                      size: 16,
                                      weight: FontWeight.w700,
                                      color: j.completed
                                          ? AppColors.onGold
                                          : AppColors.cream2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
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
