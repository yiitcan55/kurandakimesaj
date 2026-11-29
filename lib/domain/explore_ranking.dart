import 'dart:math' as math;

/// Keşfet sıralamasının ihtiyaç duyduğu gönderi özeti (FeedPost'tan maplenir).
class ExploreItem {
  const ExploreItem({
    required this.id,
    required this.tags,
    required this.createdAt,
    this.likeCount = 0,
    this.commentCount = 0,
  });

  final String id;
  final List<String> tags;
  final DateTime createdAt;
  final int likeCount;
  final int commentCount;
}

/// Reels Keşfet sıralaması.
///
/// * [affinity]: etiket → ilgi puanı (`my_tag_affinity()` RPC; beğeni, yorum,
///   kayıt ve izleme süresinden). Negatif = hızlı geçilen etiket.
/// * Kişisel liste: ilgi puanı > 0 olan gönderiler, puan × tazelik.
/// * Keşif listesi: kalanlar (ilgi dışı ve etiketsiz dahil), tazelik ×
///   etkileşim. Kullanıcı tek konuya hapsolmaz, yeni ilgileri öğrenilir.
/// * İki liste [personalRatio] oranında iç içe dizilir (0.7 → 10'da 7/3).
/// * [seen] (son günlerde izlenenler) sona itilir — çıkarılmaz, içerik azken
///   akış boşalmasın.
/// * İlgi verisi yoksa (yeni kullanıcı) en yeni sıralama — bugünkü davranış.
///
/// ponytail: 150 aday üzerinde istemcide sıralanıyor; gönderi sayısı binlere
/// çıkınca aynı mantığı SQL RPC'ye taşı.
List<ExploreItem> rankExploreFeed(
  List<ExploreItem> items,
  Map<String, double> affinity,
  Set<String> seen, {
  double personalRatio = 0.7,
  required DateTime now,
}) {
  final unseen = [
    for (final i in items)
      if (!seen.contains(i.id)) i,
  ];
  final watched = [
    for (final i in items)
      if (seen.contains(i.id)) i,
  ]..sort(_newestFirst);

  if (!affinity.values.any((v) => v > 0)) {
    return [...unseen..sort(_newestFirst), ...watched];
  }

  double fresh(ExploreItem i) {
    final hours = now.difference(i.createdAt).inMinutes / 60;
    return 1 / (1 + math.max(0, hours) / 48);
  }

  double interest(ExploreItem i) =>
      i.tags.fold(0, (s, t) => s + (affinity[t] ?? 0));

  final personal = [
    for (final i in unseen)
      if (interest(i) > 0) i,
  ]..sort((a, b) => (interest(b) * fresh(b)).compareTo(interest(a) * fresh(a)));
  double popular(ExploreItem i) =>
      fresh(i) * (1 + math.log(1 + i.likeCount + 2 * i.commentCount));
  final explore = [
    for (final i in unseen)
      if (interest(i) <= 0) i,
  ]..sort((a, b) => popular(b).compareTo(popular(a)));

  final exploreShare = (1 - personalRatio).clamp(0.0, 1.0);
  final out = <ExploreItem>[];
  var p = 0, e = 0;
  while (p < personal.length || e < explore.length) {
    // Şimdiye kadar düşen keşif payı yerine getirildi mi? (küçük epsilon:
    // 10 × 0.3 kayan nokta yuvarlamasında 2.9999… olmasın)
    final dueExplore = ((out.length + 1) * exploreShare + 1e-9).floor() > e;
    final takeExplore =
        e < explore.length && (dueExplore || p >= personal.length);
    out.add(takeExplore ? explore[e++] : personal[p++]);
  }
  return [...out, ...watched];
}

int _newestFirst(ExploreItem a, ExploreItem b) =>
    b.createdAt.compareTo(a.createdAt);
