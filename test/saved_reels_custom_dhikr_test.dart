import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/data/content_repository.dart';
import 'package:kurandakimesaj/data/local/app_database.dart';
import 'package:kurandakimesaj/features/dhikr/dhikr_screens.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('SavedReelsRepository.toggle ekler, ikinci çağrı çıkarır', () async {
    final repo = SavedReelsRepository(db); // sync yok → yalnız yerel
    expect(await repo.toggle('post-a'), isTrue);
    expect(await repo.toggle('post-b'), isTrue);
    expect(await repo.idsNewestFirst(), ['post-b', 'post-a']);
    expect(await repo.watchIds().first, {'post-a', 'post-b'});

    expect(await repo.toggle('post-a'), isFalse);
    expect(await repo.idsNewestFirst(), ['post-b']);
  });

  test(
    'CustomDhikrRepository ekle/güncelle/sil + custom_<id> anahtarı',
    () async {
      final repo = CustomDhikrRepository(db);
      final id = await repo.add(label: 'Hasbünallâh', target: 11);
      final preset = DhikrPreset.custom((await repo.all()).single);
      expect(preset.key, 'custom_$id');
      expect(preset.isCustom, isTrue);
      expect(preset.arabic, ''); // isteğe bağlı alan boş kalabilir
      expect(preset.target, 11);

      await repo.update(
        id,
        label: 'Hasbiyallâh',
        arabic: 'حَسْبِيَ اللّٰهُ',
        target: 7,
      );
      final updated = (await repo.all()).single;
      expect(updated.label, 'Hasbiyallâh');
      expect(updated.target, 7);

      await repo.delete(id);
      expect(await repo.all(), isEmpty);
    },
  );

  test('Yeni tablolar şemada ve schemaVersion 8', () async {
    await SavedReelsRepository(db).toggle('post-a');
    await CustomDhikrRepository(db).add(label: 'Test', target: 1);
    final names = db.allTables.map((t) => t.actualTableName).toSet();
    expect(names, containsAll(['saved_reels', 'custom_dhikrs']));
    expect(db.schemaVersion, 8);
  });
}
