package ru.docradar.docradar

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews

/**
 * Home-screen widget: traffic-light counters and the three nearest deadlines
 * (dates/severity only, no document titles) saved by the app via `home_widget`.
 * Tapping the widget opens urgent documents; the "+ Скан" button opens the
 * built-in multi-page scanner through `docradar://scan`.
 */
class DocRadarWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        val prefs = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        val summary = readString(prefs, "summary", context.getString(R.string.widget_summary_default))
        val nearest = readString(prefs, "nearest", context.getString(R.string.widget_nearest_default))
        val overdue = readInt(prefs, "overdue")
        val critical = readInt(prefs, "critical")
        val warning = readInt(prefs, "warning")
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.docradar_widget)
            views.setTextViewText(R.id.docradar_widget_title, context.getString(R.string.widget_title))
            views.setTextViewText(R.id.docradar_widget_summary, summary)
            views.setTextViewText(R.id.docradar_widget_counts, context.getString(R.string.widget_counts_format, overdue, critical, warning))
            views.setTextViewText(R.id.docradar_widget_nearest, nearest)
            bindLink(context, views, R.id.docradar_widget_root, "docradar://registry?filter=urgent", id)
            bindLink(context, views, R.id.docradar_widget_scan, "docradar://scan", id * 31 + 1)
            appWidgetManager.updateAppWidget(id, views)
        }
    }

    private fun bindLink(context: Context, views: RemoteViews, viewId: Int, uri: String, requestCode: Int) {
        val launch = Intent(Intent.ACTION_VIEW, Uri.parse(uri)).apply {
            setClassName(context.packageName, MainActivity::class.java.name)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val pending = PendingIntent.getActivity(
            context,
            requestCode,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        views.setOnClickPendingIntent(viewId, pending)
    }

    override fun onEnabled(context: Context) {
        refreshAll(context)
    }

    companion object {
        private fun readString(prefs: SharedPreferences, key: String, fallback: String): String {
            val raw = prefs.all[key] ?: return fallback
            val value = raw.toString().trim()
            return value.ifEmpty { fallback }
        }

        private fun readInt(prefs: SharedPreferences, key: String): Int {
            val raw = prefs.all[key] ?: return 0
            return when (raw) {
                is Int -> raw
                is Long -> raw.toInt()
                else -> raw.toString().toIntOrNull() ?: 0
            }
        }

        fun refreshAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, DocRadarWidgetProvider::class.java))
            if (ids.isNotEmpty()) {
                DocRadarWidgetProvider().onUpdate(context, manager, ids)
            }
        }
    }
}
