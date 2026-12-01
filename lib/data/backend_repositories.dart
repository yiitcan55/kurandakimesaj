import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;

import 'package:dio/dio.dart' as dio;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../domain/meal_cues.dart';
import '../domain/models.dart';
import '../domain/recitation_timeline.dart';
import '../domain/studio_card.dart';
import '../domain/studio_layers.dart';
import '../features/ayah_finder/recite_controller.dart'
    show quranMatcherProvider;
import '../features/quran/quran_screens.dart' show surahsProvider;
import 'explore.dart';
import 'video_speech.dart';

/// Supabase istemcisi — başlatılmamışsa null (uygulama backend'siz de çalışır).
final supabaseClientProvider = Provider<SupabaseClient?>((ref) {
  try {
    return Supabase.instance.client;
  } catch (_) {
    return null;
  }
});

/// Supabase erişimini tek yerde toplayan kapı (dağınık try-catch'i ortadan
/// kaldırır). Tüm ekranlar/servisler ham `Supabase.instance` yerine bunu okur.
class SupabaseGateway {
  const SupabaseGateway(this.client);
  final SupabaseClient? client;

  /// Supabase yapılandırılmış ve başlatılmış mı?
  bool get isAvailable => client != null;

  /// Kullanıcı oturumu açık mı?
  bool get isSignedIn => client?.auth.currentUser != null;
}

final supabaseGatewayProvider = Provider<SupabaseGateway>(
  (ref) => SupabaseGateway(ref.watch(supabaseClientProvider)),
);

/// Auth olay akışı — bu akış SADECE bir TETİKLEYİCİDİR, değer kaynağı değildir.
/// `onAuthStateChange` token yenileme ağ hatalarını da olay olarak yayar; bool'u
/// `AsyncValue`'dan türetseydik ilk frame'de `AsyncLoading` (yanlış `false`) ve
/// yenileme hatasında `AsyncError` kullanıcıyı bir anlık "çıkış yapmış"
/// gösterirdi. Supabase yoksa boş akış → provider error state'e düşmez.
///
/// `BehaviorSubject` tabanlı olduğu için geç abone olan son olayı (startup'ta
/// `initialSession`) replay eder; kaçırılan olay penceresi yoktur.
final authChangesProvider = StreamProvider<AuthState>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client?.auth.onAuthStateChange ?? const Stream<AuthState>.empty();
});

/// Oturum açık mı? (backend'e bağlı özellikler bunu kontrol eder)
///
/// Değer HER ZAMAN canlı `currentUser`'dan okunur; [authChangesProvider]
/// yalnızca yeniden hesaplamayı tetiklemek için izlenir. Bu izleme olmadan
/// `Provider<bool>` ilk okumadaki sonucu (çıkışta `false`) süreç boyunca
/// cache'lerdi — `IndexedStack` içindeki sekmeler yeniden kurulmadığı için
/// giriş yapıldığı halde ekranların "Misafir" kalmasının kök nedeni buydu.
final isSignedInProvider = Provider<bool>((ref) {
  ref.watch(authChangesProvider);
  return ref.watch(supabaseGatewayProvider).isSignedIn;
});

/// Oturumdaki kullanıcının kimliği (çıkışta null). Arka plan yükleme kuyruğu
/// bir işin başka hesap adına yayınlanmasını bununla engeller.
final currentUserIdProvider = Provider<String?>((ref) {
  ref.watch(authChangesProvider);
  return ref.watch(supabaseClientProvider)?.auth.currentUser?.id;
});

// ── Modeller ────────────────────────────────────────────────────────────────

class FeedPost {
  const FeedPost({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.reference,
    required this.arabic,
    required this.meal,
    required this.topic,
    required this.likeCount,
    required this.likedByMe,
    this.kind = 'still',
    this.videoUrl,
    this.thumbnailUrl,
    this.templateId,
    this.commentCount = 0,
    this.status = 'approved',
    this.caption = '',
    this.tags = const [],
    this.createdAt,
    this.audioUrl,
    this.userAudioUrl,
    this.square = false,
    this.videoAudio = false,
    this.mealCues = const [],
    this.mealCueStyle = MealCueStyle.standard,
    this.durationSec,
    this.recitation = false,
    this.mealOverlay = false,
    this.cardStyle,
    this.authorAvatarUrl,
    this.authorUsername,
    this.layers = const [],
    this.audioStartSec = 0,
    this.bgFx = LayerFx.none,
  });

  /// Video arka planın efekti (`feed_posts.bg_fx`); göç/kolon yoksa yok.
  final LayerFx bgFx;

  /// Müziğin başlangıç noktası (sn, `feed_posts.audio_start_sec`); göç yoksa 0.
  final double audioStartSec;

  /// Video Edit katmanları (`feed_posts.layers`); kolon/göç yoksa boş.
  final List<StudioLayer> layers;

  /// Yazarın benzersiz kullanıcı adı (`@` olmadan); göç öncesi null.
  final String? authorUsername;

  /// Yazarın profil resmi (`profiles.avatar_url` embed'i); yoksa null →
  /// arayüz baş harfe düşer.
  final String? authorAvatarUrl;

  /// Video Edit alanları (göç 20261119120000). Kolon yoksa null/false.
  final double? durationSec;

  /// Alafasy tilaveti `mealCues` sırasıyla çalınır.
  final bool recitation;

  /// Meal metni oynatıcıda video/kart üzerinde çizilir.
  final bool mealOverlay;
  final CardStyle? cardStyle;

  final String id;
  final String authorId;
  final String authorName;
  final String reference;
  final String arabic;
  final String meal;
  final String topic;
  final int likeCount;
  final bool likedByMe;

  /// Medya türü: 'video' (kullanıcının mp4'ü) | 'still' (stüdyo üretimi PNG).
  /// Reels tek akış olduğu için bu artık sekme değil, yalnız oynatma biçimidir.
  /// (Göç: 20260725130000_reels_kind.sql — eski 'ayah' kayıtları 'still' oldu.)
  final String kind;

  /// Oynatılabilir video URL'i. Render hattı backend'de hazır olunca dolar;
  /// kolon SELECT'te yoksa null kalır (defansif okuma → çökme yok).
  final String? videoUrl;

  /// Önizleme (poster) görseli URL'i — video başlamadan gösterilebilir.
  final String? thumbnailUrl;

  /// Şablon kimliği (kTemplates id) — videosu olmayan reel'de gradyan fallback.
  final String? templateId;

  /// Yorum sayısı — `comment_count` kolonu göç uygulanmadan SELECT'te yoksa 0.
  final int commentCount;

  /// Moderasyon durumu: 'pending' | 'approved' | 'rejected'.
  /// Kolon moderasyon göçüyle gelir; SELECT'te yoksa 'approved' (eski davranış).
  final String status;

  /// Kullanıcının yazdığı açıklama (videodaki metinden bağımsız; yayın
  /// yollarının "Açıklama" alanı). Boşsa oynatıcı `meal`e düşer.
  final String caption;

  /// Keşfet etiketleri (`reel_tags.slug`, 1–3; eski gönderilerde boş).
  final List<String> tags;

  /// Yayın zamanı (Keşfet tazeliği); satırda yoksa null.
  final DateTime? createdAt;

  /// Küratörlü arka plan sesinin URL'i (`feed_audio_tracks` embed'inden).
  /// Kolon/göç yoksa null — istemci göçten bağımsız çalışır.
  final String? audioUrl;

  /// Videodan ayrılan kullanıcı sesi (moderatör dinler); yoksa null.
  final String? userAudioUrl;

  /// Kare (1:1) Video Edit gönderisi; göç yoksa false.
  final bool square;

  /// Arka plan videosunun sesi diğer seslerle birlikte çalar; göç yoksa false.
  final bool videoAudio;

  /// Zaman kodlu meal altyazısı (`meal_cues`) ve çizim stili. Kolon yoksa ya da
  /// bozuksa boş liste / standard — bozuk satır akışı düşürmez.
  final List<MealCue> mealCues;
  final MealCueStyle mealCueStyle;

  /// Oynatılabilir mp4 mü? Değilse 'still' — stüdyo görseli olarak render edilir.
  bool get isVideo => kind == 'video';

  /// Yönetici onayı bekliyor mu? (yalnız yazarına görünür — RLS böyle kısıtlar)
  bool get isPending => status == 'pending';

