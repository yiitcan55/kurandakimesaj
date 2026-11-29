package com.kurandakimesaj.app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo

/// Widget kilit ekranına (keyguard / Android 16+ widget hub) mı yerleşmiş?
/// Aynı sağlayıcı iki yerde de çalışır; kilit ekranında kartsız layout seçilir.
fun isLockScreenWidget(manager: AppWidgetManager, widgetId: Int): Boolean =
    manager.getAppWidgetOptions(widgetId)
        .getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY) ==
        AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD
