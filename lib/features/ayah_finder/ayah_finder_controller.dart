import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/backend_repositories.dart';
import '../../data/meal_video_store.dart';
import '../../domain/models.dart';

/// Ayet Bulucu durumu — null: henüz arama yok. Mantık burada, View saf.
class AyahFinderController extends AsyncNotifier<AyahFinderResult?> {
  @override
  Future<AyahFinderResult?> build() async => null;

  IAyahFinderRepository get _repo => ref.read(ayahFinderRepositoryProvider);

  /// Galeriden/ekran görüntüsünden ayet bul.
  Future<void> fromGallery() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery);
    if (file == null) return; // kullanıcı vazgeçti — durum değişmez
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final bytes = await file.readAsBytes();
      final mime = file.mimeType ?? _guessMime(file.path);
      return _repo.findFromImage(bytes, mime: mime);
    });
  }

  /// Paylaş menüsünden gelen görselle ayet bul (Faz 3).
  Future<void> fromSharedImage(String path) async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final bytes = await File(path).readAsBytes();
      return _repo.findFromImage(bytes, mime: _guessMime(path));
    });
  }

  /// Galeriden tilavet videosu seç → ayetleri bul (Meal ve Tefsir Bul).
  Future<void> fromGalleryVideo() async {
    final file = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (file == null) return;
    await fromVideo(file.path);
  }

  /// Videodaki tilaveti cihazın ses tanıyıcısıyla tanır. Video yayınlanmaz;
  /// önbellekteki kopyası arama biter bitmez silinir.
  Future<void> fromVideo(String path) async {
    state = const AsyncValue.loading();
    final store = ref.read(mealVideoStoreProvider);
    state = await AsyncValue.guard(() async {
      try {
        final f = File(path);
        if (!f.existsSync()) {
          return const AyahFinderResult(
            status: AyahFinderStatus.error,
            errorCode: 'video_missing',
          );
        }
        if (f.lengthSync() > kAyahVideoMaxBytes) {
          return const AyahFinderResult(
            status: AyahFinderStatus.error,
            errorCode: 'file_too_large',
          );
        }
        return await _repo.findFromVideo(path);
      } finally {
        await store.discard(path);
      }
    });
  }

  /// Paylaşılan bağlantı: uygulama video indirmez (App Store 5.2.3) →
  /// ekranda "videoyu cihazına kaydet" yönlendirmesi gösterilir.
  void showLinkHint() => state = const AsyncValue.data(
    AyahFinderResult(status: AyahFinderStatus.error, errorCode: 'link_shared'),
  );

  String _guessMime(String path) {
    final p = path.toLowerCase();
    if (p.endsWith('.png')) return 'image/png';
    if (p.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }
}

final ayahFinderProvider =
    AsyncNotifierProvider<AyahFinderController, AyahFinderResult?>(
      AyahFinderController.new,
    );

/// Paylaş menüsünden gelen girdi (Faz 3). `app.dart` `set` ile yazar,
/// AyahFinderScreen bir kez okuyup `clear()` ile null'a çeker.
/// imagePath: paylaşılan görsel; videoPath: paylaşılan video; url: paylaşılan metin.
typedef SharedAyahInput = ({String? imagePath, String? videoPath, String? url});

class SharedAyahInputNotifier extends Notifier<SharedAyahInput?> {
  @override
  SharedAyahInput? build() => null;

  void set(SharedAyahInput input) => state = input;
  void clear() => state = null;
}

final sharedAyahInputProvider =
    NotifierProvider<SharedAyahInputNotifier, SharedAyahInput?>(
      SharedAyahInputNotifier.new,
    );

/// Paylaşılan her girdi (görsel, video, bağlantı) Meal ve Tefsir Bul'a gider.
String sharedRouteFor(SharedAyahInput input) => '/ayah-finder';