  factory FeedPost.fromMap(Map<String, dynamic> m, {required String? myId}) {
    final profile = m['profiles'];
    final likes = (m['likes'] as List?) ?? const [];
    return FeedPost(
      id: m['id'] as String,
      authorId: m['author_id'] as String? ?? '',
      authorName:
          (profile is Map ? profile['display_name'] as String? : null) ??
          'Kullanıcı',
      reference: m['reference'] as String? ?? '',
      arabic: m['arabic'] as String? ?? '',
      meal: m['meal'] as String? ?? '',
      topic: m['topic'] as String? ?? '',
      likeCount: m['like_count'] as int? ?? 0,
      likedByMe:
          myId != null && likes.any((l) => (l as Map)['user_id'] == myId),
      kind: m['kind'] as String? ?? 'still',
      // Defansif: bu kolonlar göç uygulanmadan SELECT'te bulunmayabilir → null.
      videoUrl: m['video_url'] as String?,
      thumbnailUrl: m['thumbnail_url'] as String? ?? m['media_url'] as String?,
      templateId: m['template_id'] as String?,
      commentCount: m['comment_count'] as int? ?? 0,
      status: m['status'] as String? ?? 'approved',
      caption: m['caption'] as String? ?? '',
      tags: [for (final t in (m['tags'] as List?) ?? const []) t as String],
      createdAt: DateTime.tryParse(m['created_at'] as String? ?? ''),
      // `feed_audio_tracks(url, title)` embed'i; göç uygulanmamışsa yok.
      // Küratörlü parça yoksa videodan ayrılan kullanıcı sesi çalar.
      audioUrl:
          (m['feed_audio_tracks'] as Map?)?['url'] as String? ??
          m['user_audio_url'] as String?,
      userAudioUrl: m['user_audio_url'] as String?,
      square: m['square'] == true,
      videoAudio: m['video_audio'] == true,
      mealCues: MealCue.listFromJson(m['meal_cues']),
      mealCueStyle: MealCueStyle.fromDb(
        m['meal_cue_style'] is String ? m['meal_cue_style'] as String : null,
      ),
      durationSec: (m['duration_sec'] as num?)?.toDouble(),
      recitation: m['recitation'] == 'alafasy',
      mealOverlay: m['meal_overlay'] == true,
      cardStyle: CardStyle.fromJson(m['card_style']),
      authorAvatarUrl: profile is Map ? profile['avatar_url'] as String? : null,
      authorUsername: profile is Map ? profile['username'] as String? : null,
      layers: StudioLayer.listFromJson(m['layers']),
      audioStartSec: (m['audio_start_sec'] as num?)?.toDouble() ?? 0,
      bgFx: LayerFx.fromJson(m['bg_fx']) ?? LayerFx.none,
    );
  }
}

/// Bir gönderi/reel yorumu.
class Comment {
  const Comment({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.body,
    required this.createdAt,
    this.authorUsername,
  });

  final String id;
  final String authorId;
  final String authorName;

  /// Benzersiz kullanıcı adı (`@` olmadan); göç öncesi null.
  final String? authorUsername;
  final String body;
  final DateTime createdAt;

  factory Comment.fromMap(Map<String, dynamic> m) {
    final profile = m['profiles'];
    return Comment(
      id: m['id'] as String,
      authorId: m['user_id'] as String? ?? '',
      authorName:
          (profile is Map ? profile['display_name'] as String? : null) ??
          'Kullanıcı',
      authorUsername: profile is Map ? profile['username'] as String? : null,
      body: m['body'] as String? ?? '',
      createdAt:
          DateTime.tryParse(m['created_at'] as String? ?? '') ?? DateTime.now(),
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.senderId,
    required this.body,
    required this.createdAt,
  });
  final String id;
  final String senderId;
  final String body;
  final DateTime createdAt;

  factory ChatMessage.fromMap(Map<String, dynamic> m) => ChatMessage(
    id: m['id'] as String,
    senderId: m['sender_id'] as String? ?? '',
    body: m['body'] as String? ?? '',
    createdAt:
        DateTime.tryParse(m['created_at'] as String? ?? '') ?? DateTime.now(),
  );
}

// ── Profil ──────────────────────────────────────────────────────────────────

/// Reels oynatıcısının ihtiyaç duyduğu `feed_posts` seçimi (yazar, beğeni, ses).
const kFeedPostSelect =
    '*, profiles!feed_posts_author_id_fkey(display_name, username, avatar_url), '
    'likes(user_id), feed_audio_tracks(url, title)';

class ProfileRepository {
  ProfileRepository(this._client);
  final SupabaseClient? _client;

