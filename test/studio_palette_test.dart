import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/features/studio/color_palette.dart';
import 'package:kurandakimesaj/features/studio/studio_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('tam palet yüzlerce tekil renk içerir', () {
    expect(kAllColors.length, greaterThan(200));
    expect(kAllColors.toSet().length, kAllColors.length);
  });

  test('font listesi tekil ve kısa şerit listeden seçili', () {
    final names = kStudioFonts.map((f) => f.$1).toList();
    expect(names.length, greaterThanOrEqualTo(30));
    expect(names.toSet().length, names.length);
    expect(names, containsAll(kQuickFonts));
  });

  test('favori renk ekle/çıkar kalıcı', () async {
    SharedPreferences.setMockInitialValues({});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(favoriteColorsProvider.notifier);
    await Future<void>.delayed(Duration.zero);

    await n.toggle(const Color(0xFFE53935));
    await n.toggle(const Color(0xFF000000));
    expect(c.read(favoriteColorsProvider), [
      const Color(0xFF000000),
      const Color(0xFFE53935),
    ]);
    await n.toggle(const Color(0xFF000000));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('studio_favorite_colors'), [
      '${const Color(0xFFE53935).toARGB32()}',
    ]);
  });
}
