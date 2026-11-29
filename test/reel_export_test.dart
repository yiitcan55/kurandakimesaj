import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/domain/meal_cues.dart';
import 'package:kurandakimesaj/domain/studio_layers.dart';
import 'package:kurandakimesaj/features/studio/reel_export.dart';

LayerFrame _f(String id, double s, double e) =>
    LayerFrame(id: id, startSec: s, endSec: e);

void main() {
  test('Bantlar video katmanlarında bölünür; z-sırası korunur', () {
    final els = buildExportSegments(
      layers: [
        TextLayer(_f('t1', 0, 4), text: 'Alt'),
        VideoLayer(_f('v', 1, 3), url: '/v.mp4', durationSec: 2),
        BoxLayer(_f('b', 2, 6)),
      ],
      cues: const [],
      durationSec: 6,
    );
    expect(els.length, 3);
    expect((els[0] as ExportBand).layers.single.id, 't1');
    expect(els[1], isA<ExportVideo>());
    expect((els[2] as ExportBand).layers.single.id, 'b');
    // İçeriksiz aralık PNG üretmez: t1 yalnız 0–4.
    expect((els[0] as ExportBand).segments, [(0.0, 4.0)]);
    expect((els[2] as ExportBand).segments, [(2.0, 6.0)]);
  });

  test('Altyazı en üst banda girer ve cue içinde sayfa dilimlenir', () {
    final els = buildExportSegments(
      layers: [TextLayer(_f('t', 0, 2), text: 'x')],
      cues: const [MealCue(startSec: 2, endSec: 3, surah: 1, ayah: 1)],
      durationSec: 5,
    );
    final band = els.single as ExportBand;
    expect(band.subtitle, isTrue);
    expect(band.segments, [(0.0, 2.0), (2.0, 2.5), (2.5, 3.0)]);
  });

  test('fxSpec: efektsiz null; bulanıklık çıktı ölçeğine çekilir', () {
    expect(fxSpec(LayerFx.none), isNull);
    final s = fxSpec(
      const LayerFx(cropL: 0.1, quarterTurns: 1, blur: 4),
      blurScale: 3,
    )!;
    expect(s['crop'], [0.1, 0.0, 0.0, 0.0]);
    expect(s['q'], 1);
    expect(s['blur'], 12);
    expect(s.containsKey('matrix'), isFalse);
  });
}