  Future<Map<String, dynamic>?> myProfile() async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return null;
    return await c.from('profiles').select().eq('id', uid).maybeSingle();
  }

  Future<bool> isPro() async =>
      (await myProfile())?['is_pro'] as bool? ?? false;

  Future<void> updateDisplayName(String name) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return;
    await c.from('profiles').update({'display_name': name}).eq('id', uid);
  }

  /// Kullanıcı adı kuralı — DB'deki `profiles_username_format` ile AYNI.
  static final usernamePattern = RegExp(r'^[a-z0-9_.]{3,20}$');

  /// Kullanıcı adını değiştirir. Biçim/benzersizlik DB'de zorlanır; burada
  /// kullanıcıya anlamlı Türkçe hata verilsin diye önce yerelde denetlenir.
  Future<void> updateUsername(String raw) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) {
      throw StateError('Kullanıcı adı için giriş yapmanız gerekiyor.');
    }
    final name = raw.trim().toLowerCase().replaceFirst(RegExp('^@'), '');
    if (!usernamePattern.hasMatch(name)) {
      throw StateError(
        'Kullanıcı adı 3–20 karakter olmalı; yalnız küçük harf (a-z), '
        'rakam, alt çizgi ve nokta kullanılabilir.',
      );
    }
    try {
      await c.from('profiles').update({'username': name}).eq('id', uid);
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        throw StateError('Bu kullanıcı adı alınmış. Başka bir ad deneyin.');
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> getUserProfile(String userId) async {
    final c = _client;
    if (c == null) return null;
    try {
      return await c
          .from('profiles')
          .select('id, display_name, username, avatar_url')
          .eq('id', userId)
          .maybeSingle();
    } catch (_) {
      return null;
    }
  }

  Future<int> getFollowerCount(String userId) async {
    final c = _client;
    if (c == null) return 0;
    try {
      final res = await c
          .from('follows')
          .select('follower_id')
          .eq('following_id', userId);
      return (res as List).length;
    } catch (_) {
      return 0;
    }
  }

  Future<int> getFollowingCount(String userId) async {
    final c = _client;
    if (c == null) return 0;
    try {
      final res = await c
          .from('follows')
          .select('following_id')
          .eq('follower_id', userId);
      return (res as List).length;
    } catch (_) {
      return 0;
    }
  }

  /// Takipçiler (`followers: true`) ya da takip edilenler — profil satırları
  /// (id, display_name, avatar_url). İki sorgu: `follows`'un profiles'a İKİ
  /// FK'si olduğundan embed adı belirsiz kalırdı. Hata yukarı atılır: boş
  /// liste ile "yüklenemedi" ayrı gösterilir.
  Future<List<Map<String, dynamic>>> getFollowList(
    String userId, {
    required bool followers,
  }) async {
    final c = _client;
    if (c == null) return const [];
    final key = followers ? 'follower_id' : 'following_id';
    final rows = await c
        .from('follows')
        .select(key)
        .eq(followers ? 'following_id' : 'follower_id', userId)
        .order('created_at', ascending: false)
        // ponytail: ilk 200 hesap; `inFilter` id'leri URL'e yazar, binlerce
        // id istek sınırını aşar. Gerekirse sayfalama eklenir.
        .limit(200);
    final ids = [for (final r in rows) r[key] as String];
    if (ids.isEmpty) return const [];
    final profiles = await c
        .from('profiles')
        .select('id, display_name, username, avatar_url')
        .inFilter('id', ids);
    // Takip sırasını koru (en yeni önce).
    final byId = {for (final p in profiles) p['id'] as String: p};
    return [for (final id in ids) ?byId[id]];
  }

  /// Profil resmini `avatars/<uid>/avatar_<ms>.<ext>`'e yükleyip MODERASYON
  /// kuyruğuna (`avatar_submissions`) gönderir. `profiles.avatar_url`'i
  /// yalnız yönetici onayı (`moderate_avatar` RPC) yazar — kullanıcının o
  /// kolona yazma yetkisi yok (göç 20261120120000). Zaman damgası CDN
  /// önbelleğini kırar.
  Future<void> updateAvatar(Uint8List bytes, {required String ext}) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) {
      throw StateError('Profil resmi için giriş yapmanız gerekiyor.');
    }
    final e = ext.toLowerCase() == 'png' ? 'png' : 'jpg';
    final path = '$uid/avatar_${DateTime.now().millisecondsSinceEpoch}.$e';
    final bucket = c.storage.from('avatars');
    await bucket.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(
        contentType: e == 'png' ? 'image/png' : 'image/jpeg',
      ),
    );
    await c.from('avatar_submissions').upsert({
      'user_id': uid,
      'url': bucket.getPublicUrl(path),
    });
  }

  /// Kullanıcının onay bekleyen profil resmi (yalnız kendisi görür); yoksa null.
  Future<String?> myPendingAvatar() async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return null;
    final row = await c
        .from('avatar_submissions')
        .select('url')
        .eq('user_id', uid)
        .maybeSingle();
    return row?['url'] as String?;
  }

  /// Yönetici kuyruğu: bekleyen profil resimleri, en uzun bekleyen önce.
  /// Satır: user_id, url, created_at, profiles(display_name). RLS yönetici
  /// olmayana yalnız kendi satırını döndürür.
  Future<List<Map<String, dynamic>>> fetchPendingAvatars() async {
    final c = _client;
    if (c == null) return const [];
    final rows = await c
        .from('avatar_submissions')
        .select('user_id, url, created_at, profiles(display_name)')
        .order('created_at', ascending: true)
        .limit(50);
    return [for (final r in rows) r];
  }

  /// Yönetici kararı: onay → `profiles.avatar_url`; red → yalnız kuyruktan
  /// silinir. Yetki kontrolü RPC'de (`moderate_avatar`); hata yukarı atılır.
  /// [url] yöneticinin ekranda gördüğü adres: kullanıcı arada yeni resim
  /// gönderdiyse RPC kararı reddeder (görülmemiş resim onaylanmaz).
  Future<void> moderateAvatar(
    String userId, {
    required String url,
    required bool approve,
  }) async {
    final c = _client;
    if (c == null) throw StateError('Bağlantı yok.');
    try {
      await c.rpc(
        'moderate_avatar',
        params: {'target': userId, 'expected_url': url, 'approve': approve},
      );
    } on PostgrestException catch (e) {
      // RPC'nin Türkçe mesajı kullanıcıya olduğu gibi gösterilsin.
      throw StateError(e.message);
    }
  }

  Future<bool> isFollowing(String followerId, String followingId) async {
    final c = _client;
    if (c == null) return false;
    try {
      final res = await c
          .from('follows')
          .select('follower_id')
          .eq('follower_id', followerId)
          .eq('following_id', followingId)
          .maybeSingle();
      return res != null;
    } catch (_) {
      return false;
    }
  }

  Future<void> follow(String followingId) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return;
    try {
      await c.from('follows').insert({
        'follower_id': uid,
        'following_id': followingId,
      });
    } catch (_) {}
  }

  Future<void> unfollow(String followingId) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return;
    try {
      await c
          .from('follows')
          .delete()
          .eq('follower_id', uid)
          .eq('following_id', followingId);
    } catch (_) {}
  }

  /// Profil ızgarasındaki gönderiler — en yeni önce.
  ///
  /// `select('*')` + [FeedPost.fromMap]: `thumbnail_url` kolonu HİÇ yazılmıyor
  /// ([SupabaseSocialRepository.createPost] payload'ı yalnız `media_url` /
  /// `video_url` yazar), poster URL'i `media_url`'de duruyor. Fallback'i burada
  /// tekrarlamak yerine [FeedPost.fromMap]'ten geçiyoruz — Reels tarafı da aynı
  /// fonksiyondan besleniyor, düzeltme tek yerde kalıyor.
  ///
  /// Hata YUTULMAZ (moderasyon dörtlüsüyle aynı sözleşme): RLS reddi veya ağ
  /// hatası "Henüz gönderi yok" diye görünmemeli — çağıran ekran hatayı
  /// ayırt edip "Tekrar dene" gösterebilmeli.
  Future<List<FeedPost>> getUserPosts(String userId) async {
    final c = _client;
    if (c == null) return const [];
    final myId = c.auth.currentUser?.id;
    // Akışla aynı embed'ler: ızgaradan açılan Reels oynatıcısı yazar, beğeni
    // ve küratörlü sesi doğru göstersin.
    var q = c
        .from('feed_posts')
        .select(kFeedPostSelect)
        .eq('author_id', userId);
    // Başkasının gizlenmiş gönderisi gösterilmez; kendi bekleyenler rozetle kalır.
    if (userId != myId) q = q.eq('is_hidden', false);
    final rows = await q.order('created_at', ascending: false).limit(30);
    return (rows as List)
        .map((r) => FeedPost.fromMap(r as Map<String, dynamic>, myId: myId))
        .toList(growable: false);
  }

  /// Verilen id'lerin gönderileri, [ids] sırasıyla (kaydedilen reelsler).
  /// Silinmiş/gizlenmiş gönderiler sessizce düşer. Hata YUTULMAZ.
  Future<List<FeedPost>> getPostsByIds(List<String> ids) async {
    final c = _client;
    if (c == null || ids.isEmpty) return const [];
    final myId = c.auth.currentUser?.id;
    final rows = await c
        .from('feed_posts')
        .select(kFeedPostSelect)
        .inFilter('id', ids)
        .eq('is_hidden', false);
    final byId = {
      for (final r in rows as List)
        (r as Map<String, dynamic>)['id'] as String: FeedPost.fromMap(
          r,
          myId: myId,
        ),
    };
    return [
      for (final id in ids)
        if (byId[id] != null) byId[id]!,
    ];
  }
}

// ── Sosyal (akış + beğeni + takip) ──────────────────────────────────────────

/// Sosyal akış sözleşmesi — test edilebilirlik seam'i (fake enjekte edilebilir).
abstract interface class ISocialRepository {
  bool get available;

  /// Tek akış: Reels. 'video' de 'still' de aynı listede döner — `kind` artık
  /// sekme değil oynatma biçimi olduğu için tür filtresi YOK.
  ///
  /// Durum filtresi de YOK: RLS zaten başkalarının 'pending' içeriğini kapatır;
  /// kullanıcının KENDİ bekleyen gönderisi bilerek akışta kalır ("inceleniyor"
  /// rozetiyle) — aksi hâlde paylaştığı içerik kaybolmuş sanılırdı.
  /// Ayrımı ekran [FeedPost.isPending] üzerinden yapar.
  Future<List<FeedPost>> fetchReels();

  /// Gönderi medyasını `post-media` bucket'ına yükler ve genel URL'ini döner.
  ///
  /// İKİ yayın yolu da (CreatePostSheet + StudioScreen) buradan geçer: yükleme
  /// mantığı ekranlarda kopyalanırsa boyut kapısı/yol şeması/içerik tipi
  /// zamanla ayrışır. [isVideo] yalnız uzantı + content-type seçer; `kind`
  /// kararını çağıran verir.
  ///
  /// Hata YUTMAZ — çağıran kullanıcıya mesaj gösterebilsin diye [StateError]
  /// veya depolama istisnası yayılır.
  ///
  /// [onProgress] gönderilen bayt oranını (0..1) bildirir — arka plan yükleme
  /// bandı (`reel_upload_queue.dart`) için.
  ///
  /// [audioExt] (`mp3` / `m4a` / `aac`): kullanıcının yüklediği ses dosyası —
  /// kendi uzantısı ve türüyle saklanır (iOS oynatıcısı uzantıya bakar).
  Future<String> uploadPostMedia(
    Uint8List bytes, {
    required bool isVideo,
    void Function(double)? onProgress,
    String? audioExt,
  });

  Future<void> createPost({
    required String reference,
    required String arabic,
    required String meal,
    String topic,
    String caption,
    List<String> tags,
    String kind,
    String? mediaUrl,
    String? videoUrl,
    String? templateId,
    String? audioTrackId,
    List<MealCue>? mealCues,
    MealCueStyle? mealCueStyle,
    StudioReelExtras? studio,
  });
  Future<void> toggleLike(String postId, bool currentlyLiked);
  Future<void> follow(String userId);

  /// Bir gönderinin yorumları (eski→yeni). Tablo yoksa boş liste (graceful).
  Future<List<Comment>> fetchComments(String postId);

  /// Yorum ekle. Tablo yoksa/oturum yoksa sessizce no-op (graceful).
  Future<void> addComment(String postId, String body);

  /// Kullanıcının KENDİ gönderisini siler (RLS: `feed_delete_own`).
  /// Hata YUTMAZ — başkasının içeriğinde RLS reddi çağırana yayılır.
  Future<void> deletePost(String postId);

