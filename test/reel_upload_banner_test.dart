import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kurandakimesaj/data/backend_repositories.dart';
import 'package:kurandakimesaj/features/community/reel_upload_banner.dart';
import 'package:kurandakimesaj/features/community/reel_upload_queue.dart';

/// Üst bant: yükleme sürerken yüzdeyi gösterir ama altındaki ekranı
/// engellemez; bitince "Yükleme tamamlandı" birkaç saniye görünüp kaybolur.
void main() {
  Future<ProviderContainer> pumpBanner(WidgetTester tester) async {
    final c = ProviderContainer(
      overrides: [publishesDirectlyProvider.overrideWith((ref) async => false)],
    );
    addTearDown(c.dispose);
    // Üretimdeki yerleşimle AYNI: Router'ın (ve Overlay'in) DIŞINDA,
    // MaterialApp.router builder'ında (bkz. app.dart).
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Center(
              child: TextButton(
                key: const Key('under'),
                onPressed: () {},
                child: const Text('alttaki'),
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) =>
              Stack(children: [child!, const ReelUploadBanner()]),
        ),
      ),
    );
    return c;
  }

  testWidgets(
    'yüklenirken yüzde görünür, bitince tamamlandı 3 sn sonra kaybolur',
    (tester) async {
      final c = await pumpBanner(tester);
      expect(find.byKey(const Key('reel_upload_banner')), findsNothing);

      final gate = Completer<void>();
      late void Function(double) report;
      c
          .read(reelUploadProvider.notifier)
          .enqueue(
            ReelUploadTask(
              run: (r) async {
                report = r;
                await gate.future;
              },
            ),
          );
      await tester.pump();
      report(0.42);
      await tester.pump();
      expect(find.text('Reels yükleniyor · %42'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      gate.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Yükleme tamamlandı'), findsOneWidget);

      await tester.pump(kReelUploadDoneHold);
      await tester.pumpAndSettle();
      expect(find.text('Yükleme tamamlandı'), findsNothing);
      expect(find.byKey(const Key('reel_upload_banner')), findsNothing);
    },
  );

  testWidgets('hata: Tekrar dene ve Kapat düğmeleri görünür', (tester) async {
    final c = await pumpBanner(tester);
    c
        .read(reelUploadProvider.notifier)
        .enqueue(
          ReelUploadTask(run: (_) async => throw StateError('Bağlantı yok.')),
        );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Yüklenemedi'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('reel_upload_dismiss')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reel_upload_banner')), findsNothing);
  });

  testWidgets('yükleme sürerken alttaki ekrana dokunulabilir', (tester) async {
    final c = await pumpBanner(tester);
    final gate = Completer<void>();
    c
        .read(reelUploadProvider.notifier)
        .enqueue(ReelUploadTask(run: (_) => gate.future));
    await tester.pump(const Duration(milliseconds: 400));
    final banner = find.byKey(const Key('reel_upload_banner'));
    expect(banner, findsOneWidget);
    // Bantın üstüne dokunmak bile alttaki widget'a ulaşmalı (IgnorePointer).
    expect(
      find
          .ancestor(of: banner, matching: find.byType(IgnorePointer))
          .evaluate()
          .any((e) => (e.widget as IgnorePointer).ignoring),
      isTrue,
    );
    gate.complete();
    await tester.pump();
    await tester.pump();
    await tester.pump(kReelUploadDoneHold);
    await tester.pumpAndSettle();
  });

  testWidgets('başarısız iş beklerken yeni yükleme başlarsa ilerleme gösterilir', (
    tester,
  ) async {
    final c = await pumpBanner(tester);
    final q = c.read(reelUploadProvider.notifier);
    q.enqueue(ReelUploadTask(run: (_) async => throw StateError('x')));
    await tester.pump();
    await tester.pump();
    final gate = Completer<void>();
    q.enqueue(ReelUploadTask(run: (_) => gate.future));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // geçiş animasyonu
    expect(find.textContaining('Reels yükleniyor'), findsOneWidget);
    expect(find.text('Yüklenemedi'), findsNothing);
    gate.complete();
    await tester.pump();
    await tester.pump();
    await tester.pump(kReelUploadDoneHold);
    await tester.pumpAndSettle();
    expect(find.text('Yüklenemedi'), findsOneWidget);
  });
}
