import 'package:flutter/material.dart';
import '../../ui/core/app_icons.dart';

/// Hata kodunu eyleme dönük Türkçe mesaja çevirir; bilinmeyen kod için `null`
/// (çağıran jenerik mesaj gösterir ve kodu loglar).
///
/// Kod listesi sözleşmenin bir parçası: görsel `ayah-finder` Edge Function'ı,
/// cihaz tanıyıcısı (`VideoSpeechChannel`, Android + iOS), `AyahFinderRepository`
/// ve Video Edit ("Ayet ve meal bul") bu kodları üretir. Yeni kod eklenirse burası da güncellenmeli.
(IconData, String)? ayahErrorMessage(String? code) {
  return switch (code) {
    'file_too_large' => (
      PhosphorIconsRegular.gearSix,
      'Dosya çok büyük. Görsel en fazla 10 MB, video en fazla 20 MB olabilir.',
    ),
    'link_shared' => (
      PhosphorIconsRegular.link,
      'Uygulama bağlantıdan video indirmez. Videoyu telefonuna kaydet, '
          'sonra Videodan Bul ile seç.',
    ),
    'video_missing' => (
      PhosphorIconsRegular.videoCameraSlash,
      'Video okunamadı. Dosyayı tekrar seçip dene.',
    ),
    'no_image' => (
      PhosphorIconsRegular.imageBroken,
      'Bu içerikte okunabilecek bir görsel bulunamadı.\n'
          'Ayetin net göründüğü bir ekran görüntüsü seçip tekrar dene.',
    ),
    'auth_required' => (
      PhosphorIconsRegular.signIn,
      'Bu özellik için giriş yapman gerekir.',
    ),
    'no_api_key' => (
      PhosphorIconsRegular.cloudSlash,
      'Ayet bulma servisi şu an yapılandırılmamış.\n'
          'Bu bizden kaynaklı; kısa süre içinde tekrar dene.',
    ),
    'network' => (
      PhosphorIconsRegular.wifiSlash,
      'İnternete ulaşılamadı.\n'
          'Wi-Fi ya da mobil veri bağlantını kontrol edip tekrar dene.',
    ),
    'server_error' => (
      PhosphorIconsRegular.warning,
      'Sunucuda beklenmedik bir sorun oluştu.\n'
          'Birkaç dakika sonra tekrar dene.',
    ),
    'bad_response' => (
      PhosphorIconsRegular.arrowsClockwise,
      'Sunucudan anlaşılmayan bir yanıt geldi.\n'
          'Uygulamanın güncel olduğundan emin olup tekrar dene.',
    ),
    'not_found' => (
      PhosphorIconsRegular.magnifyingGlassMinus,
      "Bu videoda tanınabilen bir Kur'an tilaveti bulunamadı.",
    ),
    'ambiguous' => (
      PhosphorIconsRegular.listChecks,
      'Ayetler kesin belirlenemedi. Tilavetin net duyulduğu bir video dene.',
    ),
    // Cihazda tanıma (Android 13+ `VideoSpeechChannel.kt`, iPhone
    // `AppDelegate.swift` `VideoSpeechChannel`).
    'device_unsupported' => (
      PhosphorIconsRegular.deviceMobileSlash,
      'Bu telefonda videodan otomatik ayet bulma desteklenmiyor (Android 13 ve '
          'üstü ya da iPhone gerekir). Görselden ya da okuyarak bulabilirsin.',
    ),
    'speech_permission' => (
      PhosphorIconsRegular.microphoneSlash,
      'Videodaki sesi tanımak için ses tanıma izni gerekiyor '
          "(mikrofon açılmaz). Ayarlar'dan izin verip tekrar deneyin.",
    ),
    'speech_network' => (
      PhosphorIconsRegular.wifiSlash,
      'Ses tanıma için internet bağlantısı gerekiyor. '
          'Bağlantını kontrol edip tekrar dene.',
    ),
    'speech_language' => (
      PhosphorIconsRegular.translate,
      'Telefonun ses tanıyıcısı Arapçayı desteklemiyor.',
    ),
    'speech_busy' => (
      PhosphorIconsRegular.hourglassLow,
      'Ses tanıyıcı meşgul. Birkaç saniye sonra tekrar dene.',
    ),
    'speech_no_audio' => (
      PhosphorIconsRegular.speakerSlash,
      'Videoda okunabilir bir ses bulunamadı.',
    ),
    'speech_unavailable' => (
      PhosphorIconsRegular.earSlash,
      'Ses tanıma şu an kullanılamıyor. Birazdan tekrar dene.',
    ),
    _ => null,
  };
}