  /// Yorum siler. Yetki kararı sunucudadır: kendi yorumu için
  /// `comments_delete_own`, yöneticinin BAŞKASININ yorumu için
  /// `comments_delete_admin` (App Store Guideline 1.2 — şikâyet edilen yoruma
  /// aksiyon alınabilmeli). Hata YUTMAZ: yetkisiz/bulunamayan silme çağırana
  /// gösterilebilir bir [StateError] olarak yayılır.
  Future<void> deleteComment(String commentId);

  Future<Set<String>> fetchBlockedUserIds();
  Future<void> reportPost(String postId);
  Future<void> reportComment(String commentId);
  Future<void> blockUser(String userId);
  Future<void> unblockUser(String userId);

  // ── Moderasyon (yönetici) ─────────────────────────────────────────────────
  // Bu dörtlü hata YUTMAZ: RLS/trigger reddi veya ağ hatası çağırana yayılır ki
  // ekran anlamlı bir mesaj gösterebilsin (bkz. `_report` kalıbı).

  /// Onay bekleyen gönderiler — en eski önce (kuyruk mantığı).
  /// Yalnız yönetici satır görür; yetkisiz çağrıda liste boş döner.
  Future<List<FeedPost>> fetchPendingPosts();

  /// Gönderinin moderasyon durumunu değiştirir ('approved' | 'rejected' |
  /// 'pending'). Yönetici olmayan çağrıda sunucu tetikleyicisi reddeder.
  Future<void> setPostStatus(String postId, String status);

  /// Şikâyet kuyruğu — raporlanan gönderi/yorum ve şikâyetçi adıyla birlikte.
  Future<List<Map<String, dynamic>>> fetchReports();

  /// Kullanıcının engellediği kişiler — görüntülenebilir ad/avatarla birlikte.
  /// (`fetchBlockedUserIds` yalnız filtreleme için id döner.)
  Future<List<Map<String, dynamic>>> fetchBlockedUsers();
}

/// Sunucudan gelen akışın son güvenlik kapısı. RLS görünürlüğünden bağımsız
/// olarak kullanıcının engellediği yazarlar istemcide gösterilmez.
List<FeedPost> filterBlockedFeedPosts(
  Iterable<FeedPost> posts,
  Set<String> blockedUserIds,
) => posts
    .where((post) => !blockedUserIds.contains(post.authorId))
    .toList(growable: false);

/// `feed_posts` insert gövdesi. `kind` kolonu init göçünde garanti var;
/// video_url/thumbnail_url/template_id/audio_track_id/meal_cues kolonları ek
/// göçle gelir: göç uygulanmamışsa insert'e EKLEME (yoksa "column does not
/// exist" ile patlar) — yalnız dolu olduklarında ekle.
@visibleForTesting
Map<String, dynamic> buildFeedPostPayload({
  required String uid,
  required String kind,
  required String reference,
  required String arabic,
  required String meal,
  String topic = '',
  String caption = '',
  List<String> tags = const [],
  String? mediaUrl,
  String? videoUrl,
  String? templateId,
  String? audioTrackId,
  List<MealCue>? mealCues,
  MealCueStyle? mealCueStyle,
  StudioReelExtras? studio,
}) {
  final payload = <String, dynamic>{
    'author_id': uid,
    'kind': kind,
    'reference': reference,
    'arabic': arabic,
    'meal': meal,
    'topic': topic,
    'caption': caption,
  };
  // Göç 20261121150000 öncesi kolon yok → yalnız doluysa yaz.
  if (tags.isNotEmpty) payload['tags'] = tags;
  if (mediaUrl != null) payload['media_url'] = mediaUrl;
  if (videoUrl != null) payload['video_url'] = videoUrl;
  if (templateId != null) payload['template_id'] = templateId;
  if (audioTrackId != null) payload['audio_track_id'] = audioTrackId;
  if (mealCues != null && mealCues.isNotEmpty) {
    payload['meal_cues'] = [for (final c in mealCues) c.toJson()];
    payload['meal_cue_style'] = (mealCueStyle ?? MealCueStyle.standard).db;
  }
  if (studio != null) {
    payload['duration_sec'] = (studio.durationSec * 10).round() / 10;
    final hasCues = payload.containsKey('meal_cues');
    if (studio.recitation && hasCues) payload['recitation'] = 'alafasy';
    payload['meal_overlay'] = studio.mealOverlay && hasCues;
    if (studio.cardStyle != null) {
      payload['card_style'] = studio.cardStyle!.toJson();
    }
    if (studio.layers.isNotEmpty) {
      payload['layers'] = StudioLayer.listToJson(studio.layers);
    }
    if (audioTrackId != null && studio.audioStartSec > 0) {
      payload['audio_start_sec'] = (studio.audioStartSec * 10).round() / 10;
    }
    if (studio.userAudioUrl != null && audioTrackId == null) {
      payload['user_audio_url'] = studio.userAudioUrl;
    }
    if (kind == 'video' && !studio.bgFx.isNone) {
      payload['bg_fx'] = studio.bgFx.toJson();
    }
    // Göç 20261129120000 öncesi kolon yok → yalnız true ise yaz.
    if (studio.square) payload['square'] = true;
    if (kind == 'video' && studio.videoAudio) payload['video_audio'] = true;
  }
  return payload;
}

/// App Store inceleme demo hesabı: yönetici olsa da gönderisi kuyruğa girer —
/// Apple'a "her içerik onaydan geçer" beyan edildi (Guideline 1.2), inceleyici
/// bunu bu hesapla doğruluyor.
const String kReviewDemoEmail = 'test@gmail.com';

/// Yönetici kendi gönderisini doğrudan yayınlar (kuyruk yok). Sunucuda
/// `feed_posts_moderation_guard` zaten yalnız yöneticide istemcinin
/// gönderdiği `status`u korur; yönetici olmayanın 'approved'ı 'pending'e
/// çevrilir — bu yüzden istemci kararı güvenlik sınırı DEĞİL, yalnız kolaylık.
bool canPublishDirectly({required bool isAdmin, String? email}) =>
    isAdmin && email?.toLowerCase() != kReviewDemoEmail;

/// Oturumdaki hesap gönderiyi doğrudan mı yayınlar? (Mesaj seçimi için;
/// asıl karar `createPost` anında sunucudan yeniden okunur.)
final publishesDirectlyProvider = FutureProvider<bool>((ref) async {
  ref.watch(isSignedInProvider);
  final c = ref.watch(supabaseGatewayProvider).client;
  final u = c?.auth.currentUser;
  if (c == null || u == null) return false;
  try {
    final me = await c
        .from('profiles')
        .select('is_admin')
        .eq('id', u.id)
        .maybeSingle();
    return canPublishDirectly(isAdmin: me?['is_admin'] == true, email: u.email);
  } catch (_) {
    return false;
  }
});

/// Yayın sonrası bilgi metni.
String publishedMessageFor(bool direct) => direct
    ? "Yayınlandı — Reels'te görünüyor."
    : "İçeriğin incelemeye alındı. Onaylandığında Reels'te yayınlanacak.";

/// Yükleme gövdesi: 64 KB'lık GÖRÜNÜMLER (kopya yok) — dio her parçada
/// `onSendProgress` bildirir; 20 MB'lık video bellekte ikinci kez kopyalanmaz.
Stream<Uint8List> uploadChunks(Uint8List bytes) async* {
  const chunk = 64 * 1024;
  for (var i = 0; i < bytes.length; i += chunk) {
    yield Uint8List.sublistView(
      bytes,
      i,
      i + chunk > bytes.length ? bytes.length : i + chunk,
    );
  }
}

/// Depolama yüklemesi hatası → kullanıcı mesajı. 4xx'te bağlantıyı suçlamaz
/// ("Tekrar dene" aynı hatayı tekrarlar, kullanıcı yanlış yöne gitmesin).
String uploadFailureMessage(dio.DioException e) {
  switch (e.type) {
    case dio.DioExceptionType.connectionError:
    case dio.DioExceptionType.connectionTimeout:
    case dio.DioExceptionType.sendTimeout:
    case dio.DioExceptionType.receiveTimeout:
      return 'Bağlantı kurulamadı. İnternetini kontrol edip tekrar dene.';
    default:
  }
  final code = e.response?.statusCode;
  return switch (code) {
    401 ||
    403 => 'Yükleme izni reddedildi. Çıkış yapıp yeniden giriş yapmayı dene.',
    413 => 'Dosya sunucu için çok büyük.',
    null => 'Yükleme tamamlanamadı. Tekrar dene.',
    _ => 'Yükleme tamamlanamadı (sunucu hatası $code). Tekrar dene.',
  };
}

