import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/data/backend_repositories.dart';
import 'package:kurandakimesaj/domain/meal_cues.dart';
import 'package:kurandakimesaj/domain/studio_card.dart';
import 'package:kurandakimesaj/features/community/reel_ayah_layers.dart';

void main() {
  test('süre: en az 5 sn, otomatik süre ve kullanıcı uzatması', () {
    expect(effectiveDurationSec(), 5);
    expect(effectiveDurationSec(autoSec: 22.4), 22.4);
    expect(effectiveDurationSec(autoSec: 22.4, userSec: 30), 30);
    // Kullanıcı otomatik süreden kısa yapamaz.
    expect(effectiveDurationSec(autoSec: 22.4, userSec: 10), 22.4);
    expect(effectiveDurationSec(userSec: 9999), kMaxPostSec);
  });

  test('ayet sürelerinden ardışık cue, okunamayan ayet 1 sn', () {
    final cues = cuesFromDurations(
      [(surah: 1, ayah: 1), (surah: 1, ayah: 2), (surah: 1, ayah: 3)],
      [4.0, 0.0, 3.5],
    );
    expect(cues.map((c) => (c.startSec, c.endSec)).toList(), [
      (0.0, 4.0),
      (4.0, 5.0),
      (5.0, 8.5),
    ]);
    expect(cueAt(cues, 4.5)!.ayah, 2);
  });

  test('kart stili JSON gidiş-dönüş; bozuk/whitelist dışı null', () {
    const s = CardStyle(
      font: 'Great Vibes',
      color: 0xFFE53935,
      size: 26,
      pos: CardTextPos.bottom,
    );
    final back = CardStyle.fromJson(s.toJson(), allowedFonts: {'Great Vibes'});
    expect(back!.font, 'Great Vibes');
    expect(back.pos, CardTextPos.bottom);
    expect(CardStyle.fromJson(s.toJson(), allowedFonts: {'Inter'}), isNull);
    expect(
      CardStyle.fromJson({'font': 'Inter', 'color': 1, 'size': 99}),
      isNull,
    );
  });

  test(
    'yayın yükü: tilavet yalnız cue varsa, meal_overlay cue yoksa false',
    () {
      const extras = StudioReelExtras(
        durationSec: 12.34,
        recitation: true,
        mealOverlay: true,
      );
      final noCues = buildFeedPostPayload(
        uid: 'u',
        kind: 'still',
        reference: 'r',
        arabic: '',
        meal: 'm',
        studio: extras,
      );
      expect(noCues.containsKey('recitation'), isFalse);
      expect(noCues['meal_overlay'], isFalse);
      expect(noCues['duration_sec'], 12.3);

      final withCues = buildFeedPostPayload(
        uid: 'u',
        kind: 'still',
        reference: 'r',
        arabic: '',
        meal: 'm',
        mealCues: const [MealCue(startSec: 0, endSec: 4, surah: 1, ayah: 1)],
        studio: extras,
      );
      expect(withCues['recitation'], 'alafasy');
      expect(withCues['meal_overlay'], isTrue);
    },
  );

  test('reel ayetleri: cue > künye; aralıklı künye; çözülemeyen boş', () {
    expect(
      reelAyahs(
        cues: const [
          MealCue(startSec: 0, endSec: 2, surah: 2, ayah: 1),
          MealCue(startSec: 2, endSec: 4, surah: 2, ayah: 2),
        ],
        reference: 'Fâtiha, 1',
      ),
      [(surah: 2, ayah: 1), (surah: 2, ayah: 2)],
    );
    expect(reelAyahs(cues: const [], reference: 'Bakara, 3-5'), [
      (surah: 2, ayah: 3),
      (surah: 2, ayah: 4),
      (surah: 2, ayah: 5),
    ]);
    expect(reelAyahs(cues: const [], reference: 'Fatiha, 2'), [
      (surah: 1, ayah: 2),
    ]);
    expect(
      reelAyahs(cues: const [], reference: "Kur'an'dan bir mesaj"),
      isEmpty,
    );
  });

  test('doğrudan yayın: yalnız yönetici, inceleme demo hesabı hariç', () {
    expect(canPublishDirectly(isAdmin: true, email: 'yonetici@x.com'), isTrue);
    expect(canPublishDirectly(isAdmin: false, email: 'kisi@x.com'), isFalse);
    expect(canPublishDirectly(isAdmin: true, email: 'Test@Gmail.com'), isFalse);
  });
}
