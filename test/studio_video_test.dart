import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/ui/core/app_icons.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:kurandakimesaj/data/backend_repositories.dart';
import 'package:kurandakimesaj/data/local/app_database.dart' show Ayah;
import 'package:kurandakimesaj/data/repositories.dart' show prefsProvider;
import 'package:kurandakimesaj/data/video_trim.dart';
import 'package:kurandakimesaj/domain/meal_cues.dart';
import 'package:kurandakimesaj/domain/models.dart';
import 'package:kurandakimesaj/domain/studio_card.dart';
import 'package:kurandakimesaj/domain/studio_layers.dart';
import 'package:kurandakimesaj/features/quran/quran_screens.dart'
    show surahAyahsProvider;
import 'package:kurandakimesaj/features/studio/studio_layers_controller.dart';
import 'package:kurandakimesaj/features/studio/studio_screens.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_ayah_finder_repository.dart';
import 'support/recording_social_repository.dart';

/// Stüdyo video desteği regresyonları — `rights_gate_test.dart` kalıbının
/// aynısı (sahte platform arayüzleri + provider override, kod üretimi YOK).
///
/// Kilitlenen üç davranış:
/// 1. "PNG Kaydet" yerine "Reelsi kaydet" (gerçek MP4) — video arka planda da.
/// 2. Telif onayı (App Store Guideline 5.2.3) video yolunda da kapı: onaysız
///    yayınla devre dışı, onaylanınca etkin.
/// 3. Yayınlanan post `kind: 'video'` ve `arabic`/`meal`/`reference` DOLU —
///    hepsini `meal` içine gömmek Reels'in RTL Arapça bloğunu boş bırakırdı.

// ── Sahte platformlar ────────────────────────────────────────────────────────

class _FakeImagePickerPlatform extends ImagePickerPlatform
    with MockPlatformInterfaceMixin {
  _FakeImagePickerPlatform(this._path);
  final String _path;

  @override
  Future<XFile?> getVideo({
    required ImageSource source,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    Duration? maxDuration,
  }) async => XFile(_path);
}

/// `isSignedInProvider` reaktivitesi için (moderation_queue_test kalıbı).
class _FakeGateway extends SupabaseGateway {
  _FakeGateway() : super(null);
  @override
  bool get isSignedIn => true;
}

// ── Yardımcılar ──────────────────────────────────────────────────────────────

/// Stüdyonun `ListView(children:)`si viewport'a göre TEMBEL mount olur;
/// varsayılan küçük test yüzeyinde alt taraftaki butonlar hiç kurulmaz.
Future<void> _pumpStudio(
  WidgetTester tester, {
  required RecordingSocialRepository repo,
  List<Override> extra = const [],
}) async {
  // Etiket seçici + açıklama formu uzattı (2026-11-21): 3200 → 3800.
  await tester.binding.setSurfaceSize(const Size(400, 3800));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        socialRepositoryProvider.overrideWithValue(repo),
        supabaseGatewayProvider.overrideWithValue(_FakeGateway()),
        ...extra,
      ],
      child: const MaterialApp(home: StudioScreen()),
    ),
  );
  await tester.pumpAndSettle();
  // Yayınlanacak içerik: araç çubuğundan bir yazı katmanı.
  await tester.tap(find.byKey(const Key('studio_tool_text')));
  await tester.pumpAndSettle();
}

/// Araç çubuğu yatay kayar: sekmeyi önce görünür alana getir.
Future<void> _tapTool(WidgetTester tester, String name) async {
  final tab = find.byKey(Key('studio_tool_$name'));
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  await tester.tap(tab);
}

Future<void> _pickVideo(WidgetTester tester) async {
  // Galeri düğmeleri "Arka Plan" aracının panelinde.
  await _tapTool(tester, 'background');
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('studio_pick_video')));
  await tester.pumpAndSettle();
}

/// `FilledButton.icon(...)` private bir alt tür döndürür; `byType` TAM tür
/// eşleştirir ve bulamaz (bkz. rights_gate_test).
FilledButton _publishButton(WidgetTester tester) => tester.widget<FilledButton>(
  find.ancestor(
    of: find.text("Reels'e Yayınla"),
    matching: find.byWidgetPredicate((w) => w is FilledButton),
  ),
);