class SocialRepository implements ISocialRepository {
  SocialRepository(this._client);
  final SupabaseClient? _client;
  // Zaman aşımları: ölü soket bir yüklemeyi (ve arkasındaki kuyruğu) sonsuza
  // dek bekletmesin. Gönderim süresi dosya boyuna bağlı → yalnız bağlanma ve
  // gövde bittikten sonraki yanıt için sınır.
  final _dio = dio.Dio(
    dio.BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 60),
    ),
  );

  @override
  bool get available => _client != null && _client.auth.currentUser != null;

  @override
  Future<List<FeedPost>> fetchReels() async {
    final c = _client;
    if (c == null) return const [];
    final myId = c.auth.currentUser?.id;
    // Keşfet: en yeni [ExploreConfig.candidates] aday çekilir, kullanıcının
    // etiket ilgisine göre sıralanır (lib/data/explore.dart).
    final config = await fetchExploreConfig(c);
    final rows = await c
        .from('feed_posts')
        .select(kFeedPostSelect)
        .eq('is_hidden', false)
        .order('created_at', ascending: false)
        .limit(config.candidates);
    final posts = (rows as List)
        .map((r) => FeedPost.fromMap(r as Map<String, dynamic>, myId: myId))
        .toList();
    final visible = filterBlockedFeedPosts(posts, await fetchBlockedUserIds());
    if (myId == null) return visible;
    return rankForMe(c, visible, config);
  }

  static const _postMediaBucket = 'post-media';
  static final _rand = Random();

  @override
  Future<String> uploadPostMedia(
    Uint8List bytes, {
    required bool isVideo,
    void Function(double)? onProgress,
    String? audioExt,
  }) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    final token = c?.auth.currentSession?.accessToken;
    if (c == null || uid == null || token == null) {
      throw StateError('Yüklemek için giriş yapmanız gerekiyor.');
    }
    // Boyut kapısı: seçim ekranındaki kontrolün son savunması. Yükleme
    // yolları çoğaldıkça (video seçimi, stüdyo PNG'si) kural TEK yerde
    // dursun — yoksa yeni bir çağıran sınırı sessizce atlar.
    if (bytes.lengthInBytes > kAyahVideoMaxBytes) {
      throw StateError('Dosya çok büyük (en fazla 20 MB).');
    }
    final (ext, mime) = switch (audioExt) {
      'mp3' => ('mp3', 'audio/mpeg'),
      'm4a' => ('m4a', 'audio/mp4'),
      'aac' => ('aac', 'audio/aac'),
      _ => isVideo ? ('mp4', 'video/mp4') : ('png', 'image/png'),
    };
    // Yol '<uid>/...' olmalı: bucket RLS'i sahiplik için bunu şart koşar.
    // Rastgele son ek: aynı milisaniyede başlayan iki yükleme (x-upsert:false)
    // 409 ile çakışmasın.
    final path =
        '$uid/${DateTime.now().millisecondsSinceEpoch}-'
        '${_rand.nextInt(1 << 32).toRadixString(36)}.$ext';
    // storage_client'ın uploadBinary'si ilerleme bildirmiyor → aynı uç noktaya
    // (`POST /object/<bucket>/<path>`, aynı RLS) dio ile ham gövde gönderilir.
    // Token her istekte taze okunur: uzun yüklemede oturum yenilenmiş olabilir.
    try {
      await _dio.post<void>(
        '${c.storage.url}/object/$_postMediaBucket/$path',
        data: uploadChunks(bytes),
        options: dio.Options(
          headers: {
            // Büyük/küçük harf farkıyla çift başlık olmasın.
            for (final h in c.storage.headers.entries)
              if (h.key.toLowerCase() != 'content-type' &&
                  h.key.toLowerCase() != 'authorization')
                h.key: h.value,
            'Authorization': 'Bearer $token',
            dio.Headers.contentTypeHeader: mime,
            dio.Headers.contentLengthHeader: bytes.length,
            'cache-control': 'max-age=3600',
            'x-upsert': 'false',
          },
        ),
        onSendProgress: onProgress == null || bytes.isEmpty
            ? null
            : (sent, _) => onProgress(sent / bytes.length),
      );
    } on dio.DioException catch (e) {
      throw StateError(uploadFailureMessage(e));
    }
    return c.storage.from(_postMediaBucket).getPublicUrl(path);
  }

  @override
  Future<void> createPost({
    required String reference,
    required String arabic,
    required String meal,
    String topic = '',
    String caption = '',
    List<String> tags = const [],
    String kind = 'still',
    String? mediaUrl,
    String? videoUrl,
    String? templateId,
    String? audioTrackId,
    List<MealCue>? mealCues,
    MealCueStyle? mealCueStyle,
    StudioReelExtras? studio,
  }) async {
    // Sunucudaki feed_posts_kind_check'in istemci karşılığı. Sessizce
    // düzeltmiyoruz: geçersiz değer çağıranın hatasıdır, 23514'ü beklemeden
    // burada patlasın.
    if (kind != 'video' && kind != 'still') {
      throw ArgumentError.value(kind, 'kind', "'video' veya 'still' olmalı");
    }
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return;
    final payload = buildFeedPostPayload(
      uid: uid,
      kind: kind,
      reference: reference,
      arabic: arabic,
      meal: meal,
      topic: topic,
      caption: caption,
      tags: tags,
      mediaUrl: mediaUrl,
      videoUrl: videoUrl,
      templateId: templateId,
      audioTrackId: audioTrackId,
      mealCues: mealCues,
      mealCueStyle: mealCueStyle,
      studio: studio,
    );
    final me = await c
        .from('profiles')
        .select('is_admin')
        .eq('id', uid)
        .maybeSingle();
    final direct = canPublishDirectly(
      isAdmin: me?['is_admin'] == true,
      email: c.auth.currentUser?.email,
    );
    if (direct) payload['status'] = 'approved';
    try {
      await c.from('feed_posts').insert(payload);
    } on PostgrestException catch (e) {
      // Göç 20261119120000 üretimde yoksa: yeni kolon bilinmiyor (PGRST204)
      // ya da eski meal_cues CHECK'i still kartı reddediyor (23514). Video
      // Edit alanları olmadan bir kez daha dene — gönderi kaybolmasın.
      if (studio == null || (e.code != 'PGRST204' && e.code != '23514')) {
        rethrow;
      }
      // Katmanlı / kırpılmış müzikli gönderide yedek YOK: o alanlar olmadan
      // yeniden denemek, kullanıcının kurduğundan FARKLI bir gönderi yayınlardı.
      if (studio.layers.isNotEmpty ||
          payload.containsKey('audio_start_sec') ||
          payload.containsKey('user_audio_url') ||
          payload.containsKey('bg_fx') ||
          payload.containsKey('square') ||
          payload.containsKey('video_audio')) {
        throw StateError(
          'Düzenlemeler kaydedilemedi. Uygulamayı güncelleyip tekrar dene.',
        );
      }
      debugPrint(
        'createPost: Video Edit alanları reddedildi (${e.code}), '
        'eski biçimle yeniden deneniyor',
      );
      await c
          .from('feed_posts')
          .insert(
            buildFeedPostPayload(
              uid: uid,
              kind: kind,
              reference: reference,
              arabic: arabic,
              meal: meal,
              topic: topic,
              caption: caption,
              tags: tags,
              mediaUrl: mediaUrl,
              videoUrl: videoUrl,
              templateId: templateId,
              audioTrackId: audioTrackId,
              mealCues: kind == 'video' ? mealCues : null,
              mealCueStyle: mealCueStyle,
            )..addAll({if (direct) 'status': 'approved'}),
          );
    }
  }

  @override
  Future<void> toggleLike(String postId, bool currentlyLiked) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return;
    if (currentlyLiked) {
      // delete idempotent: zaten silinmişse no-op.
      await c.from('likes').delete().match({'post_id': postId, 'user_id': uid});
    } else {
      // upsert: çift dokunmada aynı (post_id,user_id) yeniden eklenince
      // unique-violation çökmez — mevcut satıra düşer (idempotent).
      await c.from('likes').upsert({
        'post_id': postId,
        'user_id': uid,
      }, onConflict: 'post_id,user_id');
    }
  }

  @override
  Future<void> follow(String userId) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null || uid == userId) return;
    await c.from('follows').insert({
      'follower_id': uid,
      'following_id': userId,
    });
  }

  @override
  Future<List<Comment>> fetchComments(String postId) async {
    final c = _client;
    if (c == null) return const [];
    try {
      final rows = await c
          .from('comments')
          .select('*, profiles!comments_user_id_fkey(display_name, username)')
          .eq('post_id', postId)
          .order('created_at', ascending: true)
          .limit(200);
      final blocked = await fetchBlockedUserIds();
      return (rows as List)
          .map((r) => Comment.fromMap(r as Map<String, dynamic>))
          .where((comment) => !blocked.contains(comment.authorId))
          .toList();
    } catch (_) {
      // Tablo henüz deploy edilmemiş → graceful (follows kalıbı).
      return const [];
    }
  }

  @override
  Future<void> addComment(String postId, String body) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    final text = body.trim();
    if (c == null || uid == null || text.isEmpty) return;
    try {
      await c.from('comments').insert({
        'post_id': postId,
        'user_id': uid,
        'body': text,
      });
    } catch (_) {
      // Tablo yoksa sessizce yut (graceful degradation).
    }
  }

  @override
  Future<void> deletePost(String postId) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) {
      throw StateError('Silmek için giriş yapmanız gerekiyor.');
    }
    // `author_id` eşleşmesi RLS'in istemci karşılığı: yanlış id ile çağrıldığında
    // sessizce 0 satır silmek yerine sunucu politikası devrede kalsın diye
    // filtreyi biz de koyuyoruz (savunma derinliği).
    await c.from('feed_posts').delete().match({'id': postId, 'author_id': uid});
  }

  @override
  Future<void> deleteComment(String commentId) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) {
      throw StateError('Silmek için giriş yapmanız gerekiyor.');
    }
    // `user_id` filtresi BİLEREK yok: yetkiyi RLS verir (`comments_delete_own`
    // VEYA `comments_delete_admin`). İstemci filtresi yöneticinin şikâyet
    // edilen yorumu kaldırmasını engellerdi.
    // `select()` ile silinen satırı geri istiyoruz: RLS reddi hata değil "0
    // satır"dır — dönüş boşsa sessiz başarı yerine dürüst hata fırlatırız.
    final deleted = await c
        .from('comments')
        .delete()
        .eq('id', commentId)
        .select('id');
    if (deleted.isEmpty) {
      throw StateError(
        'Yorum silinemedi: yalnızca kendi yorumunuzu, yönetici olarak da '
        'başkasının yorumunu silebilirsiniz.',
      );
    }
  }

  @override
  Future<Set<String>> fetchBlockedUserIds() async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return const {};
    try {
      final rows = await c
          .from('user_blocks')
          .select('blocked_id')
          .eq('blocker_id', uid);
      return (rows as List)
          .map((row) => (row as Map<String, dynamic>)['blocked_id'] as String)
          .toSet();
    } catch (_) {
      // Migration deploy edilene kadar akış çalışmaya devam eder.
      return const {};
    }
  }

  @override
  Future<void> reportPost(String postId) => _report('post_id', postId);

  @override
  Future<void> reportComment(String commentId) =>
      _report('comment_id', commentId);

  Future<void> _report(String targetColumn, String targetId) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) {
      throw StateError('Rapor göndermek için giriş yapmanız gerekiyor.');
    }
    await c.from('reports').insert({
      'reporter_id': uid,
      targetColumn: targetId,
      'reason': 'Topluluk kurallarına aykırı içerik',
    });
  }

  @override
  Future<void> blockUser(String userId) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) {
      throw StateError('Kullanıcı engellemek için giriş yapmanız gerekiyor.');
    }
    if (uid == userId) throw ArgumentError('Kendinizi engelleyemezsiniz.');
    await c.from('user_blocks').upsert({
      'blocker_id': uid,
      'blocked_id': userId,
    }, onConflict: 'blocker_id,blocked_id');
  }

  @override
  Future<void> unblockUser(String userId) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) {
      // Artık kullanıcı eylemi (engellenenler listesindeki "Engeli kaldır") →
      // sessiz no-op yerine dürüst hata; ekran mesaj gösterebilsin.
      throw StateError('Engeli kaldırmak için giriş yapmanız gerekiyor.');
    }
    await c.from('user_blocks').delete().match({
      'blocker_id': uid,
      'blocked_id': userId,
    });
  }

  // ── Moderasyon ─────────────────────────────────────────────────────────────

  @override
  Future<List<FeedPost>> fetchPendingPosts() async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) {
      throw StateError('Moderasyon kuyruğu için giriş yapmanız gerekiyor.');
    }
    final rows = await c
        .from('feed_posts')
        .select(
          '*, profiles!feed_posts_author_id_fkey(display_name, username), likes(user_id)',
        )
        .eq('status', 'pending')
        // Kuyruk: en uzun bekleyen önce.
        .order('created_at', ascending: true)
        .limit(50);
    return (rows as List)
        .map((r) => FeedPost.fromMap(r as Map<String, dynamic>, myId: uid))
        .toList(growable: false);
  }

  @override
  Future<void> setPostStatus(String postId, String status) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) {
      throw StateError('Bu işlem için giriş yapmanız gerekiyor.');
    }
    if (status != 'approved' && status != 'rejected' && status != 'pending') {
      throw ArgumentError('Geçersiz içerik durumu: $status');
    }
    try {
      await c.from('feed_posts').update({'status': status}).eq('id', postId);
    } on PostgrestException catch (e) {
      // feed_posts_moderation_guard tetikleyicisi 42501 (→ HTTP 403) atar.
      // Yutmuyoruz; yalnız kullanıcıya gösterilebilir Türkçeye çeviriyoruz.
      if (e.code == '42501') {
        throw StateError('İçerik durumunu yalnızca yönetici değiştirebilir.');
      }
      rethrow;
    }
  }

  @override
  Future<List<Map<String, dynamic>>> fetchReports() async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) {
      throw StateError('Şikâyet kuyruğu için giriş yapmanız gerekiyor.');
    }
    final rows = await c
        .from('reports')
        .select(
          '*, profiles!reports_reporter_id_fkey(display_name), '
          'feed_posts(id, kind, reference, meal, caption, thumbnail_url, '
          'status, author_id, user_audio_url), '
          // Yorum yazarı da gömülü gelir: yönetici kimin yazdığını görmeden
          // silme kararı veremez.
          'comments(id, body, user_id, '
          'profiles!comments_user_id_fkey(display_name, username))',
        )
        .order('created_at', ascending: false)
        .limit(100);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  @override
  Future<List<Map<String, dynamic>>> fetchBlockedUsers() async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) {
      throw StateError('Engellenenler listesi için giriş yapmanız gerekiyor.');
    }
    final rows = await c
        .from('user_blocks')
        .select(
          'blocked_id, created_at, '
          'profiles!user_blocks_blocked_id_fkey(display_name, avatar_url)',
        )
        .eq('blocker_id', uid)
        .order('created_at', ascending: false);
    return (rows as List).cast<Map<String, dynamic>>();
  }
}

