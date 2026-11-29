import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kurandakimesaj/domain/studio_layers.dart';
import 'package:kurandakimesaj/features/moderation/moderation_screen.dart';
import 'package:kurandakimesaj/features/studio/layer_stack.dart';

LayerFrame _f(String id, double s, double e, {double x = 0.5}) =>
    LayerFrame(id: id, startSec: s, endSec: e, x: x);

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  ProviderScope(
    child: MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  ),
);

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);

  final layers = <StudioLayer>[
    BoxLayer(_f('box', 0, 10)),
    TextLayer(_f('ilk', 0, 2), text: 'İlk yazı'),
    TextLayer(_f('ikinci', 2, 4, x: 0.3), text: 'İkinci yazı'),
  ];

  testWidgets('katman yalnız kendi zaman aralığında çizilir', (tester) async {
    await _pump(tester, LayerStack(layers: layers, t: 1));
    expect(find.text('İlk yazı'), findsOneWidget);
    expect(find.text('İkinci yazı'), findsNothing);

    await _pump(tester, LayerStack(layers: layers, t: 2));
    expect(find.text('İlk yazı'), findsNothing, reason: 'e hariç');
    expect(find.text('İkinci yazı'), findsOneWidget, reason: 's dahil');
  });

  testWidgets('dizi sırası = çizim sırası (son katman en üstte)', (
    tester,
  ) async {
    await _pump(tester, LayerStack(layers: layers, t: 1));
    final stack = tester.widget<Stack>(
      find.descendant(
        of: find.byType(LayerStack),
        matching: find.byType(Stack),
      ),
    );
    // Kutu önce (altta), yazı sonra (üstte).
    expect(stack.children.length, 2);
    expect(
      find.descendant(
        of: find.byWidget(stack.children.last),
        matching: find.text('İlk yazı'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('konum tasarım alanının oranıdır (x=0.3 → 108 px merkez)', (
    tester,
  ) async {
    await _pump(tester, Center(child: LayerStack(layers: layers, t: 3)));
    final box = tester.getTopLeft(find.byType(LayerStack));
    final center = tester.getCenter(find.text('İkinci yazı'));
    expect(center.dx - box.dx, closeTo(0.3 * 360, 1));
    expect(center.dy - box.dy, closeTo(0.5 * 640, 1));
  });

  testWidgets('yönetici: her yazı katmanının TAM metni ve çıkartma görünür', (
    tester,
  ) async {
    final long = 'Uzun bir yazı ' * 15; // ~210 karakter, kısaltılmamalı
    await _pump(
      tester,
      LayersReview(
        durationSec: 10,
        layers: [
          TextLayer(_f('a', 0, 10), text: long.trim()),
          StickerLayer(_f('s', 0, 10), key: 'moon'),
        ],
      ),
    );
    expect(find.text(long.trim()), findsWidgets);
    expect(find.text('Uygulama çıkartması (moon)'), findsOneWidget);
    expect(find.text('2 katman'), findsOneWidget);
  });
}
