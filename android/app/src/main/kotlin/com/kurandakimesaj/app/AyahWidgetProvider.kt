package com.kurandakimesaj.app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.os.Bundle
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider

/// Günün ayeti ana ekran widget'ı. Tıklama → homeWidget://ayah → /daily-ayah.
class AyahWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(
                context.packageName,
                if (isLockScreenWidget(appWidgetManager, widgetId)) R.layout.ayah_widget_lock else R.layout.ayah_widget,
            ).apply {
                setTextViewText(
                    R.id.tv_ayah_meal,
                    widgetData.getString("ayah_meal", null)?.takeIf { it.isNotBlank() }
                        ?: "Uygulamayı açınca günün ayeti gelir.",
                )
                setTextViewText(R.id.tv_ayah_ref, widgetData.getString("ayah_ref", "") ?: "")
                setTextViewText(R.id.tv_hijri, widgetData.getString("hijri_date", "") ?: "")

                val intent = HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java,
                    Uri.parse("homeWidget://ayah"),
                )
                setOnClickPendingIntent(R.id.widget_root, intent)
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    // Host kategorisi (kilit ekranı / ana ekran) eklemeden sonra da gelebilir.
    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        onUpdate(context, appWidgetManager, intArrayOf(appWidgetId), HomeWidgetPlugin.getData(context))
    }
}