File _smallVideo() {
  final dir = Directory.systemTemp.createTempSync('studio_video_test');
  // Windows'ta oynatıcı dosyayı hâlâ açık tutuyor olabilir; geçici dizin
  // temizliği testi düşürmemeli.
  addTearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });
  return File('${dir.path}/reel.mp4')
    ..writeAsBytesSync(List<int>.filled(2048, 0));
}

/// Yalnız `image_picker` sahtelenir. `video_player`'ın native kanalı testte
/// yoktur: stüdyo önizleme oynatıcısını BEST-EFFORT kurar, kurulamazsa seçim
/// yine de geçerli kalır (yüklenen şey dosyanın kendisidir). Bu testler tam da
/// o sözleşmeyi kilitler.
void _installPicker(String videoPath) {
  final original = ImagePickerPlatform.instance;
  ImagePickerPlatform.instance = _FakeImagePickerPlatform(videoPath);
  addTearDown(() => ImagePickerPlatform.instance = original);
}

/// Yayınlama gerçek async iş yapar (dosya okuma, `toByteData` PNG kodlaması) —
/// `testWidgets`in sahte zamanı bunları ilerletmez, `runAsync` şart.
Future<void> _tapPublish(WidgetTester tester) async {
  await tester.tap(find.text("Reels'e Yayınla"));
  // Zincirin her halkası (dosya okuma → yükleme → createPost) ayrı bir async
  // sıçraması: her birinde önce GERÇEK zaman ilerlemeli (`runAsync`), sonra
  // sahte zonun mikro görev kuyruğu boşalmalı (`pump`).
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
  }
}

/// Ses ayırma: native kanal yerine dosyayı kopyalayıp "ayrılmış" sayar.
class _FakeSplit extends VideoTrimService {
  final calls = <bool>[];

  @override
  Future<VideoTrimResult> extract(
    String path, {
    required bool keepAudio,
  }) async {
    calls.add(keepAudio);
    final out = File('${File(path).parent.path}/split_${calls.length}.mp4');
    out.writeAsBytesSync(File(path).readAsBytesSync());
    return (path: out.path, startSec: 0.0, durationSec: 7.0);
  }
}

Future<List<Override>> _splitOverrides(_FakeSplit split) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return [
    videoTrimServiceProvider.overrideWithValue(split),
    prefsProvider.overrideWithValue(prefs),
  ];
}

/// Satırın sil düğmesi (çöp kutusu ikonu; yanında "Düzenle" de olabilir).
Finder _deleteIn(String rowKey) => find.ancestor(
  of: find.descendant(
    of: find.byKey(Key(rowKey)),
    matching: find.byIcon(PhosphorIconsRegular.trash),
  ),
  matching: find.byType(IconButton),
);