// ── Mesajlaşma (Realtime) ────────────────────────────────────────────────────

class MessagesRepository {
  MessagesRepository(this._client);
  final SupabaseClient? _client;

  /// Sohbet listesi. 1:1 sohbetlerde başlık KARŞI TARAFIN adıdır.
  ///
  /// `conversations.title` 1:1'de kullanılamaz: tek kolon, iki taraf — her
  /// ikisine de aynı başlığı gösterirdi. `.eq('user_id', uid)` filtresi
  /// BİLEREK yok: `cmembers_select_self_conv` politikası zaten yalnız benim
  /// üye olduğum sohbetlerin satırlarını görünür kılıyor, dolayısıyla
  /// filtresiz sorgu tam olarak O sohbetlerin tüm üyelerini verir.
  Future<List<Map<String, dynamic>>> myConversations() async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return const [];
    final rows = await c
        .from('conversation_members')
        .select(
          'conversation_id, user_id, '
          'conversations(id, title, is_group), '
          'profiles(display_name, avatar_url)',
        );
    return resolveConversationTitles(
      (rows as List).cast<Map<String, dynamic>>(),
      uid,
    );
  }

  /// Profilden 1:1 sohbet aç — varsa mevcudu döndürür, yoksa oluşturur.
  ///
  /// **RPC YAZILMADI**: mevcut politikalar bunu zaten mümkün kılıyor
  /// (`conv_insert_own` + `cmembers_insert`). İki tuzak var:
  ///
  /// 1. **Sıra zorunlu.** `cmembers_insert` iki kollu:
  ///    `auth.uid() = user_id OR is_conversation_member(conversation_id, auth.uid())`.
  ///    Önce KENDİ üyeliğimi eklerim (birinci kol), ancak ondan sonra ikinci
  ///    kol karşı tarafı eklememe izin verir. Tek çağrıda çok satırlı insert
  ///    yapılmaz: ikinci satırın kontrolü birinciyi aynı komut içinde görür mü
  ///    garanti değil.
  /// 2. **Id istemcide üretilir.** Insert'ten sonra satırı `.select()` ile geri
  ///    okumak İMKÂNSIZ: `conv_select_member` henüz üye olmadığım için 0 satır
  ///    döner — hata değil, sessiz boş sonuç.
  Future<String?> openDirectConversation(String otherId) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null || otherId.isEmpty || otherId == uid) {
      return null;
    }

    // Tekilleştirme tek sorguyla: `cmembers_select_self_conv` "yalnız benim
    // üye olduğum sohbetler" diyor → karşı tarafın üyeliklerini sorgulamak tam
    // olarak İKİMİZİN de üye olduğu sohbetleri verir.
    final existing = await c
        .from('conversation_members')
        .select('conversation_id, conversations(is_group)')
        .eq('user_id', otherId);
    for (final r in (existing as List).cast<Map<String, dynamic>>()) {
      final conv = r['conversations'];
      if (conv is Map && conv['is_group'] == false) {
        return r['conversation_id'] as String;
      }
    }

    final convId = const Uuid().v4();
    await c.from('conversations').insert({
      'id': convId,
      'is_group': false,
      'created_by': uid,
    });
    await c.from('conversation_members').insert({
      'conversation_id': convId,
      'user_id': uid,
    });
    await c.from('conversation_members').insert({
      'conversation_id': convId,
      'user_id': otherId,
    });
    return convId;
  }

  /// Bir sohbetin mesaj akışı (Realtime).
  Stream<List<ChatMessage>> watchMessages(String conversationId) {
    final c = _client;
    if (c == null) return const Stream.empty();
    return c
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', conversationId)
        .order('created_at')
        .map((rows) => rows.map(ChatMessage.fromMap).toList());
  }

  Future<void> send(String conversationId, String body) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null || body.trim().isEmpty) return;
    await c.from('messages').insert({
      'conversation_id': conversationId,
      'sender_id': uid,
      'body': body.trim(),
    });
  }
}

