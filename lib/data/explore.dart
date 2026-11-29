import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/explore_ranking.dart';
import 'backend_repositories.dart';

/// Reels Keşfet: hazır etiketler, izleme sinyali ve kişisel sıralama.
/// Sunucu tarafı: `supabase/migrations/20261121150000_reel_tags_explore.sql`.

class ReelTag {
  const ReelTag(this.slug, this.label);
  final String slug;
  final String label;
}

/// `reel_tags` seed'inin aynası — çevrimdışı/test/göç öncesi yedek.
const kFallbackReelTags = <ReelTag>[
  ReelTag('sabir', 'Sabır'),
  ReelTag('tevekkul', 'Tevekkül'),
  ReelTag('sukur', 'Şükür'),
  ReelTag('umut', 'Umut'),
  ReelTag('huzur', 'Huzur'),
  ReelTag('dua', 'Dua'),
  ReelTag('merhamet', 'Merhamet'),
  ReelTag('adalet', 'Adalet'),
  ReelTag('af', 'Af ve Bağışlama'),
  ReelTag('anne-baba', 'Anne-Babaya İyilik'),
  ReelTag('ilim', 'İlim'),
  ReelTag('korku-kaygi', 'Korku & Kaygı'),
  ReelTag('tilavet', 'Tilavet'),
  ReelTag('meal', 'Meal'),
  ReelTag('tefsir', 'Tefsir'),
  ReelTag('kissa', 'Kıssa'),
  ReelTag('namaz', 'Namaz'),
  ReelTag('olum-ahiret', 'Ölüm & Ahiret'),
  ReelTag('aile', 'Aile'),
  ReelTag('genclik', 'Gençlik'),
  ReelTag('peygamber-sevgisi', 'Peygamber Sevgisi'),
];

/// En az / en çok etiket (sunucudaki feed_posts_tags_guard ile aynı).
const kMinReelTags = 1;
const kMaxReelTags = 3;

/// Etkin etiket listesi (sıralı). Supabase yok/hata → yedek liste.
final reelTagsProvider = FutureProvider<List<ReelTag>>((ref) async {
  final c = ref.watch(supabaseClientProvider);
  if (c == null) return kFallbackReelTags;
  try {
    final rows = await c
        .from('reel_tags')
        .select('slug, label')
        .eq('active', true)
        .order('sort', ascending: true); // istemci varsayılanı azalan
    final tags = [
      for (final r in rows as List)
        ReelTag(r['slug'] as String, r['label'] as String),
    ];
    return tags.isEmpty ? kFallbackReelTags : tags;
  } catch (_) {
    return kFallbackReelTags;
  }
});

/// slug → görünen ad (bilinmeyen slug olduğu gibi gösterilir).
String reelTagLabel(String slug, List<ReelTag> tags) {
  for (final t in tags) {
    if (t.slug == slug) return t.label;
  }
  for (final t in kFallbackReelTags) {
    if (t.slug == slug) return t.label;
  }
  return slug;
}

/// `app_settings.explore` — bozuk/eksik → varsayılan.
class ExploreConfig {
  const ExploreConfig({
    this.personalRatio = 0.7,
    this.candidates = 150,
    this.seenDays = 3,
  });

  factory ExploreConfig.fromJson(Object? json) {
    if (json is! Map) return const ExploreConfig();
    num? n(String k) => json[k] is num ? json[k] as num : null;
    return ExploreConfig(
      personalRatio: (n('personal_ratio') ?? 0.7).toDouble().clamp(0.0, 1.0),
      candidates: (n('candidates') ?? 150).toInt().clamp(20, 500),
      seenDays: (n('seen_days') ?? 3).toInt().clamp(0, 30),
    );
  }

  final double personalRatio;
  final int candidates;
  final int seenDays;
}

/// `app_settings.explore` satırı; hata → varsayılan.
Future<ExploreConfig> fetchExploreConfig(SupabaseClient c) async {
  try {
    final row = await c
        .from('app_settings')
        .select('value')
        .eq('key', 'explore')
        .maybeSingle();
    return ExploreConfig.fromJson(row?['value']);
  } catch (_) {
    return const ExploreConfig();
  }
}

