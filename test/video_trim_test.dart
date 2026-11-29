import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kurandakimesaj/data/backend_repositories.dart';
import 'package:kurandakimesaj/data/video_trim.dart';
import 'package:kurandakimesaj/domain/studio_card.dart';
import 'package:kurandakimesaj/features/studio/video_trim_sheet.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// 20 sn'lik sahte video.
class _FakeVideoPlatform extends VideoPlayerPlatform
    with MockPlatformInterfaceMixin {
  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => 1;

  /// Dinlenince "hazır" olayı gelir (akış kapanmaz).
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    late final StreamController<VideoEvent> c;
    c = StreamController<VideoEvent>(
      onListen: () => c.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 20),
          size: const Size(1080, 1920),
        ),
      ),
    );
    return c.stream;
  }

  @override
  Future<void> dispose(int playerId) async {}
  @override
  Future<void> play(int playerId) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox.shrink();
}

class _FakeTrim extends VideoTrimService {
  final calls = <(int, int)>[];
  @override
  Future<VideoTrimResult> trim(
    String path, {
    required int startMs,
    required int endMs,
  }) async {
    calls.add((startMs, endMs));
    return (path: '/cache/trim.mp4', startSec: 4.6, durationSec: 10.4);
  }
}

void main() {
  group('clampTrimRange', () {
    test('en kısa süre: oynatılan uç diğerini iter', () {
      final r = clampTrimRange(const RangeValues(9, 10), 20, movedStart: false);
      expect((r.start, r.end), (9, 12));
      final s = clampTrimRange(const RangeValues(9, 10), 20, movedStart: true);
      expect((s.start, s.end), (7, 10));
    });

    test('sınırlarda kayar, dışarı taşmaz', () {
      final r = clampTrimRange(const RangeValues(0, 1), 20, movedStart: true);
      expect((r.start, r.end), (0, 3));
      final e = clampTrimRange(
        const RangeValues(19, 20),
        20,
        movedStart: false,
      );
      expect((e.start, e.end), (17, 20));
    });

    test('video en kısa süreden kısaysa tamamı', () {
      final r = clampTrimRange(const RangeValues(1, 2), 2.5, movedStart: true);
      expect((r.start, r.end), (0, 2.5));
    });
  });

  group('audio_start_sec yükü', () {
    Map<String, dynamic> build({String? track, double start = 0}) =>
        buildFeedPostPayload(
          uid: 'u',
          kind: 'still',
          reference: '',
          arabic: '',
          meal: '',
          audioTrackId: track,
          studio: StudioReelExtras(durationSec: 20, audioStartSec: start),
        );

    test('müzik + başlangıç → 1 ondalığa yuvarlanır', () {
      expect(build(track: 't', start: 12.345)['audio_start_sec'], 12.3);
    });

    test('başlangıç 0 ya da müzik yoksa kolon yazılmaz', () {
      expect(build(track: 't').containsKey('audio_start_sec'), isFalse);
      expect(build(start: 5).containsKey('audio_start_sec'), isFalse);
    });
  });

  group('user_audio_url yükü (videodan ayrılan ses)', () {
    Map<String, dynamic> build({String? track}) => buildFeedPostPayload(
      uid: 'u',
      kind: 'still',
      reference: '',
      arabic: '',
      meal: '',
      audioTrackId: track,
      studio: const StudioReelExtras(
        durationSec: 7,
        userAudioUrl: 'https://x/post-media/u/1.mp4',
      ),
    );

    test('ayrılan ses yazılır', () {
      expect(build()['user_audio_url'], 'https://x/post-media/u/1.mp4');
    });

    test('küratörlü müzik varken yazılmaz (sunucu CHECK de reddeder)', () {
      expect(build(track: 't').containsKey('user_audio_url'), isFalse);
    });
  });

  group('Kırp sayfası', () {
    setUp(() {
      GoogleFonts.config.allowRuntimeFetching = false;
      VideoPlayerPlatform.instance = _FakeVideoPlatform();
    });

    Future<_FakeTrim> pump(WidgetTester tester) async {
      final fake = _FakeTrim();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [videoTrimServiceProvider.overrideWithValue(fake)],
          child: const MaterialApp(
            home: Scaffold(body: VideoTrimSheet(path: '/a.mp4')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return fake;
    }

    testWidgets('aralık değişmeden "Kes" kapalı; değişince seçilen ms gider', (
      tester,
    ) async {
      final fake = await pump(tester);
      expect(
        find.text('Başlangıç 0:00 · Bitiş 0:20 · 20.0 sn'),
        findsOneWidget,
      );
      FilledButton apply() =>
          tester.widget<FilledButton>(find.byKey(const Key('trim_apply')));
      expect(apply().onPressed, isNull);

      final slider = tester.widget<RangeSlider>(
        find.byKey(const Key('trim_range')),
      );
      slider.onChanged!(const RangeValues(5, 15));
      await tester.pump();
      expect(
        find.text('Başlangıç 0:05 · Bitiş 0:15 · 10.0 sn'),
        findsOneWidget,
      );
      expect(apply().onPressed, isNotNull);

      await tester.tap(find.byKey(const Key('trim_apply')));
      await tester.pumpAndSettle();
      expect(fake.calls, [(5000, 15000)]);
    });

    testWidgets('kanal yoksa kullanıcıya Türkçe hata', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            videoTrimServiceProvider.overrideWithValue(_ThrowingTrim()),
          ],
          child: const MaterialApp(
            home: Scaffold(body: VideoTrimSheet(path: '/a.mp4')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      tester
          .widget<RangeSlider>(find.byKey(const Key('trim_range')))
          .onChanged!(const RangeValues(2, 12));
      await tester.pump();
      await tester.tap(find.byKey(const Key('trim_apply')));
      await tester.pumpAndSettle();
      expect(
        find.text('Bu cihazda video kesme desteklenmiyor.'),
        findsOneWidget,
      );
    });
  });
}

class _ThrowingTrim extends VideoTrimService {
  @override
  Future<VideoTrimResult> trim(
    String path, {
    required int startMs,
    required int endMs,
  }) => throw MissingPluginException();
}
