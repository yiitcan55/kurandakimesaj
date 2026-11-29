import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kurandakimesaj/data/backend_repositories.dart';
import 'package:kurandakimesaj/data/explore.dart';
import 'package:kurandakimesaj/features/community/reel_tags.dart';

void main() {
  group('veri', () {
    test('buildFeedPostPayload etiketleri yazar; boşsa kolon hiç gitmez', () {
      final withTags = buildFeedPostPayload(
        uid: 'u',
        kind: 'video',
        reference: '',
        arabic: '',
        meal: '',
        caption: 'Açıklama',
        tags: const ['sabir', 'dua'],
      );
      expect(withTags['tags'], ['sabir', 'dua']);
      expect(withTags['caption'], 'Açıklama');

      final none = buildFeedPostPayload(
        uid: 'u',
        kind: 'video',
        reference: '',
        arabic: '',
        meal: '',
      );
      expect(none.containsKey('tags'), isFalse);
    });

    test('FeedPost.fromMap etiket ve tarihi okur; eski satır → boş', () {
      final p = FeedPost.fromMap({
        'id': 'p1',
        'author_id': 'a',
        'tags': ['ilim'],
        'created_at': '2026-11-21T10:00:00Z',
      }, myId: null);
      expect(p.tags, ['ilim']);
      expect(p.createdAt, DateTime.utc(2026, 11, 21, 10));

      final old = FeedPost.fromMap({'id': 'p2', 'author_id': 'a'}, myId: null);
      expect(old.tags, isEmpty);
      expect(old.createdAt, isNull);
    });

    test('ExploreConfig: bozuk/eksik → varsayılan, sınırlar uygulanır', () {
      expect(ExploreConfig.fromJson(null).personalRatio, 0.7);
      final c = ExploreConfig.fromJson({
        'personal_ratio': 3,
        'candidates': 5,
        'seen_days': 'x',
      });
      expect(c.personalRatio, 1.0);
      expect(c.candidates, 20);
      expect(c.seenDays, 3);
    });

    test('reelTagLabel: bilinen slug Türkçe ad, bilinmeyen olduğu gibi', () {
      expect(reelTagLabel('korku-kaygi', const []), 'Korku & Kaygı');
      expect(reelTagLabel('yeni-etiket', const []), 'yeni-etiket');
    });
  });

  testWidgets(
    'ReelTagPicker en fazla 3 etiket seçtirir, tekrar dokununca çıkarır',
    (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var selected = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => ReelTagPicker(
                  selected: selected,
                  onChanged: (t) => setState(() => selected = t),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 800));

      // Kapalı başlar: çipler yok, özet görünür.
      expect(find.byKey(const Key('reel_tag_sabir')), findsNothing);
      expect(find.byKey(const Key('reel_tag_summary')), findsOneWidget);
      await tester.tap(find.byKey(const Key('reel_tag_picker_toggle')));
      // Açılma + çip giriş animasyonları otursun (AnimatedSize kırpması
      // animasyon bittikten sonraki karede güncellenir).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump();

      for (final s in ['sabir', 'dua', 'umut', 'ilim']) {
        await tester.tap(find.byKey(Key('reel_tag_$s')));
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(selected, ['sabir', 'dua', 'umut']); // 4. seçim reddedildi
      expect(find.text('3/3'), findsOneWidget);

      await tester.tap(find.byKey(const Key('reel_tag_dua')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(selected, ['sabir', 'umut']);

      // Kapatınca özet seçilenleri gösterir.
      await tester.tap(find.byKey(const Key('reel_tag_picker_toggle')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('reel_tag_sabir')), findsNothing);
      expect(find.text('#Sabır  #Umut'), findsOneWidget);
    },
  );
}
