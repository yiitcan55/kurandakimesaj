// REGRESYON (2026-11-18, emülatör): `go()` ile açılan ekranda AppHeader'ın
// geri tuşu blind `context.pop()` çağırıp "GoError: There is nothing to pop"
// fırlatıyordu — tuş ölüydü. Yığın boşsa Ana Sayfa'ya dönmeli.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:kurandakimesaj/ui/core/widgets.dart';

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('yığın boşken geri tuşu hata atmaz, /home\'a gider', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/detail',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(body: Text('ana')),
        ),
        GoRoute(
          path: '/detail',
          builder: (_, _) =>
              const Scaffold(body: SafeArea(child: AppHeader(title: 'Detay'))),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();

    await tester.tap(find.byTooltip('Geri'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('ana'), findsOneWidget);
  });
}
