import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/data/backend_repositories.dart';
import 'package:kurandakimesaj/domain/studio_card.dart';
import 'package:kurandakimesaj/domain/studio_layers.dart';
import 'package:kurandakimesaj/features/studio/reel_export.dart';

LayerFrame _f(String id, {double s = 0, double e = 5}) =>
    LayerFrame(id: id, startSec: s, endSec: e);

void main() {
  group('Katman JSON: snd / a2 / aud', () {
    test('sesli video katmanı gidip gelir; varsayılan sessiz yazılmaz', () {
      const v = VideoLayer(
        LayerFrame(id: 'v1', startSec: 0, endSec: 5),
        url: 'a.mp4',
        durationSec: 5,
      );
      expect(v.toJson().containsKey('snd'), isFalse);
      final on = StudioLayer.fromJson(v.withSound(true).toJson())!;
      expect((on as VideoLayer).sound, isTrue);
      expect(StudioLayer.fromJson({...v.toJson(), 'snd': 1}), isNull);
    });

    test('"Hepsi birlikte" ayet aralığı a2 ile gidip gelir; tekil yazmaz', () {
      final one = AyahLayer(_f('a1'), surah: 1, ayah: 3);
      expect(one.toJson().containsKey('a2'), isFalse);
      expect((StudioLayer.fromJson(one.toJson()) as AyahLayer).ayahTo, 3);

      final many = AyahLayer(_f('a2'), surah: 2, ayah: 1, ayahTo: 5);
      final back = StudioLayer.fromJson(many.toJson()) as AyahLayer;
      expect((back.ayah, back.ayahTo), (1, 5));
      // Ters aralık ve 10 ayetten fazlası reddedilir.
      expect(StudioLayer.fromJson({...many.toJson(), 'a2': 0}), isNull);
      expect(StudioLayer.fromJson({...many.toJson(), 'a2': 11}), isNull);
    });

    test('ses katmanı gidip gelir; süresiz ses reddedilir', () {
      final a = AudioLayer(_f('s1', s: 2, e: 9), url: 'x.mp4', durationSec: 7);
      final back = StudioLayer.fromJson(a.toJson()) as AudioLayer;
      expect(
        (back.url, back.durationSec, back.frame.startSec),
        ('x.mp4', 7.0, 2.0),
      );
      expect(StudioLayer.fromJson({...a.toJson(), 'd': 0}), isNull);
    });
  });

  test('yayın yükü: square ve video_audio yalnız doğruysa yazılır', () {
    Map<String, dynamic> build(
      String kind, {
      bool sq = false,
      bool va = false,
    }) => buildFeedPostPayload(
      uid: 'u',
      kind: kind,
      reference: '',
      arabic: '',
      meal: '',
      studio: StudioReelExtras(durationSec: 5, square: sq, videoAudio: va),
    );
    expect(build('still').containsKey('square'), isFalse);
    expect(build('still', sq: true)['square'], isTrue);
    expect(build('video', va: true)['video_audio'], isTrue);
    // Videosuz gönderide videonun sesi anlamsız (sunucu da reddeder).
    expect(build('still', va: true).containsKey('video_audio'), isFalse);
  });

  test('sessiz WAV: geçerli başlık, süreye uygun veri boyu', () async {
    final dir = Directory.systemTemp.createTempSync('wav');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = await writeSilenceWav(File('${dir.path}/g.wav'), 1500);
    final bytes = f.readAsBytesSync();
    final b = ByteData.sublistView(bytes);
    expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
    expect(b.getUint32(24, Endian.little), 16000);
    expect(b.getUint32(40, Endian.little), 48000); // 1,5 sn × 16 kHz × 2 bayt

    final seq = await delayedAudioSequence(
      path: 'ses.mp4',
      startSec: 2,
      lengthSec: 3,
      silence: File('${dir.path}/g2.wav'),
    );
    expect(seq.map((e) => e['endMs']), [2000, 3000]);
    expect(seq.last['path'], 'ses.mp4');
    // Hemen başlayan seste sessizlik eklenmez.
    final now = await delayedAudioSequence(
      path: 'ses.mp4',
      startSec: 0,
      lengthSec: 3,
      silence: File('${dir.path}/g3.wav'),
    );
    expect(now, hasLength(1));
  });

  test('Reels süresi en uzun öğe: tilavet 6 sn + 44 sn ses → 45 sn', () {
    final layers = [
      AudioLayer(_f('s', s: 1, e: 5), url: 'a.mp4', durationSec: 44),
      const VideoLayer(
        LayerFrame(id: 'v', startSec: 2, endSec: 5),
        url: 'v.mp4',
        durationSec: 10,
      ),
      AyahLayer(_f('a', e: 90), surah: 1, ayah: 1), // görüntü: süre koymaz
    ];
    expect(longestItemSec([6], layers), 45);
    expect(longestItemSec([60], layers), 60, reason: 'uzun video kazanır');
    expect(longestItemSec(const [], const []), 0);
  });

  test(
    'tilavet ayet katmanları: cue başına, okunduğu aralıkta; şablon taşınır',
    () {
      var n = 0;
      final cues = [
        (start: 0.0, end: 4.0, surah: 1, ayah: 1),
        (start: 4.0, end: 9.5, surah: 1, ayah: 2),
      ];
      final plain = recitationAyahLayers(
        cues,
        AyahLayerMode.meal,
        newId: () => 'r${n++}',
      );
      expect(plain.map((l) => (l.ayah, l.frame.startSec, l.frame.endSec)), [
        (1, 0.0, 4.0),
        (2, 4.0, 9.5),
      ]);
      expect(plain.every((l) => l.mode == AyahLayerMode.meal), isTrue);

      final tpl = AyahLayer(
        const LayerFrame(id: 't', startSec: 0, endSec: 1, x: 0.3, y: 0.2),
        surah: 1,
        ayah: 1,
        font: 'Lora',
        size: 30,
      );
      final styled = recitationAyahLayers(
        cues,
        AyahLayerMode.both,
        template: tpl,
        newId: () => 'r${n++}',
      );
      expect(styled.every((l) => l.font == 'Lora' && l.size == 30), isTrue);
      expect(styled.every((l) => l.frame.x == 0.3 && l.frame.y == 0.2), isTrue);
      expect(styled.map((l) => l.id).toSet(), hasLength(2));
    },
  );
}