/// Kişisel sıralama: ilgi puanları + yakın zamanda izlenenler çekilir,
/// [rankExploreFeed] uygulanır. Her parça bağımsız düşer (göç öncesi / ağ
/// hatası) — akış bozulmaz, en kötü ihtimalle en yeni sıralamaya döner.
Future<List<FeedPost>> rankForMe(
  SupabaseClient c,
  List<FeedPost> posts,
  ExploreConfig config,
) async {
  final affinity = <String, double>{};
  final seen = <String>{};
  // İki çağrı paralel; her biri kendi hatasını yutar.
  Future<void> loadAffinity() async {
    try {
      final rows = await c.rpc('my_tag_affinity');
      for (final r in rows as List) {
        affinity[r['tag'] as String] = (r['score'] as num).toDouble();
      }
    } catch (e) {
      debugPrint('my_tag_affinity: $e');
    }
  }

  Future<void> loadSeen() async {
    if (config.seenDays <= 0) return;
    try {
      final since = DateTime.now()
          .toUtc()
          .subtract(Duration(days: config.seenDays))
          .toIso8601String();
      final rows = await c
          .from('reel_views')
          .select('post_id')
          .gte('last_at', since);
      for (final r in rows as List) {
        seen.add(r['post_id'] as String);
      }
    } catch (e) {
      debugPrint('reel_views: $e');
    }
  }

  await Future.wait([loadAffinity(), loadSeen()]);
  final byId = {for (final p in posts) p.id: p};
  final ranked = rankExploreFeed(
    [
      for (final p in posts)
        ExploreItem(
          id: p.id,
          tags: p.tags,
          createdAt: p.createdAt ?? DateTime.utc(2000),
          likeCount: p.likeCount,
          commentCount: p.commentCount,
        ),
    ],
    affinity,
    seen,
    personalRatio: config.personalRatio,
    now: DateTime.now(),
  );
  return [for (final i in ranked) byId[i.id]!];
}

/// İzleme kaydı (ilgi sinyali). Hata yutulur — oynatmayı asla engellemez.
class ReelViewTracker {
  ReelViewTracker(this._client);
  final SupabaseClient? _client;

  void record(String postId, double watchSec, double? durationSec) {
    final c = _client;
    if (c == null || c.auth.currentUser == null || watchSec < 1) return;
    c
        .rpc(
          'record_reel_view',
          params: {
            'p_post': postId,
            'p_watch': watchSec,
            'p_duration': durationSec ?? 0,
          },
        )
        .then((_) {}, onError: (Object e) => debugPrint('reel view: $e'));
  }
}

final reelViewTrackerProvider = Provider<ReelViewTracker>(
  (ref) => ReelViewTracker(ref.watch(supabaseClientProvider)),
);

// ── Yönetici: etiket düzenleme ──────────────────────────────────────────────

/// Yönetici: gönderinin etiketlerini değiştirir. Sunucu kuralı
/// (feed_posts_tags_guard) yöneticide durumu bozmaz; RLS yalnız yöneticiye
/// başkasının gönderisini günceller. Hata yutulmaz (ekran gösterir).
Future<void> updatePostTags(
  SupabaseClient c,
  String postId,
  List<String> tags,
) async {
  await c.from('feed_posts').update({'tags': tags}).eq('id', postId);
}

/// Yönetici: onaylı ama etiketsiz (göç öncesi) reels'ler — Keşfet'te nötr
/// kalmasınlar diye elle etiketlenir.
final untaggedPostsProvider = FutureProvider.autoDispose<List<FeedPost>>((
  ref,
) async {
  final c = ref.watch(supabaseClientProvider);
  if (c == null) return const [];
  final rows = await c
      .from('feed_posts')
      .select(kFeedPostSelect)
      .eq('status', 'approved')
      .eq('tags', '{}')
      .order('created_at', ascending: false)
      .limit(50);
  return [
    for (final r in rows as List)
      FeedPost.fromMap(r as Map<String, dynamic>, myId: null),
  ];
});
