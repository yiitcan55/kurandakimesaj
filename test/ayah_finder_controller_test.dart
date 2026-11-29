import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:io';

import 'package:kurandakimesaj/data/backend_repositories.dart';
import 'package:kurandakimesaj/data/meal_video_store.dart';
import 'package:kurandakimesaj/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kurandakimesaj/features/ayah_finder/ayah_finder_controller.dart';

import 'support/fake_ayah_finder_repository.dart';

void main() {
  test(
    "sharedRouteFor: görsel, video ve bağlantı Meal ve Tefsir Bul'a gider",
    () {
      expect(
        sharedRouteFor((imagePath: '/tmp/a.png', videoPath: null, url: null)),
        '/ayah-finder',
      );
      expect(
        sharedRouteFor((imagePath: null, videoPath: '/tmp/v.mp4', url: null)),
        '/ayah-finder',
      );
      expect(
        sharedRouteFor((
          imagePath: null,
          videoPath: null,
          url: 'https://x.com/a',
        )),
        '/ayah-finder',
      );
    },
  );

  test('SharedAyahInput video girdisi tüketilip temizlenir', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(sharedAyahInputProvider.notifier);

    notifier.set((imagePath: null, videoPath: '/tmp/v.mp4', url: null));
    expect(container.read(sharedAyahInputProvider)!.videoPath, '/tmp/v.mp4');

    notifier.clear();
    expect(container.read(sharedAyahInputProvider), isNull);
  });

  test(
    'fromSharedImage okunamayan dosyada repo çağrılmadan hataya düşer',
    () async {
      final fake = FakeAyahFinderRepository();
      final container = ProviderContainer(
        overrides: [ayahFinderRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      await container
          .read(ayahFinderProvider.notifier)
          .fromSharedImage('/yok/a.png');

      expect(container.read(ayahFinderProvider).hasError, isTrue);
      expect(fake.calls, isEmpty);
    },
  );

  test(
    'fromVideo: repo videoyu arar, sonra önbellek kopyası silinir',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = _DiscardStore(await SharedPreferences.getInstance());
      final fake = FakeAyahFinderRepository(
        result: const AyahFinderResult(status: AyahFinderStatus.notFound),
      );
      final dir = await Directory.systemTemp.createTemp('mtb');
      addTearDown(() => dir.delete(recursive: true));
      final video = File('${dir.path}/v.mp4')..writeAsBytesSync([0, 1, 2]);
      final c = ProviderContainer(
        overrides: [
          ayahFinderRepositoryProvider.overrideWithValue(fake),
          mealVideoStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(c.dispose);

      await c.read(ayahFinderProvider.notifier).fromVideo(video.path);

      expect(fake.calls, ['video:${video.path}']);
      expect(store.discarded, [video.path]);
      expect(
        c.read(ayahFinderProvider).value?.status,
        AyahFinderStatus.notFound,
      );
    },
  );
}

class _DiscardStore extends MealVideoStore {
  _DiscardStore(SharedPreferences prefs) : super(prefs: prefs);
  final discarded = <String>[];
  @override
  Future<void> discard(String path) async => discarded.add(path);
}
