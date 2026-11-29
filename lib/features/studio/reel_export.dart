import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/meal_cues.dart';
import '../../domain/studio_layers.dart';

/// "Reelsi kaydet" çözünürlükleri (9:16).
enum ReelResolution {
  p480(480, 854, '480p'),
  p720(720, 1280, '720p'),
  p1080(1080, 1920, '1080p');

  const ReelResolution(this.width, this.height, this.label);
  final int width;
  final int height;
  final String label;
}

/// Dışa aktarmanın z-sırası öğesi: şeffaf PNG "bandı" ya da video katmanı.
sealed class ExportElement {
  const ExportElement();
}

/// Ardışık video-dışı katmanlar (+ en üstteyse altyazı). [segments]: içeriğin
/// değişmediği aralıklar (sn); her biri için bir PNG çizilir.
class ExportBand extends ExportElement {
  const ExportBand(this.layers, this.segments, {this.subtitle = false});
  final List<StudioLayer> layers;
  final List<(double, double)> segments;
  final bool subtitle;
}

class ExportVideo extends ExportElement {
  const ExportVideo(this.layer);
  final VideoLayer layer;
}

/// Katmanları video katmanlarında bölerek z-sıralı öğelere çevirir. Altyazı
/// ([cues]) en üst banda girer; cue içinde uzun meal sayfalandığı için cue'lar
/// [pageSec]'lik dilimlere bölünür. İçeriksiz aralık PNG üretmez.
List<ExportElement> buildExportSegments({
  required List<StudioLayer> layers,
  required List<MealCue> cues,
  required double durationSec,
  double pageSec = 0.5,
}) {
  final groups = <List<StudioLayer>>[[]];
  final out = <ExportElement>[];
  final videos = <VideoLayer>[];
  for (final l in layers) {
    if (l is VideoLayer) {
      videos.add(l);
      groups.add([]);
    } else {
      groups.last.add(l);
    }
  }
  for (var i = 0; i < groups.length; i++) {
    final top = i == groups.length - 1;
    final band = groups[i];
    final cuts = <double>{0, durationSec};
    for (final l in band) {
      cuts
        ..add(l.frame.startSec)
        ..add(l.frame.endSec);
    }
    if (top) {
      for (final c in cues) {
        for (var t = c.startSec; t < c.endSec; t += pageSec) {
          cuts.add(t);
        }
        cuts.add(c.endSec);
      }
    }
    final sorted = cuts.where((t) => t >= 0 && t <= durationSec).toList()
      ..sort();
    final segs = <(double, double)>[];
    for (var k = 0; k + 1 < sorted.length; k++) {
      final a = sorted[k], b = sorted[k + 1];
      if (b - a < 0.01) continue;
      final mid = (a + b) / 2;
      final hasLayer = band.any((l) => l.frame.activeAt(mid));
      final hasCue = top && cueAt(cues, mid) != null;
      if (hasLayer || hasCue) segs.add((a, b));
    }
    if (segs.isNotEmpty) {
      out.add(ExportBand(band, segs, subtitle: top && cues.isNotEmpty));
    }
    if (i < videos.length) out.add(ExportVideo(videos[i]));
  }
  return out;
}

/// Efektin native'e giden biçimi (null = efekt yok). [blurScale]: önizleme
/// mantıksal pikselinden çıktı pikseline.
Map<String, Object>? fxSpec(LayerFx fx, {double blurScale = 1}) {
  if (fx.isNone) return null;
  return {
    if (fx.hasColor) 'matrix': fxMatrix(fx),
    if (fx.hasCrop) 'crop': [fx.cropL, fx.cropT, fx.cropR, fx.cropB],
    if (fx.quarterTurns != 0) 'q': fx.quarterTurns,
    if (fx.flipH) 'flipH': true,
    if (fx.blur > 0) 'blur': fx.blur * blurScale,
  };
}

/// Native MP4 üretici (Android: `ReelExportChannel.kt` Media3 Transformer;
/// iPhone: `AppDelegate.swift` `ReelExportChannel`). Çıktı uygulama önbelleğinde.
class ReelExportService {
  ReelExportService() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') {
        _onProgress?.call((call.arguments as num).toDouble());
      }
    });
  }

  static const _channel = MethodChannel('kurandakimesaj/reel_export');
  void Function(double percent)? _onProgress;

  /// Video dosyasının yolu; hata → [PlatformException].
  Future<String> export(
    Map<String, Object?> spec, {
    void Function(double percent)? onProgress,
  }) async {
    _onProgress = onProgress;
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('export', spec);
      final path = m?['path'] as String?;
      if (path == null) {
        throw PlatformException(code: 'export_failed', message: 'Boş yanıt');
      }
      return path;
    } finally {
      _onProgress = null;
    }
  }

  Future<void> cancel() => _channel.invokeMethod('cancel');
}

final reelExportServiceProvider = Provider<ReelExportService>(
  (ref) => ReelExportService(),
);

/// Kendi CDN'imizden (küratörlü müzik / Alafasy) önbelleğe indirir — kullanıcı
/// bağlantısı DEĞİL (5.2.3: bağlantıdan video indirme yok).
Future<File> downloadToFile(String url, File to) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close();
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(url));
    }
    await res.pipe(to.openWrite());
    return to;
  } finally {
    client.close();
  }
}

/// Sessiz WAV (16 kHz mono, 16 bit) — ses katmanını MP4'te geç başlatmak için
/// sekansın başına konur (Media3 / AVFoundation ikisi de WAV okur).
Future<File> writeSilenceWav(File to, int durationMs) async {
  const rate = 16000;
  final samples = (rate * durationMs / 1000).round();
  final dataLen = samples * 2;
  final b = ByteData(44 + dataLen);
  void str(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      b.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  b.setUint32(4, 36 + dataLen, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  b.setUint32(16, 16, Endian.little); // PCM başlık boyu
  b.setUint16(20, 1, Endian.little); // PCM
  b.setUint16(22, 1, Endian.little); // mono
  b.setUint32(24, rate, Endian.little);
  b.setUint32(28, rate * 2, Endian.little); // bayt/sn
  b.setUint16(32, 2, Endian.little); // blok hizası
  b.setUint16(34, 16, Endian.little); // bit
  str(36, 'data');
  b.setUint32(40, dataLen, Endian.little);
  return to.writeAsBytes(b.buffer.asUint8List());
}

/// [startSec]'te başlayan bir ses için MP4 ses sekansı: gerekirse önce
/// sessizlik, sonra kaynağın ilk [lengthSec] saniyesi.
Future<List<Map<String, Object?>>> delayedAudioSequence({
  required String path,
  required double startSec,
  required double lengthSec,
  required File silence,
}) async {
  final gapMs = (startSec * 1000).round();
  return [
    if (gapMs > 0)
      {
        'path': (await writeSilenceWav(silence, gapMs)).path,
        'startMs': 0,
        'endMs': gapMs,
      },
    {'path': path, 'startMs': 0, 'endMs': (lengthSec * 1000).round()},
  ];
}
