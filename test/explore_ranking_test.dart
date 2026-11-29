import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/domain/explore_ranking.dart';

final now = DateTime.utc(2026, 11, 21, 12);

ExploreItem item(
  String id, {
  List<String> tags = const [],
  int ageHours = 1,
  int likes = 0,
  int comments = 0,
}) => ExploreItem(
  id: id,
  tags: tags,
  createdAt: now.subtract(Duration(hours: ageHours)),
  likeCount: likes,
  commentCount: comments,
);

List<String> ids(List<ExploreItem> xs) => [for (final x in xs) x.id];

void main() {
  test('ilgi verisi yokken en yeni sıralama (bugünkü davranış)', () {
    final items = [
      item('eski', ageHours: 30),
      item('yeni', ageHours: 1),
      item('orta', ageHours: 10),
    ];
    expect(ids(rankExploreFeed(items, const {}, const {}, now: now)), [
      'yeni',
      'orta',
      'eski',
    ]);
  });

  test('her 10 gönderide 7 kişisel / 3 keşif', () {
    final items = [
      for (var i = 0; i < 20; i++)
        item('s$i', tags: ['sabir'], ageHours: i + 1),
      for (var i = 0; i < 20; i++) item('x$i', tags: ['ilim'], ageHours: i + 1),
    ];
    final ranked = rankExploreFeed(items, {'sabir': 5}, const {}, now: now);
    final firstTen = ranked.take(10).toList();
    expect(firstTen.where((e) => e.tags.contains('sabir')).length, 7);
    expect(firstTen.where((e) => e.tags.contains('ilim')).length, 3);
  });

  test('ilgilenilen etiket öne geçer', () {
    final items = [
      item('ilim', tags: ['ilim'], ageHours: 1),
      item('sabir', tags: ['sabir'], ageHours: 5),
    ];
    final ranked = rankExploreFeed(items, {'sabir': 5}, const {}, now: now);
    expect(ranked.first.id, 'sabir');
  });

  test('etiketsiz gönderi keşif payında yer alır', () {
    final items = [
      for (var i = 0; i < 9; i++) item('s$i', tags: ['sabir']),
      item('etiketsiz', ageHours: 2),
    ];
    final ranked = rankExploreFeed(items, {'sabir': 5}, const {}, now: now);
    expect(ids(ranked), contains('etiketsiz'));
    expect(ids(ranked).indexOf('etiketsiz'), lessThan(10));
  });

  test('izlenenler sona itilir, çıkarılmaz', () {
    final items = [
      item('izlendi', tags: ['sabir'], ageHours: 1),
      item('yeni', tags: ['sabir'], ageHours: 3),
    ];
    final ranked = rankExploreFeed(items, {'sabir': 5}, {'izlendi'}, now: now);
    expect(ids(ranked), ['yeni', 'izlendi']);
  });

  test('tekrar yok, hiçbir gönderi kaybolmaz', () {
    final items = [
      for (var i = 0; i < 13; i++)
        item('p$i', tags: i.isEven ? ['sabir'] : ['ilim', 'dua'], ageHours: i),
    ];
    final ranked = rankExploreFeed(
      items,
      {'sabir': 2, 'dua': 1},
      {'p3'},
      now: now,
    );
    expect(ranked.length, items.length);
    expect(ids(ranked).toSet().length, items.length);
  });

  test('negatif ilgi (hızlı geçilen etiket) kişisel listeye girmez', () {
    final items = [
      item('sevilmeyen', tags: ['korku-kaygi'], ageHours: 1),
      item('sevilen', tags: ['sabir'], ageHours: 2),
    ];
    final ranked = rankExploreFeed(
      items,
      {'sabir': 3, 'korku-kaygi': -1},
      const {},
      now: now,
    );
    expect(ranked.first.id, 'sevilen');
  });
}
