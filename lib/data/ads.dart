import 'dart:async';
import 'dart:io' show Platform;

import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../app/app_config.dart';
import 'backend_repositories.dart';

/// Reels arasındaki sponsorlu sayfa (AdMob Native Advanced).
///
/// Görünüm native factory'de: Android `ReelNativeAdFactory.kt` +
/// `reel_native_ad.xml`, iOS `AppDelegate.swift` `ReelNativeAdFactory`.
/// Sıklık ve aç/kapa Supabase `app_settings.reel_ads` satırından.
const kReelAdFactoryId = 'reelAd';

/// Uzaktan ayar. Bozuk/eksik değer → varsayılan; [interval] en az 2
/// (art arda iki reklam olmasın).
class ReelAdConfig {
  const ReelAdConfig({this.enabled = true, this.interval = 5});

  factory ReelAdConfig.fromJson(Object? json) {
    if (json is! Map) return const ReelAdConfig();
    final enabled = json['enabled'];
    final interval = json['interval'];
    return ReelAdConfig(
      enabled: enabled is bool ? enabled : true,
      interval: interval is num && interval.isFinite
          ? interval.toInt().clamp(2, 1000)
          : 5,
    );
  }

  final bool enabled;
  final int interval;
}

/// Bir sonraki reklamın ekleneceği konum; yoksa null.
///
/// [isAd] akıştaki öğelerin reklam olup olmadığı, [current] görünen sayfa.
/// Kural: son reklamdan (ya da baştan) sonra en az [interval] reels geçmiş
/// olmalı ve konum görünen sayfanın en az 2 ilerisinde olmalı — kullanıcının
/// konumu kaymaz, kaydırırken göz ucuyla görülen sonraki sayfa değişmez.
int? nextAdInsertIndex(List<bool> isAd, int current, int interval) {
  var reelsSinceAd = 0;
  for (var p = 0; p <= isAd.length; p++) {
    // Önünde [interval] reels var (interval >= 2 → önceki öğe reklam değil);
    // arkasındaki öğe de reklam olmasın.
    if (p >= current + 2 &&
        reelsSinceAd >= interval &&
        (p == isAd.length || !isAd[p])) {
      return p;
    }
    if (p < isAd.length) reelsSinceAd = isAd[p] ? 0 : reelsSinceAd + 1;
  }
  return null;
}

/// UMP izni (GDPR/KVKK) + SDK başlatma. Bir kez çalışır; sonuç: reklam
/// istenebilir mi. Mobil dışı platform/test → false (eklenti çağrılmaz).
abstract class AdsService {
  static Future<bool>? _init;

  /// Olumsuz sonuç önbelleğe alınmaz (çevrimdışı açılış → sonra yeniden
  /// denenir); mobil dışı platform ise kalıcı false.
  static Future<bool> init() => _init ??= _run().then((ok) {
    if (!ok && _isMobile) _init = null;
    return ok;
  });

  static bool get _isMobile =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static Future<bool> _run() async {
    if (!_isMobile) return false;
    try {
      // Apple 5.1.2(i): ATT, UMP çerez formundan ve reklam SDK'sından önce.
      // Red → IDFA yok, AdMob kişiselleştirmesiz reklam verir.
      if (Platform.isIOS) await _requestTracking();
      await _requestConsent();
      if (!await ConsentInformation.instance.canRequestAds()) return false;
      await MobileAds.instance.updateRequestConfiguration(
        // Kur'an uygulaması: yalnız genel izleyiciye uygun reklam. Hassas
        // kategoriler ayrıca AdMob panelinden engellenir.
        RequestConfiguration(maxAdContentRating: MaxAdContentRating.g),
      );
      await MobileAds.instance.initialize();
      return true;
    } catch (e) {
      debugPrint('AdsService.init: $e');
      return false;
    }
  }

  static Future<void> _requestTracking() async {
    // İstem yalnız uygulama etkinken görünür: ilk kare çizilene dek bekle.
    await WidgetsBinding.instance.endOfFrame;
    if (await AppTrackingTransparency.trackingAuthorizationStatus ==
        TrackingStatus.notDetermined) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await AppTrackingTransparency.requestTrackingAuthorization();
    }
  }

  static Future<void> _requestConsent() {
    final done = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () => ConsentForm.loadAndShowConsentFormIfRequired((_) {
        if (!done.isCompleted) done.complete();
      }),
      (_) {
        if (!done.isCompleted) done.complete(); // izin bilgisi alınamadı
      },
    );
    return done.future;
  }

  /// AB/BK: kullanıcı reklam iznini uygulama içinden değiştirebilmeli (UMP).
  static Future<bool> privacyOptionsRequired() async {
    if (!_isMobile) return false;
    try {
      return await ConsentInformation.instance
              .getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  static void showPrivacyOptions() =>
      ConsentForm.showPrivacyOptionsForm((_) {});

  static String get nativeUnitId =>
      AppConfig.admobNativeUnit(ios: Platform.isIOS);
}

/// `app_settings.reel_ads` — hata/çevrimdışı/Supabase yok → varsayılan.
final reelAdConfigProvider = FutureProvider<ReelAdConfig>((ref) async {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return const ReelAdConfig();
  try {
    final row = await client
        .from('app_settings')
        .select('value')
        .eq('key', 'reel_ads')
        .maybeSingle();
    return ReelAdConfig.fromJson(row?['value']);
  } catch (_) {
    return const ReelAdConfig();
  }
});

/// Akışta kaç reelste bir reklam; null → reklam yok (kapalı, izin yok,
/// SDK hazır değil ya da mobil dışı platform).
/// Ayarlar → "Reklam gizlilik tercihleri" satırı gösterilsin mi.
final adPrivacyOptionsRequiredProvider = FutureProvider<bool>(
  (ref) async =>
      await AdsService.init() && await AdsService.privacyOptionsRequired(),
);

final reelAdIntervalProvider = FutureProvider<int?>((ref) async {
  final config = await ref.watch(reelAdConfigProvider.future);
  if (!config.enabled) return null;
  return await AdsService.init() ? config.interval : null;
});
