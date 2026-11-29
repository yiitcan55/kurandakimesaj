import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/data/ads.dart';

/// [n] reels (reklamsız) akış.
List<bool> reels(int n) => List.filled(n, false, growable: true);

void main() {
  group('nextAdInsertIndex', () {
    test('interval 5 → ilk reklam 5 reelsten sonra', () {
      expect(nextAdInsertIndex(reels(20), 0, 5), 5);
    });

    test('görünen sayfanın en az 2 ilerisine eklenir', () {
      // Kullanıcı 4. sayfada: 5 uygun ama çok yakın → 6.
      expect(nextAdInsertIndex(reels(20), 4, 5), 6);
    });

    test('var olan reklamdan sonra yine interval kadar reels beklenir', () {
      final feed = reels(20)..insert(5, true); // reklam 5'te
      expect(nextAdInsertIndex(feed, 0, 5), 11);
    });

    test('reklamın önüne/arkasına reklam gelmez', () {
      final feed = [...reels(5), true, ...reels(5)];
      final at = nextAdInsertIndex(feed, 0, 5)!;
      expect(feed[at - 1], isFalse);
      expect(at == feed.length || !feed[at], isTrue);
    });

    test('akış sonuna eklenebilir; yetersiz reels → null', () {
      expect(nextAdInsertIndex(reels(5), 0, 5), 5);
      expect(nextAdInsertIndex(reels(4), 0, 5), isNull);
      expect(nextAdInsertIndex(const [], 0, 5), isNull);
    });
  });

  group('ReelAdConfig.fromJson', () {
    test('geçerli değer', () {
      final c = ReelAdConfig.fromJson({'enabled': false, 'interval': 8});
      expect(c.enabled, isFalse);
      expect(c.interval, 8);
    });

    test('eksik/bozuk → varsayılan; interval en az 2', () {
      expect(ReelAdConfig.fromJson(null).interval, 5);
      expect(ReelAdConfig.fromJson('x').enabled, isTrue);
      expect(ReelAdConfig.fromJson({'interval': 'beş'}).interval, 5);
      expect(ReelAdConfig.fromJson({'interval': 1}).interval, 2);
      expect(ReelAdConfig.fromJson({'interval': 0}).interval, 2);
    });
  });
}
