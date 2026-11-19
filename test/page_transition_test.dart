// REGRESYON (2026-11-18, emülatör): `AppPageTransitions.sharedAxis`'in çıkış
// tween'i ters yazılmıştı (begin: exitOffset). secondaryAnimation = 0 iken
// (üstte başka sayfa yok) en üstteki sayfa KALICI olarak %3 sola kayık
// duruyor, sağda siyah şerit kalıyordu — tüm detay route'larında.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:kurandakimesaj/ui/core/page_transitions.dart';

void main() {
  testWidgets('sharedAxis ile açılan sayfa yerine oturur (kayma yok)', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(body: Text('ana')),
        ),
        GoRoute(
          path: '/detail',
          pageBuilder: (_, state) => AppPageTransitions.sharedAxis<void>(
            key: state.pageKey,
            child: const Scaffold(body: SizedBox.expand(key: Key('detail'))),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.push('/detail');
    await tester.pumpAndSettle();

    final rect = tester.getRect(find.byKey(const Key('detail')));
    expect(rect.left, 0, reason: 'sayfa sola kaymış kaldı (sağda boşluk)');
    expect(rect.width, tester.view.physicalSize.width / tester.view.devicePixelRatio);
  });
}
