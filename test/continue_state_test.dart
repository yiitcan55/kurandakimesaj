import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/features/home/continue_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'son özellikler: en yeni başta, tekrar yok, en fazla 6, kalıcı',
    () async {
      SharedPreferences.setMockInitialValues({
        'continue_recent_features': ['/esma'],
      });
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(recentFeaturesProvider.notifier);
      await Future<void>.delayed(Duration.zero); // _load bitsin

      for (final r in ['/quran', '/dhikr', '/quran', '/a', '/b', '/c', '/d']) {
        await n.record(r);
      }
      expect(c.read(recentFeaturesProvider), [
        '/d',
        '/c',
        '/b',
        '/a',
        '/quran',
        '/dhikr',
      ]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('continue_recent_features')?.first, '/d');
    },
  );
}
