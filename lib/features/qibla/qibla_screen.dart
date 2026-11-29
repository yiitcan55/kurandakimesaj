import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../ui/core/app_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/device_services.dart';
import '../../data/repositories.dart';
import '../../domain/models.dart';
import '../../ui/core/painters.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../../ui/core/widgets.dart';

/// Kâbe yönü (kuzeyden derece) — konuma göre tek seferlik hesap.
final qiblaBearingProvider = FutureProvider<double>((ref) async {
  final svc = ref.read(prayerServiceProvider);
  final loc = await ref.read(locationServiceProvider).current();
  if (loc == null) {
    return svc.qiblaBearing(
      LocationService.defaultLat,
      LocationService.defaultLng,
    );
  }
  return svc.qiblaBearing(loc.lat, loc.lng);
});

/// Cihaz pusula yönü (derece) — sürekli akış.
final headingProvider = StreamProvider<double?>(
  (ref) => ref.watch(qiblaServiceProvider).headingStream(),
);

class QiblaScreen extends ConsumerWidget {
  const QiblaScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bearing = ref.watch(qiblaBearingProvider);
    final heading = ref.watch(headingProvider);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const AppHeader(title: 'Pusula (Kıble)'),
            Expanded(
              child: bearing.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => EmptyState(
                  icon: PhosphorIconsRegular.warningCircle,
                  message: '$e',
                ),
                data: (qiblaBearing) {
                  final deviceHeading = heading.value;
                  final hasSensor = deviceHeading != null;
                  final info = QiblaInfo(
                    qiblaBearing: qiblaBearing,
                    deviceHeading: deviceHeading ?? 0,
                  );
                  final angleRad = info.angleToQibla * math.pi / 180;
                  return CenteredScrollBody(
                    builder: (context, maxHeight) {
                      final dial = CenteredScrollBody.dialSize(maxHeight, 300);
                      return Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            info.aligned && hasSensor
                                ? 'Kâbe yönündesiniz'
                                : 'Telefonu yatay tutun',
                            textAlign: TextAlign.center,
                            style: AppTypography.display(
                              size: 24,
                              color: info.aligned && hasSensor
                                  ? AppColors.success
                                  : AppColors.cream,
                            ),
                          ),
                          const SizedBox(height: 24),
                          SizedBox(
                            width: dial,
                            height: dial,
                            child: CustomPaint(
                              painter: QiblaDialPainter(
                                headingToQibla: angleRad,
                                aligned: info.aligned && hasSensor,
                              ),
                              // Merkez: ibrenin göbeğini örten beyaz hub. Derece
                              // eskiden burada ibrenin ÜSTÜNE yazılıyordu.
                              child: Center(
                                child: Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    color: AppColors.emerald900,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: AppColors.line),
                                    boxShadow: AppColors.cardShadow,
                                  ),
                                  child: Icon(
                                    PhosphorIconsRegular.mosque,
                                    color: AppColors.goldInk,
                                    size: 24,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.goldFaint,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Kıble açısı ${qiblaBearing.toStringAsFixed(0)}°',
                              style:
                                  AppTypography.body(
                                    size: 14,
                                    weight: FontWeight.w600,
                                    color: AppColors.goldInk,
                                  ).copyWith(
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          if (!hasSensor)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 32,
                              ),
                              child: Text(
                                'Cihazınızda pusula sensörü algılanamadı. Ok, kuzeye göre Kâbe yönünü (${qiblaBearing.toStringAsFixed(0)}°) gösterir.',
                                textAlign: TextAlign.center,
                                style: AppTypography.body(
                                  size: 13,
                                  color: AppColors.muted,
                                ),
                              ),
                            ),
                        ],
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
