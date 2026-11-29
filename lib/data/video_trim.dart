import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Kesim sonucu: yeni dosya (uygulama önbelleğinde) + gerçek başlangıç
/// (anahtar kare; Android'de istenenden biraz önce olabilir) + süre.
typedef VideoTrimResult = ({String path, double startSec, double durationSec});

/// Videoyu cihazda, YENİDEN KODLAMADAN keser: Android `VideoTrimChannel.kt`
/// (MediaExtractor → MediaMuxer), iOS `AppDelegate.swift` `VideoTrimChannel`
/// (passthrough dışa aktarım). Hata `PlatformException` (`trim_args`,
/// `trim_failed`) ya da kanal yoksa `MissingPluginException`.
class VideoTrimService {
  const VideoTrimService();

  static const _channel = MethodChannel('kurandakimesaj/video_trim');

  Future<VideoTrimResult> trim(
    String path, {
    required int startMs,
    required int endMs,
  }) async {
    final m = await _channel.invokeMapMethod<String, Object?>('trim', {
      'path': path,
      'startMs': startMs,
      'endMs': endMs,
    });
    final out = m?['path'];
    if (out is! String) {
      throw PlatformException(code: 'trim_failed', message: 'Boş yanıt');
    }
    return (
      path: out,
      startSec: ((m!['actualStartMs'] as num?) ?? startMs) / 1000,
      durationSec: ((m['durationMs'] as num?) ?? (endMs - startMs)) / 1000,
    );
  }

  /// Ses ayırma: videonun yalnız sesini ([keepAudio]) ya da yalnız görüntüsünü
  /// tüm süreyle yeni bir mp4'e çıkarır. İz yoksa `PlatformException(no_track)`.
  Future<VideoTrimResult> extract(
    String path, {
    required bool keepAudio,
  }) async {
    final m = await _channel.invokeMapMethod<String, Object?>('extract', {
      'path': path,
      'keep': keepAudio ? 'audio' : 'video',
    });
    final out = m?['path'];
    if (out is! String) {
      throw PlatformException(code: 'trim_failed', message: 'Boş yanıt');
    }
    return (
      path: out,
      startSec: 0.0,
      durationSec: ((m!['durationMs'] as num?) ?? 0) / 1000,
    );
  }
}

final videoTrimServiceProvider = Provider<VideoTrimService>(
  (ref) => const VideoTrimService(),
);
