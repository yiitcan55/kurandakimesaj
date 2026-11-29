// Reels video yerleşimi (Instagram gibi): her video dikeyde ortalanır,
// üstte ve altta aynı videonun bulanık kopyası eşit kalır.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kurandakimesaj/features/community/community_screens.dart';

void main() {
  const phone = Size(360, 800);

  test('9:16 dikey video da ortalanır', () {
    expect(
      VideoFillLayout.alignmentFor(aspectRatio: 9 / 16, screen: phone),
      Alignment.center,
    );
  });

  test('16:9 yatay video ortalanır', () {
    expect(
      VideoFillLayout.alignmentFor(aspectRatio: 16 / 9, screen: phone),
      Alignment.center,
    );
  });

  test('kare video (yükseklik %45) ortalanır', () {
    expect(
      VideoFillLayout.alignmentFor(aspectRatio: 1, screen: phone),
      Alignment.center,
    );
  });
}
