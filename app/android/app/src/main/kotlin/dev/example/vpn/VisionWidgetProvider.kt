package dev.example.vpn

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.widget.RemoteViews
import android.widget.Toast

/**
 * Home-screen widget: one tap connects or disconnects using the config saved
 * by the last in-app connection, so the app does not have to be opened.
 */
class VisionWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        appWidgetIds.forEach { update(context, appWidgetManager, it) }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_TOGGLE) toggle(context)
    }

    companion object {
        const val ACTION_TOGGLE = "dev.example.vpn.WIDGET_TOGGLE"

        /** Redraws every placed widget; called when the service changes state. */
        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(
                ComponentName(context, VisionWidgetProvider::class.java),
            )
            ids.forEach { update(context, manager, it) }
            VisionWidgetWideProvider.updateAll(context)
        }

        private fun update(
            context: Context,
            manager: AppWidgetManager,
            id: Int,
        ) {
            val active = VlessVpnService.isActive
            val views = RemoteViews(context.packageName, R.layout.widget_vpn)
            views.setTextViewText(
                R.id.widget_status,
                if (active) "Подключено" else "Отключено",
            )
            views.setInt(
                R.id.widget_status,
                "setTextColor",
                if (active) 0xFFB388FF.toInt() else 0xFFA395BE.toInt(),
            )
            val toggle = Intent(context, VisionWidgetProvider::class.java)
                .setAction(ACTION_TOGGLE)
            val pending = PendingIntent.getBroadcast(
                context,
                1,
                toggle,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, pending)
            manager.updateAppWidget(id, views)
        }

        fun toggle(context: Context) {
            if (VlessVpnService.isActive) {
                VlessVpnService.stop(context)
                return
            }
            val prefs = context.getSharedPreferences(
                VlessVpnService.PREFS,
                Context.MODE_PRIVATE,
            )
            val config = prefs.getString(VlessVpnService.EXTRA_CONFIG, null)
            if (config.isNullOrBlank()) {
                openApp(context, connect = false)
                return
            }
            if (VpnService.prepare(context) != null) {
                // Consent can only be requested from an activity.
                openApp(context, connect = true)
                return
            }
            VlessVpnService.start(
                context,
                config,
                prefs.getString(VlessVpnService.EXTRA_NAME, null) ?: "VLESS",
                prefs.getInt(VlessVpnService.EXTRA_PING, -1),
                prefs.getInt(VlessVpnService.EXTRA_MTU, 1500),
                prefs.getString(VlessVpnService.EXTRA_HOST, null) ?: "",
                prefs.getInt(VlessVpnService.EXTRA_PORT, 443),
                fromTile = true,
            )
            Toast.makeText(context, "Подключение…", Toast.LENGTH_SHORT).show()
        }

        private fun openApp(context: Context, connect: Boolean) {
            val intent = Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            if (connect) {
                intent.putExtra(MainActivity.EXTRA_QUICK_START, true)
            }
            context.startActivity(intent)
        }
    }
}
