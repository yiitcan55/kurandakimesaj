import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/data/backend_repositories.dart';
import 'package:kurandakimesaj/domain/studio_card.dart';
import 'package:kurandakimesaj/domain/studio_layers.dart';
import 'package:kurandakimesaj/features/studio/studio_fonts.dart';
import 'package:kurandakimesaj/features/studio/studio_layers_controller.dart';

LayerFrame _f(String id, [double s = 0, double e = 5]) =>
    LayerFrame(id: id, startSec: s, endSec: e);

final _all = <StudioLayer>[
  TextLayer(_f('t1'), text: 'Merhaba', font: 'Lora', color: 0xFFFFFFFF),
  AyahLayer(_f('a1', 1, 4), surah: 2, ayah: 255, mode: AyahLayerMode.both),
  const ImageLayer(
    LayerFrame(id: 'i1', startSec: 0, endSec: 3),
    url: 'https://x/a.png',
    aspect: 1.5,
  ),
  StickerLayer(_f('s1'), key: 'moon_stars'),
  BoxLayer(_f('b1'), color: 0x99000000, width: 0.8, height: 0.2, radius: 12),
];

void main() {
  group('StudioLayer JSON', () {
    test('her tür gidiş-dönüşte aynı kalır', () {
      final back = StudioLayer.listFromJson(StudioLayer.listToJson(_all));
      expect(back.length, _all.length);
      expect(StudioLayer.listToJson(back), StudioLayer.listToJson(_all));
      expect(back[1], isA<AyahLayer>());
      expect((back[1] as AyahLayer).ayah, 255);
    });

    test('ayet katmanı metin TAŞIMAZ (yalnız sure/ayet no)', () {
      final j = _all[1].toJson();
      expect(j.keys.toSet(), {
        't', 'id', 's', 'e', 'x', 'y', 'sc', 'r', 'o', //
        'su', 'a', 'm', 'f', 'c', 'sz', 'w',
      });
    });

    test('bozuk öğeler atlanır, liste olmayan girdi boş döner', () {
      final good = _all.first.toJson();
      expect(StudioLayer.listFromJson('x'), isEmpty);
      expect(StudioLayer.listFromJson(null), isEmpty);
      final bad = [
        good,
        {...good, 'id': 'z', 'f': 'Comic Sans'}, // liste dışı font
        {...good, 'id': 'y', 'tx': ' '}, // boş yazı
        {...good, 'id': 'w', 'tx': 'a' * 301}, // 300 sınırı
        {...good, 'id': 'v', 'e': -1}, // e <= s
        {...good, 'id': 'u', 't': 'video'}, // bilinmeyen tür
      ];
      expect(StudioLayer.listFromJson(bad).map((l) => l.id), ['t1']);
    });

    test('en fazla 30 katman okunur', () {
      final many = [
        for (var i = 0; i < 40; i++) TextLayer(_f('k$i'), text: 'x').toJson(),
      ];
      expect(StudioLayer.listFromJson(many).length, kMaxLayers);
    });

    test('yazı tipi listesi stüdyo fontlarıyla birebir aynı', () {
      expect(kLayerFonts, {for (final f in kStudioFonts) f.$1});
    });
  });

  group('zaman', () {
    test('activeLayersAt: s dahil, e hariç; sıra korunur', () {
      final ls = [
        TextLayer(_f('a', 0, 2), text: 'a'),
        TextLayer(_f('b', 1, 3), text: 'b'),
      ];
      expect(activeLayersAt(ls, 0).map((l) => l.id), ['a']);
      expect(activeLayersAt(ls, 1).map((l) => l.id), ['a', 'b']);
      expect(activeLayersAt(ls, 2).map((l) => l.id), ['b']);
      expect(activeLayersAt(ls, 3), isEmpty);
    });

    test('validateLayers: süre dışı ve tekrar eden kimlik reddedilir', () {
      expect(validateLayers(_all, 5), isNull);
      expect(validateLayers(_all, 4), contains('süresi'));
      expect(
        validateLayers([
          TextLayer(_f('a'), text: 'x'),
          TextLayer(_f('a'), text: 'y'),
        ], 5),
        contains('tekrar'),
      );
      final sevenImages = [
        for (var i = 0; i < 7; i++) ImageLayer(_f('i$i'), url: '/tmp/$i.png'),
      ];
      expect(validateLayers(sevenImages, 5), contains('görsel'));
    });

    test('clampSpan: süreye kırpar, en az 0,3 sn bırakır', () {
      expect(clampSpan(-2, 3, 10), (0.0, 3.0));
      expect(clampSpan(8, 20, 10), (8.0, 10.0));
      final (s, e) = clampSpan(9.9, 9.95, 10);
      expect(e - s, closeTo(kMinLayerSpan, 1e-9));
      expect(e, lessThanOrEqualTo(10));
    });
  });

  group('StudioLayersController', () {
    test('ekle / sırala (üstten) / gizle / sil', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final ctrl = c.read(studioLayersProvider.notifier);
      c.listen(studioLayersProvider, (_, _) {});
      for (final id in ['a', 'b', 'c']) {
        ctrl.add(TextLayer(_f(id), text: id));
      }
      List<String> ids() => [
        for (final l in c.read(studioLayersProvider).layers) l.id,
      ];
      expect(ids(), ['a', 'b', 'c']); // c en üstte
      expect(c.read(studioLayersProvider).selectedId, 'c');

      // Arayüzde satır 0 = c (en üst). c'yi en alta (satır 2) taşı.
      ctrl.reorderFromTop(0, 2);
      expect(ids(), ['c', 'a', 'b']);

      ctrl.toggleHidden('a');
      expect(
        [for (final l in c.read(studioLayersProvider).visible) l.id],
        ['c', 'b'],
      );

      ctrl.remove('b');
      expect(ids(), ['c', 'a']);
      expect(c.read(studioLayersProvider).hidden, {'a'});
    });

    test('görsel katman sınırı ve süre kırpma', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final ctrl = c.read(studioLayersProvider.notifier);
      c.listen(studioLayersProvider, (_, _) {});
      for (var i = 0; i < kMaxImageLayers; i++) {
        expect(ctrl.add(ImageLayer(_f('i$i'), url: '/p$i')), isTrue);
      }
      expect(ctrl.add(ImageLayer(_f('x'), url: '/p')), isFalse);

      ctrl.add(TextLayer(_f('t', 0, 20), text: 't'));
      ctrl.clampAll(8);
      final t = c.read(studioLayersProvider).layers.last;
      expect(t.frame.endSec, 8);
    });
  });

  test('yayın yükü: katmanlar layers kolonuna yazılır', () {
    final p = buildFeedPostPayload(
      uid: 'u',
      kind: 'still',
      reference: '',
      arabic: '',
      meal: '',
      studio: StudioReelExtras(durationSec: 5, layers: _all),
    );
    expect(p['layers'], StudioLayer.listToJson(_all));
    final none = buildFeedPostPayload(
      uid: 'u',
      kind: 'still',
      reference: '',
      arabic: '',
      meal: '',
      studio: const StudioReelExtras(durationSec: 5),
    );
    expect(none.containsKey('layers'), isFalse);
    // FeedPost.fromMap okur.
    final post = FeedPost.fromMap({
      'id': '1',
      'layers': p['layers'],
      'duration_sec': 5,
    }, myId: null);
    expect(post.layers.length, _all.length);
  });

  group('Nesne efektleri (LayerFx) + video katmanı', () {
    const fx = LayerFx(
      cropL: 0.1,
      quarterTurns: 1,
      flipH: true,
      brightness: 0.2,
      filter: FxFilter.mono,
      blur: 4,
    );

    test('fx JSON gidiş-dönüşü; varsayılanlar yazılmaz', () {
      expect(LayerFx.none.toJson(), isEmpty);
      expect(LayerFx.fromJson(null), LayerFx.none);
      expect(LayerFx.fromJson(fx.toJson()), fx);
      expect(LayerFx.fromJson({'f': 'neon'}), isNull);
      expect(LayerFx.fromJson({'q': 4}), isNull);
      expect(LayerFx.fromJson({'bl': 30}), isNull);
      expect(
        LayerFx.fromJson({
          'c': [0.5, 0, 0, 0],
        }),
        isNull,
      );
      expect(LayerFx.fromJson({'x': 1}), isNull);
    });

    test('fxMatrix: birim, mono gri, parlaklık sapması', () {
      expect(fxMatrix(LayerFx.none), [
        1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, //
      ]);
      final m = fxMatrix(const LayerFx(filter: FxFilter.mono));
      expect(m.sublist(0, 3), m.sublist(5, 8));
      expect(m[0] + m[1] + m[2], closeTo(1, 1e-9));
      final b = fxMatrix(const LayerFx(brightness: 0.5));
      expect(b[4], closeTo(51, 1e-9));
      expect(b[0], 1);
    });

    test('aspectAfter: kırpma + 90° dönüş', () {
      const f = LayerFx(cropL: 0.25, cropR: 0.25, quarterTurns: 1);
      expect(f.aspectAfter(2), closeTo(1, 1e-9));
      expect(const LayerFx(quarterTurns: 1).aspectAfter(2), closeTo(0.5, 1e-9));
    });

    test('img fx, vid, box bl JSON gidiş-dönüşü', () {
      final layers = <StudioLayer>[
        ImageLayer(_f('i'), url: 'https://x/a.png', aspect: 1.5, fx: fx),
        VideoLayer(
          _f('v'),
          url: 'https://x/a.mp4',
          aspect: 0.5625,
          durationSec: 4.2,
          fx: const LayerFx(filter: FxFilter.sepia),
        ),
        BoxLayer(_f('b'), blur: 6),
      ];
      final back = StudioLayer.listFromJson(StudioLayer.listToJson(layers));
      expect(back.length, 3);
      expect((back[0] as ImageLayer).fx, fx);
      final v = back[1] as VideoLayer;
      expect(v.durationSec, 4.2);
      expect(v.fx.filter, FxFilter.sepia);
      expect((back[2] as BoxLayer).blur, 6);
      // Efektsiz görselde `fx` anahtarı hiç yazılmaz (sunucu kümesi).
      expect(
        ImageLayer(_f('j'), url: 'https://x/b.png').toJson().containsKey('fx'),
        isFalse,
      );
      expect(validateLayers(layers, 5), isNull);
    });

    test('bg_fx yalnız video gönderide payload\'a girer; fromMap okur', () {
      Map<String, dynamic> p(String kind) => buildFeedPostPayload(
        uid: 'u',
        kind: kind,
        reference: '',
        arabic: '',
        meal: '',
        studio: const StudioReelExtras(durationSec: 5, bgFx: fx),
      );
      expect(p('video')['bg_fx'], fx.toJson());
      expect(p('still').containsKey('bg_fx'), isFalse);
      final post = FeedPost.fromMap({
        'id': '1',
        'bg_fx': fx.toJson(),
      }, myId: null);
      expect(post.bgFx, fx);
    });
  });
}
