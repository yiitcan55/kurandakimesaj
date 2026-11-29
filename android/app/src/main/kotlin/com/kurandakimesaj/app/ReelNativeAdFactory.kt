package com.kurandakimesaj.app

import android.content.Context
import android.view.LayoutInflater
import android.view.View
import android.widget.Button
import android.widget.ImageView
import android.widget.TextView
import com.google.android.gms.ads.nativead.MediaView
import com.google.android.gms.ads.nativead.NativeAd
import com.google.android.gms.ads.nativead.NativeAdView
import io.flutter.plugins.googlemobileads.NativeAdFactory

/**
 * Reels arasındaki sponsorlu sayfa: üstte medya (video/görsel), altında
 * reklamveren, başlık, metin, "Sponsorlu" etiketi ve CTA. Meal/tefsir yok.
 * Dart tarafı: `lib/data/ads.dart` (`factoryId: 'reelAd'`). iOS karşılığı
 * `ios/Runner/AppDelegate.swift` içindeki `ReelNativeAdFactory` — görünüm
 * birlikte değişmeli. applicationContext alır: fabrika motora bağlı yaşar,
 * Activity'yi tutmamalı.
 */
class ReelNativeAdFactory(private val context: Context) : NativeAdFactory {

    companion object {
        const val ID = "reelAd"
    }

    override fun createNativeAd(
        nativeAd: NativeAd,
        customOptions: MutableMap<String, Any>?,
    ): NativeAdView {
        val view = LayoutInflater.from(context)
            .inflate(R.layout.reel_native_ad, null) as NativeAdView

        val media = view.findViewById<MediaView>(R.id.reel_ad_media)
        media.setImageScaleType(ImageView.ScaleType.FIT_CENTER)
        view.mediaView = media

        val headline = view.findViewById<TextView>(R.id.reel_ad_headline)
        headline.text = nativeAd.headline
        view.headlineView = headline

        val body = view.findViewById<TextView>(R.id.reel_ad_body)
        body.bindOptional(nativeAd.body)
        view.bodyView = body

        val advertiser = view.findViewById<TextView>(R.id.reel_ad_advertiser)
        advertiser.bindOptional(nativeAd.advertiser)
        view.advertiserView = advertiser

        val icon = view.findViewById<ImageView>(R.id.reel_ad_icon)
        val drawable = nativeAd.icon?.drawable
        icon.setImageDrawable(drawable)
        icon.visibility = if (drawable == null) View.GONE else View.VISIBLE
        view.iconView = icon

        val cta = view.findViewById<Button>(R.id.reel_ad_cta)
        // Reklamın kendi CTA metni yoksa reklamvereni ziyaret çağrısı.
        cta.text = nativeAd.callToAction?.takeIf { it.isNotBlank() } ?: "Ziyaret et"
        view.callToActionView = cta

        view.setNativeAd(nativeAd)
        return view
    }

    private fun TextView.bindOptional(value: String?) {
        text = value
        visibility = if (value.isNullOrBlank()) View.GONE else View.VISIBLE
    }
}