/// Üyelik satırlarını sohbet başına tekilleştirir ve 1:1 sohbetlerde başlığı
/// KARŞI TARAFIN adıyla değiştirir.
///
/// Ayrı ve saf bir fonksiyon: kural ("benim olmayan üyelik satırındaki profil
/// adı başlıktır") sessizce yanlış olabilecek tek yer burası ve Supabase
/// istemcisi olmadan doğrulanabilmesi gerekiyor.
@visibleForTesting
List<Map<String, dynamic>> resolveConversationTitles(
  List<Map<String, dynamic>> rows,
  String myId,
) {
  final byConv = <String, Map<String, dynamic>>{};
  for (final r in rows) {
    final convId = r['conversation_id'] as String?;
    final conv = (r['conversations'] as Map?)?.cast<String, dynamic>();
    if (convId == null || conv == null) continue;
    final entry = byConv.putIfAbsent(
      convId,
      () => <String, dynamic>{
        'conversation_id': convId,
        'conversations': Map<String, dynamic>.from(conv),
      },
    );
    // Grup sohbetinde `conversations.title` zaten anlamlı — dokunma.
    if (r['user_id'] == myId || conv['is_group'] == true) continue;
    final p = (r['profiles'] as Map?)?.cast<String, dynamic>();
    final name = p?['display_name'] as String?;
    if (name != null && name.isNotEmpty) {
      (entry['conversations'] as Map)['title'] = name;
    }
    entry['avatar_url'] = p?['avatar_url'];
  }
  return byConv.values.toList(growable: false);
}

/// Küratörlü arka plan müziği parçası. Kullanıcı YAZAMAZ — tabloya yalnız
/// service_role ekler (20260803120000_reel_audio.sql), telif güvencesi
/// uygulamada değil yabancı anahtarda durur.
class ReelAudioTrack {
  const ReelAudioTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.url,
  });

  final String id;
  final String title;
  final String artist;
  final String url;

  factory ReelAudioTrack.fromMap(Map<String, dynamic> m) => ReelAudioTrack(
    id: m['id'] as String,
    title: m['title'] as String? ?? '',
    artist: m['artist'] as String? ?? '',
    url: m['url'] as String? ?? '',
  );
}

/// Küratörlü müzik listesi. Göç uygulanmamışsa boş döner — stüdyodaki "Müzik"
/// şeridi sessizce gizlenir, ekran çökmez.
final reelAudioTracksProvider = FutureProvider<List<ReelAudioTrack>>((
  ref,
) async {
  final c = ref.watch(supabaseClientProvider);
  if (c == null) return const [];
  try {
    final rows = await c
        .from('feed_audio_tracks')
        .select('id, title, artist, url')
        .eq('is_active', true)
        .order('sort_order');
    return (rows as List)
        .map((r) => ReelAudioTrack.fromMap(r as Map<String, dynamic>))
        .toList(growable: false);
  } catch (_) {
    return const [];
  }
});

// ── Hatim Halkaları ──────────────────────────────────────────────────────────

class KhatmRepository {
  KhatmRepository(this._client);
  final SupabaseClient? _client;

  Future<List<Map<String, dynamic>>> publicCircles() async {
    final c = _client;
    if (c == null) return const [];
    final rows = await c
        .from('khatm_circles')
        .select()
        .eq('is_public', true)
        .order('created_at', ascending: false);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  Stream<List<Map<String, dynamic>>> watchClaims(String circleId) {
    final c = _client;
    if (c == null) return const Stream.empty();
    return c
        .from('khatm_claims')
        .stream(primaryKey: ['circle_id', 'juz_number'])
        .eq('circle_id', circleId);
  }

  Future<void> claim(String circleId, int juz) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return;
    await c.from('khatm_claims').upsert({
      'circle_id': circleId,
      'juz_number': juz,
      'user_id': uid,
    });
  }
}

// ── Ayet Bulucu (Edge Function) ──────────────────────────────────────────────

/// Görsel/videodan ayet tanıma sözleşmesi — test seam'i (fake enjekte edilir).
abstract interface class IAyahFinderRepository {
  Future<AyahFinderResult> findFromImage(Uint8List bytes, {String mime});

  /// Cihazdaki bir Kur'an videosundan okunan ayetleri bulur: ses CİHAZIN
  /// tanıyıcısıyla metne çevrilir (Android 13+ ve iPhone), ayetler cihazdaki
  /// eşleştiriciyle bulunur; video yüklenmez. Desteklenmeyen cihazda
  /// `device_unsupported` (sunucu yedeği yok — Groq 2026-11-08'de kaldırıldı).
  ///
  /// Video kullanıcının KENDİ cihazından gelir (galeri / paylaş menüsü);
  /// uygulama hiçbir platformdan video indirmez (App Store 5.2.3).
  Future<AyahFinderResult> findFromVideo(String filePath);
}

/// Video kapsamı: kısa video. Bundan büyüğü cihaz
/// tanıyıcısına verilmez; Reels yüklemesinde de aynı sınır geçerlidir.
const int kAyahVideoMaxBytes = 20 * 1024 * 1024;

/// Görsel hattı kapsamı. `supabase/functions/ayah-finder/link_resolver.ts`
/// içindeki `_MAX_IMAGE_BYTES` ile AYNI olmalı (10 MB) — farklı olurlarsa biri
/// diğerini boşa çıkarır: küçük olan sınır zaten devreye girer, büyük olan
/// yalnızca kullanıcıyı boşuna bekletir.
const int kAyahImageMaxBytes = 10 * 1024 * 1024;

class AyahFinderRepository implements IAyahFinderRepository {
  /// [_ref] verilirse (sağlayıcı verir) Android 13+ ve iPhone'da video
  /// cihazda tanınır; verilmezse `findFromVideo` `device_unsupported` döner.
  AyahFinderRepository(this._client, [this._ref]);
  final SupabaseClient? _client;
  final Ref? _ref;

  Future<AyahFinderResult> _invoke(
    String function,
    Map<String, dynamic> body,
  ) async {
    final c = _client;
    if (c == null || c.auth.currentUser == null) {
      // Bu özellik oturum + internet gerektirir — dürüst hata.
      return const AyahFinderResult(
        status: AyahFinderStatus.error,
        errorCode: 'auth_required',
      );
    }
    try {
      final res = await c.functions.invoke(function, body: body);
      final data = res.data;
      if (data is Map) {
        return AyahFinderResult.fromJson(data.cast<String, dynamic>());
      }
      return const AyahFinderResult(
        status: AyahFinderStatus.error,
        errorCode: 'bad_response',
      );
    } on FunctionException catch (e) {
      // Edge Function hata gövdesi de sözleşmeye uyar (errorCode taşır) →
      // "no_image"/"server_error" gibi kodlar kullanıcıya doğru mesajla döner.
      final details = e.details;
      if (details is Map) {
        return AyahFinderResult.fromJson(details.cast<String, dynamic>());
      }
      return const AyahFinderResult(
        status: AyahFinderStatus.error,
        errorCode: 'network',
      );
    } catch (_) {
      return const AyahFinderResult(
        status: AyahFinderStatus.error,
        errorCode: 'network',
      );
    }
  }

