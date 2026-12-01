import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:kurandakimesaj/data/backend_repositories.dart';
import 'package:kurandakimesaj/features/community/community_screens.dart';
import 'package:kurandakimesaj/features/community/reel_upload_queue.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'support/recording_social_repository.dart';

/// "Yayınla" → ekran HEMEN kapanır, yükleme arka plan kuyruğunda sürer.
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

/// Yüklemeyi [gate] tamamlanana dek bekleten, ilerleme bildiren sahte repo.
class GatedSocialRepository extends RecordingSocialRepository {
  final gate = Completer<void>();

  @override
  Future<String> uploadPostMedia(
    Uint8List bytes, {
    required bool isVideo,
    void Function(double)? onProgress,
    String? audioExt,
  }) async {
    onProgress?.call(0.5);
    await gate.future;
    return super.uploadPostMedia(
      bytes,
      isVideo: isVideo,
      onProgress: onProgress,
      audioExt: audioExt,
    );
  }
}

/// google_fonts hatası `runAsync` sırasında fire-and-forget future'da fırlar
/// (bkz. studio_render_offscreen_test.dart `_fontSafe`); yalnız onu yut.
Future<void> _fontSafe(Future<void> Function() body) {
  final done = Completer<void>();
  runZonedGuarded(
    () async {
      try {
        await body();
        if (!done.isCompleted) done.complete();
      } catch (e, s) {
        if (!done.isCompleted) done.completeError(e, s);
      }
    },
    (e, s) {
      if (!e.toString().contains('GoogleFonts') && !done.isCompleted) {
        done.completeError(e, s);
      }
    },
  );
  return done.future;
}

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);
  testWidgets(
    'CreatePostSheet: Yayınla → sheet hemen kapanır, yükleme kuyrukta '
    'biter ve gönderi açıklama + etiketlerle oluşturulur',
    (tester) async => _fontSafe(() async {
      final tempDir = Directory.systemTemp.createTempSync('reel_bg_test');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final small = File('${tempDir.path}/reel.mp4')
        ..writeAsBytesSync(List<int>.filled(1024, 0));
      final original = ImagePickerPlatform.instance;
      ImagePickerPlatform.instance = _FakeImagePickerPlatform(small.path);
      addTearDown(() => ImagePickerPlatform.instance = original);
      await tester.binding.setSurfaceSize(const Size(400, 1500));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = GatedSocialRepository();
      final c = ProviderContainer(
        overrides: [
          socialRepositoryProvider.overrideWithValue(repo),
          isSignedInProvider.overrideWithValue(true),
          publishesDirectlyProvider.overrideWith((ref) async => false),
        ],
      );
      addTearDown(c.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => const CreatePostSheet(),
                  ),
                  child: const Text('aç'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('aç'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('create_post_caption')),
        'Şükür ile sabır',
      );
      await tester.tap(find.byKey(const Key('create_post_pick_video')));
      await tester.pumpAndSettle();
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
      final rights = find.byKey(const Key('create_post_rights_checkbox'));
      await tester.ensureVisible(rights);
      await tester.tap(rights);
      await tester.pumpAndSettle();

      final publish = find.byKey(const Key('create_post_publish'));
      await tester.ensureVisible(publish);
      await tester.tap(publish);
      // Gerçek dosya okuması (readAsBytes) sahte saatte ilerlemez.
      for (
        var i = 0;
        i < 10 && find.byType(CreatePostSheet).evaluate().isNotEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      // Yükleme sürerken sheet çoktan kapandı; kuyruk ilerlemeyi gösteriyor.
      expect(find.byType(CreatePostSheet), findsNothing);
      expect(
        c.read(reelUploadProvider).single.status,
        ReelUploadStatus.uploading,
      );
      // Yükleme %95'e ölçeklenir; son %5 createPost içindir.
      expect(c.read(reelUploadProvider).single.progress, 0.47);
      expect(repo.lastPost, isNull);

      repo.gate.complete();
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(repo.uploads, [true]);
      expect(repo.lastPost!['caption'], 'Şükür ile sabır');
      expect(repo.lastPost!['tags'], ['sabir']);
      expect(repo.lastPost!['kind'], 'video');
      expect(c.read(reelUploadProvider).single.status, ReelUploadStatus.done);
      await tester.pump(kReelUploadDoneHold);
    }),
  );
}