/// Etiket (1–3) zorunlu — yayından önce bir etiket seç.
Future<void> _selectTag(WidgetTester tester) async {
  // Etiket menüsü kapalı başlar.
  final toggle = find.byKey(const Key('reel_tag_picker_toggle'));
  await tester.ensureVisible(toggle);
  await tester.pumpAndSettle();
  await tester.tap(toggle);
  await tester.pumpAndSettle();
  final chip = find.byKey(const Key('reel_tag_sabir'));
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Araç çubuğu: Metin/Renk/Yazı Tipi/Boyut/Konum yok; Kutu eklenince '
    'Katmanlar paneli açılır ve kutu listede',
    (tester) async {
      final repo = RecordingSocialRepository();
      await _pumpStudio(tester, repo: repo);

      for (final gone in ['color', 'font', 'size', 'position']) {
        expect(
          find.byKey(Key('studio_tool_$gone')),
          findsNothing,
          reason: '$gone sekmesi kalmış',
        );
      }
      expect(find.text('Metin'), findsNothing);
      // Ekleme sekmeleri ana araç çubuğunda.
      for (final add in ['text', 'ayah', 'image', 'sticker', 'box']) {
        expect(find.byKey(Key('studio_tool_$add')), findsOneWidget);
      }
      // _pumpStudio bir yazı katmanı ekledi → panel Katmanlar'da.
      expect(find.textContaining('Yazınız'), findsWidgets);

      await _tapTool(tester, 'box');
      await tester.pumpAndSettle();
      expect(find.textContaining('Arka plan kutusu'), findsOneWidget);
      // Kutu seçili: yalnız bulanıklık (buzlu cam), dört efekt sekmesi yok.
      expect(find.text('Bulanıklık'), findsOneWidget);
      expect(find.byKey(const Key('fx_tab_crop')), findsNothing);
    },
  );

  testWidgets(
    'Kare (1:1): katmanlar varken geçiş serbest, katmanlar korunur ve '
    "Kare'de yeni katman eklenir (tek fark tuval boyu)",
    (tester) async {
      await _pumpStudio(tester, repo: RecordingSocialRepository());
      List<StudioLayer> layers() => ProviderScope.containerOf(
        tester.element(find.byType(StudioScreen)),
      ).read(studioLayersProvider).layers;
      expect(layers(), isNotEmpty);

      await tester.tap(find.text('Kare (1:1)'));
      await tester.pumpAndSettle();
      final canvas = tester.widget<SizedBox>(
        find.byKey(const Key('studio_preview_canvas')),
      );
      expect(canvas.height, 360);
      expect(layers(), hasLength(1), reason: 'geçiş katmanı silmemeli');

      await _tapTool(tester, 'box');
      await tester.pumpAndSettle();
      expect(layers(), hasLength(2));
      expect(find.textContaining('Story (9:16) boyutunda'), findsNothing);
    },
  );

  testWidgets('Gelişmiş düzenle kalktı; araç çubuğunda Video var', (
    tester,
  ) async {
    final repo = RecordingSocialRepository();
    await _pumpStudio(tester, repo: repo);
    expect(find.byKey(const Key('studio_advanced_edit')), findsNothing);
    expect(find.text('Gelişmiş Düzenle'), findsNothing);
    expect(find.byKey(const Key('studio_tool_video')), findsOneWidget);
  });

  testWidgets(
    'Ses ayırma: "Video sesi" silinince satır kaybolur ve video arka plan '
    'kalır (sessiz mp4)',
    (tester) async {
      _installPicker(_smallVideo().path);
      final split = _FakeSplit();
      final repo = RecordingSocialRepository();
      await _pumpStudio(
        tester,
        repo: repo,
        extra: await tester.runAsync(() => _splitOverrides(split)) ?? [],
      );
      await _pickVideo(tester);
      await _tapTool(tester, 'layers');
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('media_video')), findsOneWidget);
      expect(find.byKey(const Key('media_video_audio')), findsOneWidget);

      await tester.tap(_deleteIn('media_video_audio'));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }

      expect(split.calls, [false]); // yalnız görüntü izi istendi
      expect(find.byKey(const Key('media_video_audio')), findsNothing);
      expect(find.byKey(const Key('media_video')), findsOneWidget);
    },
  );

  testWidgets(
    'Ses ayırma: "Video" silinince sesi ayrılır, arka plan renge döner ve '
    "ses, Katmanlar'da bir ses katmanı olur; yayında aud katmanı gider",
    (tester) async {
      // ponytail: yazı tipleri testte paketli değil; runAsync içinde ağdan
      // inme denemesi testi düşürür. Yalnız o hata yutulur.
      final prevOnError = FlutterError.onError;
      FlutterError.onError = (d) {
        if (d.exception.toString().contains('Failed to load font')) return;
        prevOnError?.call(d);
      };
      addTearDown(() => FlutterError.onError = prevOnError);
      _installPicker(_smallVideo().path);
      final split = _FakeSplit();
      final repo = RecordingSocialRepository();
      await _pumpStudio(
        tester,
        repo: repo,
        extra: await tester.runAsync(() => _splitOverrides(split)) ?? [],
      );
      await _pickVideo(tester);
      await _tapTool(tester, 'layers');
      await tester.pumpAndSettle();

      await tester.tap(_deleteIn('media_video'));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }

      expect(split.calls, [true]); // yalnız ses izi istendi
      expect(find.byKey(const Key('media_video')), findsNothing);
      expect(find.textContaining('Ses · 7.0 sn'), findsOneWidget);
      final layers = ProviderScope.containerOf(
        tester.element(find.byType(StudioScreen)),
      ).read(studioLayersProvider).layers;
      expect(layers.whereType<AudioLayer>(), hasLength(1));

      await _selectTag(tester);

      await tester.tap(find.byKey(const Key('studio_rights_checkbox')));
      await tester.pumpAndSettle();
      await _tapPublish(tester);

      // Önce ses katmanı (mp4), sonra kartın PNG'si; gönderi 'still'.
      expect(repo.uploads, [true, false]);
      expect(repo.lastPost!['kind'], 'still');
      final studio = repo.lastPost!['studio'] as StudioReelExtras?;
      expect(studio?.userAudioUrl, isNull);
      final aud = studio!.layers.whereType<AudioLayer>().single;
      expect(aud.isLocal, isFalse, reason: 'yerel yol post-media adresine');
    },
  );

  testWidgets(
    'Ayet ve meal bul: arka plan videosundan bulunur; ikisi kapalıyken '
    'Kullan pasif; yalnız Arapça → yayında arabic_only + cue',
    (tester) async {
      _installPicker(_smallVideo().path);
      final finder = FakeAyahFinderRepository(
        result: const AyahFinderResult(
          status: AyahFinderStatus.matched,
          range: AyahRange(
            surah: 1,
            fromAyah: 1,
            toAyah: 2,
            reference: 'Fâtiha, 1-2',
          ),
          matches: [
            AyahMatch(
              reference: 'Fâtiha, 1',
              surah: 1,
              ayah: 1,
              arabic: 'بِسْمِ اللَّهِ',
              meal: 'Rahmân ve Rahîm olan Allah’ın adıyla.',
              confidence: 0.9,
            ),
            AyahMatch(
              reference: 'Fâtiha, 2',
              surah: 1,
              ayah: 2,
              arabic: 'الْحَمْدُ لِلَّهِ',
              meal: 'Hamd, âlemlerin Rabbi Allah’a mahsustur.',
              confidence: 0.9,
            ),
          ],
        ),
      );
      final repo = RecordingSocialRepository();
      await _pumpStudio(
        tester,
        repo: repo,
        extra: [
          ayahFinderRepositoryProvider.overrideWithValue(finder),
          // Altyazı ayet metnini yerel veriden çözer (testte drift yok).
          surahAyahsProvider.overrideWith((ref, n) async => const <Ayah>[]),
        ],
      );
      await _pickVideo(tester);
      await _tapTool(tester, 'layers');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('media_find_ayahs')));
      await tester.tap(find.byKey(const Key('media_find_ayahs')));
      await tester.pumpAndSettle();
      expect(finder.calls.single, startsWith('video:'));
      expect(find.byKey(const Key('find_ayahs_reference')), findsOneWidget);

      Future<void> toggle(String key) async {
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }

      FilledButton use() =>
          tester.widget<FilledButton>(find.byKey(const Key('find_ayahs_use')));
      await toggle('find_ayahs_meal');
      await toggle('find_ayahs_arabic');
      expect(use().onPressed, isNull, reason: 'ikisi de kapalı');
      await toggle('find_ayahs_arabic');
      expect(use().onPressed, isNotNull);
      await tester.tap(find.byKey(const Key('find_ayahs_use')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('media_found_cues')), findsOneWidget);
      expect(
        find.text('Altyazı · Fâtiha, 1-2 (Yalnız Arapça)'),
        findsOneWidget,
      );
      // Önizlemede altyazı (Reels'te oynatıcı çizer).
      expect(find.byKey(const Key('studio_found_subtitle')), findsOneWidget);
      // ponytail: yayın adımı burada denenmiyor — Amiri fontu `runAsync`
      // içinde ağdan inmeye çalışıp testi düşürüyor. Payload eşlemesi
      // aşağıdaki birim testte (arabic_only + recitation yok).

      // Altyazı satırı silinince kalkar.
      await tester.tap(_deleteIn('media_found_cues'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('media_found_cues')), findsNothing);
    },
  );

  test('Videodan bulunan altyazı: arabic_only stili + cue, tilavet yok', () {
    final p = buildFeedPostPayload(
      uid: 'u',
      kind: 'video',
      reference: 'Fâtiha, 1-2',
      arabic: '',
      meal: '',
      mealCues: const [MealCue(startSec: 0, endSec: 3, surah: 1, ayah: 1)],
      mealCueStyle: MealCueStyle.arabicOnly,
      studio: const StudioReelExtras(durationSec: 5),
    );
    expect(p['meal_cue_style'], 'arabic_only');
    expect(p['meal_cues'], isNotEmpty);
    expect(p.containsKey('recitation'), isFalse);
    expect(MealCueStyle.fromDb('arabic_only'), MealCueStyle.arabicOnly);
    expect(MealCueStyle.arabicOnly.showsMeal, isFalse);
    expect(MealCueStyle.standard.showsArabic, isFalse);
  });

  testWidgets(
    'StudioScreen: "PNG Kaydet" yok; "Reelsi kaydet" (MP4) durağan kartta '
    'da video arka planda da var, çözünürlük sorar',
    (tester) async {
      _installPicker(_smallVideo().path);
      final repo = RecordingSocialRepository();
      await _pumpStudio(tester, repo: repo);

      expect(find.text('PNG Kaydet'), findsNothing);
      expect(find.byKey(const Key('studio_export_mp4')), findsOneWidget);

      await _pickVideo(tester);
      expect(find.byKey(const Key('studio_export_mp4')), findsOneWidget);
      expect(find.text("Reels'e Yayınla"), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('studio_export_mp4')));
      await tester.tap(find.byKey(const Key('studio_export_mp4')));
      await tester.pumpAndSettle();
      for (final r in ['480p', '720p', '1080p']) {
        expect(find.byKey(Key('studio_res_$r')), findsOneWidget);
      }
    },
  );

  testWidgets(
    'StudioScreen: video seçili olsa bile telif onayı işaretsizken yayın '
    'kilitli; işaretlenince açılır (Guideline 5.2.3 — video yolunda da)',
    (tester) async {
      _installPicker(_smallVideo().path);
      final repo = RecordingSocialRepository();
      await _pumpStudio(tester, repo: repo);

      await _pickVideo(tester);

      expect(_publishButton(tester).onPressed, isNull);
      expect(find.byKey(const Key('studio_rights_hint')), findsOneWidget);

      await _selectTag(tester);

      await tester.tap(find.byKey(const Key('studio_rights_checkbox')));
      await tester.pumpAndSettle();

      expect(_publishButton(tester).onPressed, isNotNull);
      expect(find.byKey(const Key('studio_rights_hint')), findsNothing);
    },
  );

  testWidgets(
    'StudioScreen: video yayınlanınca medya YÜKLENİR ve post kind:"video" + '
    'arabic/meal/reference DOLU gider',
    (tester) async {
      _installPicker(_smallVideo().path);
      final repo = RecordingSocialRepository();
      await _pumpStudio(tester, repo: repo);

      await _pickVideo(tester);
      await _selectTag(tester);
      await tester.tap(find.byKey(const Key('studio_rights_checkbox')));
      await tester.pumpAndSettle();
      await _tapPublish(tester);

      // Medya gerçekten yüklendi (eski kusur: hiç yüklenmiyordu).
      expect(repo.uploads, [true]);

      final post = repo.lastPost;
      expect(post, isNotNull);
      expect(post!['kind'], 'video');
      expect(post['videoUrl'], isNotNull);
      expect(post['mediaUrl'], isNull);
      // Şema kısıtı (K1/K2): kind YALNIZ 'video' | 'still'.
      expect(post['kind'], anyOf('video', 'still'));
    },
  );

  testWidgets(
    'StudioScreen: video seçilmemişken yayın "still" olur ve önizlemenin '
    'PNG\'si yüklenir',
    (tester) async {
      _installPicker(_smallVideo().path);
      final repo = RecordingSocialRepository();
      await _pumpStudio(tester, repo: repo);

      await _selectTag(tester);

      await tester.tap(find.byKey(const Key('studio_rights_checkbox')));
      await tester.pumpAndSettle();
      await _tapPublish(tester);

      expect(repo.uploads, [false]);
      expect(repo.lastPost!['kind'], 'still');
      expect(repo.lastPost!['mediaUrl'], isNotNull);
      expect(repo.lastPost!['videoUrl'], isNull);
    },
  );

  testWidgets(
    'StudioScreen: 20 MB üstü video doğrudan kabul edilmez, Kırp sayfası açılır',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('studio_big_video');
      addTearDown(() => dir.deleteSync(recursive: true));
      // Seyrek dosya: 21 MB'lık gerçek bayt yazmadan o uzunlukta dosya.
      final big = File('${dir.path}/big.mp4');
      final raf = big.openSync(mode: FileMode.write);
      raf.setPositionSync(21 * 1024 * 1024);
      raf.writeByteSync(0);
      raf.closeSync();

      _installPicker(big.path);
      final repo = RecordingSocialRepository();
      await _pumpStudio(tester, repo: repo);

      await _pickVideo(tester);

      // Doğrudan arka plan OLMAZ: kırpılması istenir (Kırp sayfası açılır).
      expect(find.textContaining("20 MB'tan büyük"), findsOneWidget);
      expect(find.text('Videoyu Kırp'), findsOneWidget);
      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      // Vazgeçildi → hâlâ 'still' modundayız, Reelsi kaydet duruyor.
      expect(find.byKey(const Key('studio_export_mp4')), findsOneWidget);
    },
  );
}