  @override
  Future<AyahFinderResult> findFromImage(
    Uint8List bytes, {
    String mime = 'image/jpeg',
  }) {
    // Boyut ön kontrolü — base64'e ÇEVİRMEDEN önce: kodlama baytları ~1.33x
    // şişirir, sonra bakmak belleği zaten harcamış olur.
    if (bytes.lengthInBytes > kAyahImageMaxBytes) {
      return Future.value(
        const AyahFinderResult(
          status: AyahFinderStatus.error,
          errorCode: 'file_too_large',
        ),
      );
    }
    return _invoke('ayah-finder', {
      'imageBase64': 'data:$mime;base64,${base64Encode(bytes)}',
    });
  }

  @override
  Future<AyahFinderResult> findFromVideo(String filePath) async {
    final ref = _ref;
    if (ref == null ||
        !await ref.read(videoSpeechServiceProvider).isSupported()) {
      return _error('device_unsupported');
    }
    return _findOnDevice(ref, filePath);
  }

  static AyahFinderResult _error(String code) =>
      AyahFinderResult(status: AyahFinderStatus.error, errorCode: code);

  /// Cihaz yolunun ön kontrolü (sınırı aşan video işlenmez).
  static Future<String?> _videoFileError(File file) async {
    if (!await file.exists()) return 'video_missing';
    if (await file.length() > kAyahVideoMaxBytes) return 'file_too_large';
    return null;
  }

  static const _speechCodes = {
    'speech_permission',
    'speech_network',
    'speech_language',
    'speech_busy',
    'speech_no_audio',
    'speech_unavailable',
  };

  /// Android 13+ ve iPhone: ses cihazın tanıyıcısıyla metne çevrilir, ayet
  /// cihazdaki eşleştiriciyle bulunur. Oturum gerekmez, video yüklenmez.
  Future<AyahFinderResult> _findOnDevice(Ref ref, String filePath) async {
    final fileError = await _videoFileError(File(filePath));
    if (fileError != null) return _error(fileError);
    final speech = ref.read(videoSpeechServiceProvider);
    try {
      if (!await speech.requestPermission()) return _error('speech_permission');
      ref.read(quranMatcherProvider); // tanıma sürerken indeks kurulsun
      final segments = await speech.transcribe(filePath);
      final matcher = await ref.read(quranMatcherProvider.future);
      var names = const <int, String>{};
      try {
        names = {
          for (final s in await ref.read(surahsProvider.future))
            s.number: s.nameTr,
        };
      } catch (e) {
        debugPrint(
          'Videodan Meal: sure adları okunamadı: $e',
        ); // "Sure N" ile devam
      }
      // ponytail: eşleştirme ana iş parçacığında (bölüm başına ~5-15 ms); çok
      // uzun videoda takılırsa Isolate'e taşı (eşleştirici kopyası pahalı).
      return analyzeRecitation(segments, matcher, names);
    } on PlatformException catch (e) {
      debugPrint('Videodan Meal: ses tanıma hatası: ${e.code} ${e.message}');
      return _error(
        _speechCodes.contains(e.code) ? e.code : 'speech_unavailable',
      );
    } catch (e) {
      debugPrint('Videodan Meal: cihazda tanıma başarısız: $e');
      return _error('speech_unavailable');
    }
  }
}

// ── Bulut senkronu (offline→online) ──────────────────────────────────────────

class SyncRepository {
  SyncRepository(this._client);
  final SupabaseClient? _client;

  Future<void> pushDhikr(String dateIso, String key, int count) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return;
    await c.from('cloud_dhikr').upsert({
      'user_id': uid,
      'date_iso': dateIso,
      'dhikr_key': key,
      'count': count,
    });
  }

  Future<void> pushCollection({
    required String reference,
    required String arabic,
    required String meal,
    String? note,
  }) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return;
    await c.from('cloud_collections').insert({
      'user_id': uid,
      'reference': reference,
      'arabic': arabic,
      'meal': meal,
      'note': note,
    });
  }

  Future<void> pushSavedReel(String postId) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return;
    await c.from('saved_reels').upsert({'user_id': uid, 'post_id': postId});
  }

  Future<void> deleteSavedReel(String postId) async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return;
    await c
        .from('saved_reels')
        .delete()
        .eq('user_id', uid)
        .eq('post_id', postId);
  }

  /// Buluttaki kayıtlar (yeniden eskiye). Oturum yoksa boş.
  Future<List<String>> fetchSavedReelIds() async {
    final c = _client;
    final uid = c?.auth.currentUser?.id;
    if (c == null || uid == null) return const [];
    final rows = await c
        .from('saved_reels')
        .select('post_id')
        .eq('user_id', uid)
        .order('created_at', ascending: false);
    return [for (final r in rows as List) (r as Map)['post_id'] as String];
  }
}

// ── Provider'lar ──────────────────────────────────────────────────────────────

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(ref.watch(supabaseClientProvider)),
);
final socialRepositoryProvider = Provider<ISocialRepository>(
  (ref) => SocialRepository(ref.watch(supabaseClientProvider)),
);
final messagesRepositoryProvider = Provider<MessagesRepository>(
  (ref) => MessagesRepository(ref.watch(supabaseClientProvider)),
);
final khatmRepositoryProvider = Provider<KhatmRepository>(
  (ref) => KhatmRepository(ref.watch(supabaseClientProvider)),
);
final syncRepositoryProvider = Provider<SyncRepository>(
  (ref) => SyncRepository(ref.watch(supabaseClientProvider)),
);
final ayahFinderRepositoryProvider = Provider<IAyahFinderRepository>(
  (ref) => AyahFinderRepository(ref.watch(supabaseClientProvider), ref),
);

/// Bulut Reels akışı — topluluğun TEK akışı ('video' + 'still' birlikte).
/// Oturum açıksa Supabase, değilse boş → istemci yerel küratörlük içeriğine düşer.
///
/// autoDispose DEĞİL: sekme değişiminde dinleyici kalmıyor; autoDispose olsa
/// provider yok edilip geri dönüşte sıfırdan fetch + spinner olurdu. Önbellek
/// korunur; `ref.invalidate(...)` (pull-to-refresh + beğeni sonrası) hâlâ
/// yeniden fetch tetikler.
/// [isSignedInProvider] izlenir: `repo.available` canlı `currentUser`'a bakar
/// ama bu provider autoDispose değil — izleme olmadan çıkışta üretilen boş liste
/// (veya girişte üretilen akış) sonsuza dek cache'de kalırdı.
final cloudReelsProvider = FutureProvider<List<FeedPost>>((ref) async {
  ref.watch(isSignedInProvider);
  final repo = ref.watch(socialRepositoryProvider);
  if (!repo.available) return const [];
  return repo.fetchReels();
});

/// Onay bekleyen gönderiler (yönetici moderasyon kuyruğu).
/// [isSignedInProvider] izlenir — bkz. [cloudReelsProvider] açıklaması.
/// Yönetici: onay bekleyen profil resimleri (bkz. [ProfileRepository.fetchPendingAvatars]).
final pendingAvatarsProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  ref.watch(isSignedInProvider);
  return ref.watch(profileRepositoryProvider).fetchPendingAvatars();
});

final pendingPostsProvider = FutureProvider<List<FeedPost>>((ref) async {
  ref.watch(isSignedInProvider);
  final repo = ref.watch(socialRepositoryProvider);
  if (!repo.available) return const [];
  return repo.fetchPendingPosts();
});

/// Şikâyet kuyruğu (yönetici). Satırlar ham map — raporlanan gönderi/yorum
/// `feed_posts` / `comments` anahtarlarında gömülü gelir.
final reportsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(isSignedInProvider);
  final repo = ref.watch(socialRepositoryProvider);
  if (!repo.available) return const [];
  return repo.fetchReports();
});

/// Kullanıcının engellediği kişiler (Ayarlar → Engellenen Kullanıcılar).
final blockedUsersProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  ref.watch(isSignedInProvider);
  final repo = ref.watch(socialRepositoryProvider);
  if (!repo.available) return const [];
  return repo.fetchBlockedUsers();
});
