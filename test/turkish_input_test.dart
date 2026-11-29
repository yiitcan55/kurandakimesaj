import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/domain/turkish_text.dart';
import 'package:kurandakimesaj/features/community/community_screens.dart';

/// Domain kuralı #3: Reels açıklaması Türkçe karakterleri (ç ğ ı İ ö ş ü)
/// bozmadan kabul etmeli — bir inputFormatter/maxLength sessizce düşürmesin.
void main() {
  testWidgets('CreatePostSheet açıklaması Türkçe karakterleri korur', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: CreatePostSheet())),
      ),
    );
    await tester.pumpAndSettle();

    const text = 'Çığ düştü; İşte Ödül ve Şükür ğüşiöç';
    await tester.enterText(find.byKey(const Key('create_post_caption')), text);
    await tester.pump();

    final field = tester.widget<TextField>(
      find.byKey(const Key('create_post_caption')),
    );
    expect(field.controller!.text, text);
  });

  test('trLower / trUpper / trSearchKey Türkçe I-İ kurallarına uyar', () {
    expect(trLower('IŞIK İNCİR'), 'ışık incir');
    expect(trUpper('ismail ılık'), 'İSMAİL ILIK');
    expect(trSearchKey(' İhlâs '), 'ihlas');
    expect(trSearchKey('Âl-i İmrân').contains(trSearchKey('al-i imran')), isTrue);
    expect(trSearchKey('Çiçek').contains(trSearchKey('ÇİÇ')), isTrue);
  });
}
