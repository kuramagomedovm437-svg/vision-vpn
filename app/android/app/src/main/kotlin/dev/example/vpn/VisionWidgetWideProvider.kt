package dev.example.vpn

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * 4x1 variant: connection state, live throughput and a shortcut that opens the
 * app and starts a speed test. The test itself needs the Rust engine, so the
 * button launches the UI instead of duplicating the download in Java.
 */
class VisionWidgetWideProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        appWidgetIds.forEach { update(context, appWidgetManager, it) }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            VisionWidgetProvider.ACTION_TOGGLE -> VisionWidgetProvider.toggle(context)
            ACTION_SPEED -> MainActivity.openForSpeedTest(context)
        }
    }

    companion object {
        const val ACTION_SPEED = "dev.example.vpn.WIDGET_SPEED"

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(
                ComponentName(context, VisionWidgetWideProvider::class.java),
            )
            ids.forEach { update(context, manager, it) }
        }

        /** Called from the service tick so the numbers stay live. */
        fun updateSpeeds(context: Context) {
            updateAll(context)
        }

        private fun update(
            context: Context,
            manager: AppWidgetManager,
            id: Int,
        ) {
            val active = VlessVpnService.isActive
            val views = RemoteViews(context.packageName, R.layout.widget_vpn_wide)
            val prefs = context.getSharedPreferences(
                VlessVpnService.PREFS,
                Context.MODE_PRIVATE,
            )
            val name = prefs.getString(VlessVpnService.EXTRA_NAME, null).orEmpty()
            views.setTextViewText(
                R.id.widget_wide_title,
                if (name.isBlank()) "Vision client" else name,
            )
            views.setTextViewText(
                R.id.widget_wide_status,
                if (active) "Подключено" else "Отключено",
            )
            views.setTextColor(
                R.id.widget_wide_status,
                if (active) 0xFFB388FF.toInt() else 0xFFA395BE.toInt(),
            )

            val speed = if (!active) {
                "—"
            } else {
                val down = prefs.getFloat("down_bps", 0f).toDouble()
                val up = prefs.getFloat("up_bps", 0f).toDouble()
                "↓ ${rate(down)}  ↑ ${rate(up)}"
            }
            views.setTextViewText(R.id.widget_wide_speed, speed)

            val toggle = Intent(context, VisionWidgetWideProvider::class.java)
                .setAction(VisionWidgetProvider.ACTION_TOGGLE)
            views.setOnClickPendingIntent(
                R.id.widget_wide_root,
                PendingIntent.getBroadcast(
                    context,
                    3,
                    toggle,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )

            val speedIntent = Intent(context, VisionWidgetWideProvider::class.java)
                .setAction(ACTION_SPEED)
            views.setOnClickPendingIntent(
                R.id.widget_wide_action,
                PendingIntent.getBroadcast(
                    context,
                    4,
                    speedIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
            manager.updateAppWidget(id, views)
        }

        private fun rate(bps: Double): String = when {
            bps < 1_000 -> "0 Кбит/с"
            bps < 1_000_000 -> "${(bps / 1_000).toInt()} Кбит/с"
            else -> String.format("%.1f Мбит/с", bps / 1_000_000)
        }
    }
}
