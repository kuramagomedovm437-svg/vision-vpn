package dev.example.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.service.quicksettings.TileService
import android.net.TrafficStats
import android.net.VpnService
import android.os.Handler
import android.os.Looper
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.Process
import android.os.SystemClock
import android.util.Log
import java.net.InetSocketAddress
import java.net.Socket
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Owns the Android TUN device (minSdk 26).
 *
 * Addresses/routes/DNS are configured here, not in the engine: sing-box can only
 * read/write the detached fd (via `vpn_engine_set_fd`), it cannot program the
 * Android interface itself. `setBlocking(true)` blocks non-tunneled traffic
 * while the interface is up — the Android half of the kill switch.
 */
class VlessVpnService : VpnService() {
    private var pfd: ParcelFileDescriptor? = null
    private var serverName = "VLESS"
    private var pingMs = -1
    private var startedAt = 0L
    private var serverHost = ""
    private var serverPort = 443
    private var startedWall = 0L
    private var lastRx = 0L
    private var lastTx = 0L
    private var lastSampleAt = 0L
    private var downBps = 0.0
    private var upBps = 0.0
    private var errorText: String? = null
    private var tunError: String? = null
    private var config: String? = null
    private var mtu = 1500
    private var lastNetwork: Network? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var lastRestartAt = 0L
    private var restartScheduled = false
    private var pinging = false
    private val pingExecutor = Executors.newSingleThreadExecutor()

    private var lastPingAt = 0L

    private val handler = Handler(Looper.getMainLooper())
    private val ticker = object : Runnable {
        override fun run() {
            if (pfd == null) return
            sampleSpeed()
            if (SystemClock.elapsedRealtime() - lastPingAt >= PING_EVERY_MS) {
                measurePing()
            }
            updateNotification()
            // Wide widget shows live throughput; once a second is enough for
            // the human eye and cheap for RemoteViews.
            publishSpeeds()
            handler.postDelayed(this, 1000)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            closeTunnel()
            notifyState(false, null)
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        if (intent?.action == ACTION_RESTART) {
            restartEngine()
            return START_STICKY
        }

        val incoming = intent?.getStringExtra(EXTRA_CONFIG) ?: return START_NOT_STICKY
        config = incoming
        serverName = intent.getStringExtra(EXTRA_NAME) ?: "VLESS"
        pingMs = intent.getIntExtra(EXTRA_PING, -1)
        serverHost = intent.getStringExtra(EXTRA_HOST) ?: ""
        serverPort = intent.getIntExtra(EXTRA_PORT, 443)
        mtu = intent.getIntExtra(EXTRA_MTU, 1500).coerceIn(1280, 1500)
        if (intent.getBooleanExtra(EXTRA_FROM_TILE, false)) {
            // The tile runs in a fresh process: restore per-app rules it cannot
            // receive from Flutter.
            val prefs = getSharedPreferences(PREFS, MODE_PRIVATE)
            perAppMode = prefs.getString("per_app_mode", null) ?: "off"
            perAppPackages =
                prefs.getStringSet("per_app_packages", null)?.toList() ?: emptyList()
        } else if (intent.hasExtra(EXTRA_PERAPP_MODE)) {
            perAppMode = intent.getStringExtra(EXTRA_PERAPP_MODE) ?: "off"
            perAppPackages =
                intent.getStringArrayListExtra(EXTRA_PERAPP_PACKAGES) ?: emptyList()
        }
        errorText = null
        startedAt = SystemClock.elapsedRealtime()
        startedWall = System.currentTimeMillis()
        persistForTile()

        showForeground()

        val descriptor = establishTun()
        if (descriptor == null) {
            fail(tunError ?: "Не удалось создать TUN-интерфейс")
            return START_NOT_STICKY
        }

        pfd = descriptor
        startedAt = SystemClock.elapsedRealtime()
        startedWall = System.currentTimeMillis()
        lastRx = rxBytes()
        lastTx = txBytes()
        lastSampleAt = startedAt

        nativeSetTunFd(descriptor.detachFd())
        val failure = nativeStart(incoming)
        if (failure != null) {
            closeTunnel()
            fail(failure)
            return START_NOT_STICKY
        }

        notifyState(true, null)
        isActive = true
        refreshTile()
        lastPingAt = 0L
        handler.postDelayed(ticker, 1000)
        return START_STICKY
    }

    /** Creates the VpnService tun with the addresses/routes the engine expects. */
    private fun establishTun(): ParcelFileDescriptor? {
        tunError = null
        val builder = Builder()
            .setSession("Vision client")
            .addAddress("172.19.0.1", 30)
            .addAddress("fdfe:dcba:9876::1", 126)
            .addRoute("0.0.0.0", 0)
            // IPv6 goes into the tunnel too, so it cannot bypass the VPN.
            .addRoute("::", 0)
            .addDnsServer("172.19.0.2")
            .setMtu(mtu)
            .setBlocking(true)

        // Mark the VPN as unmetered so apps do not throttle video/updates just
        // because the traffic is routed through it.
        if (Build.VERSION.SDK_INT >= 29) {
            runCatching { builder.setMetered(false) }
        }

        // Per-app rules are enforced by the kernel here, so they cannot leak.
        // Allowed and disallowed lists are mutually exclusive: in include mode
        // our own sockets bypass the VPN automatically (we are not allowed).
        if (perAppMode == "include") {
            var added = 0
            perAppPackages.forEach { pkg ->
                if (pkg != packageName) {
                    runCatching { builder.addAllowedApplication(pkg) }
                        .onSuccess { added++ }
                        .onFailure { Log.w(LOG_TAG, "allow $pkg failed: $it") }
                }
            }
            // With no allowed app Android would route every app into the VPN.
            if (added == 0) {
                tunError = "Выберите хотя бы одно установленное приложение для VPN"
                return null
            }
        } else {
            runCatching { builder.addDisallowedApplication(packageName) }
                .onFailure { Log.w(LOG_TAG, "disallow self failed: $it") }
            if (perAppMode == "exclude") {
                perAppPackages.forEach { pkg ->
                    if (pkg != packageName) {
                        runCatching { builder.addDisallowedApplication(pkg) }
                            .onFailure { Log.w(LOG_TAG, "disallow $pkg failed: $it") }
                    }
                }
            }
        }

        return try {
            builder.establish()
        } catch (e: Exception) {
            Log.w(LOG_TAG, "establish failed mode=$perAppMode pkgs=$perAppPackages", e)
            tunError = "Не удалось создать TUN-интерфейс: ${e.javaClass.simpleName}"
            null
        }
    }

    /** Re-creates the fd and restarts sing-box after a network change or stall. */
    private fun restartEngine() {
        val cfg = config ?: return
        handler.removeCallbacks(ticker)
        runCatching { nativeStop() }
        runCatching { pfd?.close() }
        pfd = null
        errorText = null

        val descriptor = establishTun()
        if (descriptor == null) {
            fail(tunError ?: "Не удалось пересоздать TUN-интерфейс")
            return
        }
        pfd = descriptor
        nativeSetTunFd(descriptor.detachFd())
        val failure = nativeStart(cfg)
        if (failure != null) {
            closeTunnel()
            fail(failure)
            return
        }
        notifyState(true, null)
        lastPingAt = 0L
        handler.postDelayed(ticker, 1000)
    }

    private val restartRunnable = Runnable {
        restartScheduled = false
        if (pfd == null) return@Runnable
        lastRestartAt = SystemClock.elapsedRealtime()
        restartEngine()
    }

    private fun registerNetworkCallback() {
        val manager = getSystemService(ConnectivityManager::class.java)
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                // The callback also reports the VPN interface itself. Restarting
                // the engine for it would recreate the TUN in a loop, which is
                // what made Wi-Fi/mobile data flicker on some devices.
                val caps = manager.getNetworkCapabilities(network)
                if (caps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true) return
                onDefaultNetwork(network)
            }

            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) return
                // Capabilities change often (validation, bandwidth). Only the
                // identity of the network matters here.
                if (network == lastNetwork) {
                    runCatching { setUnderlyingNetworks(arrayOf(network)) }
                    return
                }
                onDefaultNetwork(network)
            }

            override fun onLost(network: Network) {
                if (network == lastNetwork) {
                    handler.removeCallbacks(restartRunnable)
                    restartScheduled = false
                }
            }
        }
        runCatching { manager.registerDefaultNetworkCallback(callback) }
        networkCallback = callback
    }

    /** Binds the tunnel to the current default network and restarts after a switch. */
    private fun onDefaultNetwork(network: Network) {
        runCatching { setUnderlyingNetworks(arrayOf(network)) }
        val previous = lastNetwork
        lastNetwork = network
        if (previous == null || previous == network || pfd == null) return
        // Coalesce the burst of callbacks a handover produces and never restart
        // more than once per 15 s, otherwise the TUN is torn down repeatedly.
        if (restartScheduled) return
        val sinceLast = SystemClock.elapsedRealtime() - lastRestartAt
        if (sinceLast < 15_000) return
        restartScheduled = true
        handler.removeCallbacks(restartRunnable)
        handler.postDelayed(restartRunnable, 2500)
    }

    override fun onRevoke() {
        closeTunnel()
        notifyState(false, null)
        stopSelf()
    }

    override fun onDestroy() {
        handler.removeCallbacks(ticker)
        handler.removeCallbacks(restartRunnable)
        networkCallback?.let {
            runCatching {
                getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(it)
            }
        }
        networkCallback = null
        closeTunnel()
        pingExecutor.shutdownNow()
        super.onDestroy()
    }

    /** Reports a startup failure to the app and drops the notification. */
    private fun fail(message: String) {
        Log.w(LOG_TAG, "fail: $message (mode=$perAppMode pkgs=${perAppPackages.size})")
        errorText = message
        notifyState(false, message)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun notifyState(running: Boolean, error: String?) {
        handler.post { stateListener?.invoke(running, error) }
    }

    /** TCP connect time to the VLESS server. This app is excluded from its own VPN. */
    private fun measurePing() {
        if (pinging || serverHost.isEmpty()) return
        pinging = true
        lastPingAt = SystemClock.elapsedRealtime()
        val host = serverHost
        val port = serverPort
        runCatching {
            pingExecutor.execute {
                val ms = runCatching {
                    val t0 = SystemClock.elapsedRealtime()
                    Socket().use { it.connect(InetSocketAddress(host, port), 3000) }
                    (SystemClock.elapsedRealtime() - t0).toInt().coerceAtLeast(1)
                }.getOrDefault(-1)
                handler.post {
                    pingMs = ms
                    pinging = false
                }
            }
        }.onFailure { pinging = false }
    }

    /** Saves the active config so the Quick Settings tile can reconnect alone. */
    private fun persistForTile() {
        getSharedPreferences(PREFS, MODE_PRIVATE)
            .edit()
            .putString(EXTRA_CONFIG, config)
            .putString(EXTRA_NAME, serverName)
            .putInt(EXTRA_PING, pingMs)
            .putInt(EXTRA_MTU, mtu)
            .putString(EXTRA_HOST, serverHost)
            .putInt(EXTRA_PORT, serverPort)
            .putString("per_app_mode", perAppMode)
            .putStringSet("per_app_packages", perAppPackages.toSet())
            .apply()
    }

    private fun refreshTile() {
        runCatching {
            TileService.requestListeningState(
                this,
                ComponentName(this, VpnTileService::class.java),
            )
        }
        runCatching { VisionWidgetProvider.updateAll(this) }
    }

    /** Mirrors the live rate into prefs and repaints the 4x1 widget. */
    private var lastPublishedAt = 0L
    private fun publishSpeeds() {
        val now = SystemClock.elapsedRealtime()
        if (now - lastPublishedAt < 1000) return
        lastPublishedAt = now
        getSharedPreferences(PREFS, MODE_PRIVATE)
            .edit()
            .putFloat("down_bps", downBps.toFloat())
            .putFloat("up_bps", upBps.toFloat())
            .apply()
        runCatching { VisionWidgetWideProvider.updateSpeeds(this) }
    }

    private fun closeTunnel() {
        isActive = false
        refreshTile()
        handler.removeCallbacks(ticker)
        handler.removeCallbacks(restartRunnable)
        restartScheduled = false
        lastNetwork = null
        runCatching { nativeStop() }
        runCatching { pfd?.close() }
        pfd = null
    }

    /** Bytes of this app's own sockets = the encrypted traffic to the VLESS server. */
    private fun rxBytes(): Long {
        val uid = TrafficStats.getUidRxBytes(Process.myUid())
        return if (uid != TrafficStats.UNSUPPORTED.toLong()) uid else TrafficStats.getTotalRxBytes().coerceAtLeast(0)
    }

    private fun txBytes(): Long {
        val uid = TrafficStats.getUidTxBytes(Process.myUid())
        return if (uid != TrafficStats.UNSUPPORTED.toLong()) uid else TrafficStats.getTotalTxBytes().coerceAtLeast(0)
    }

    private fun sampleSpeed() {
        val now = SystemClock.elapsedRealtime()
        val rx = rxBytes()
        val tx = txBytes()
        val dt = ((now - lastSampleAt).coerceAtLeast(1)) / 1000.0
        downBps = (rx - lastRx).coerceAtLeast(0) * 8 / dt
        upBps = (tx - lastTx).coerceAtLeast(0) * 8 / dt
        lastRx = rx
        lastTx = tx
        lastSampleAt = now
    }

    private fun uptime(): String {
        val s = ((SystemClock.elapsedRealtime() - startedAt) / 1000).toInt().coerceAtLeast(0)
        return String.format(Locale.US, "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    private fun rate(bps: Double): String {
        val mbps = bps / 1_000_000
        return if (mbps >= 1) {
            String.format(Locale.US, "%.1f Мбит/с", mbps)
        } else {
            String.format(Locale.US, "%.0f Кбит/с", bps / 1000)
        }
    }

    private fun pingText(): String = if (pingMs > 0) "$pingMs мс" else "—"

    private fun buildNotification(): Notification {
        val line = errorText?.let { "Ошибка: $it" }
            ?: "Пинг ${pingText()} · ↓ ${rate(downBps)} · ↑ ${rate(upBps)}"
        val details = errorText?.let { "Ошибка: $it" } ?: listOf(
            "Сервер: $serverName",
            "Пинг: ${pingText()}",
            "Скорость: ↓ ${rate(downBps)}  ↑ ${rate(upBps)}",
            "Подключено: ${uptime()}",
        ).joinToString("\n")

        val stopIntent = stopAction()
        val stop = Notification.Action.Builder(
            android.graphics.drawable.Icon.createWithResource(this, android.R.drawable.ic_menu_close_clear_cancel),
            "Отключиться",
            stopIntent,
        ).build()

        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setContentTitle(serverName)
            .setContentText(line)
            .setStyle(Notification.BigTextStyle().bigText(details))
            .setWhen(startedWall)
            .setShowWhen(true)
            .setUsesChronometer(true)
            .addAction(stop)
            .setContentIntent(openAppAction())
            .setCategory(Notification.CATEGORY_SERVICE)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            .build()
    }

    private fun showForeground() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun updateNotification() {
        val manager = getSystemService(NotificationManager::class.java)
        manager.notify(NOTIFICATION_ID, buildNotification())
    }

    private fun stopAction(): PendingIntent {
        val intent = Intent(this, VlessVpnService::class.java).setAction(ACTION_STOP)
        return PendingIntent.getService(
            this, 1, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
    }

    private fun openAppAction(): PendingIntent {
        val intent = Intent(this, MainActivity::class.java)
        return PendingIntent.getActivity(
            this, 2, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
    }

    private fun ensureChannel() {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Vision VPN", NotificationManager.IMPORTANCE_LOW).apply {
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setShowBadge(false)
            }
        )
    }

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
        registerNetworkCallback()
    }

    companion object {
        const val ACTION_STOP = "dev.example.vpn.STOP"
        const val ACTION_RESTART = "dev.example.vpn.RESTART"
        const val EXTRA_CONFIG = "config"
        const val EXTRA_NAME = "name"
        const val EXTRA_PING = "ping"
        const val EXTRA_MTU = "mtu"
        const val EXTRA_HOST = "host"
        const val EXTRA_PORT = "port"
        const val EXTRA_FROM_TILE = "from_tile"
        const val LOG_TAG = "VlessVpn"
        const val EXTRA_PERAPP_MODE = "perapp_mode"
        const val EXTRA_PERAPP_PACKAGES = "perapp_packages"
        const val PREFS = "tile_state"
        private const val CHANNEL_ID = "vpn"
        private const val NOTIFICATION_ID = 1
        private const val PING_EVERY_MS = 5000L

        /** Called on the main thread: (running, error). Set by MainActivity. */
        var stateListener: ((Boolean, String?) -> Unit)? = null

        var perAppMode: String = "off"
        var perAppPackages: List<String> = emptyList()

        /** True while a tunnel is established; read by the Quick Settings tile. */
        @Volatile
        var isActive: Boolean = false

        init {
            System.loadLibrary("vpn_ffi")
        }

        @JvmStatic external fun nativeSetTunFd(fd: Int)

        /** Returns an error message, or null on success. */
        @JvmStatic external fun nativeStart(configJson: String): String?

        @JvmStatic external fun nativeStop()

        fun start(
            context: Context,
            configJson: String,
            name: String,
            ping: Int,
            mtu: Int,
            host: String,
            port: Int,
            fromTile: Boolean = false,
        ) {
            val intent = Intent(context, VlessVpnService::class.java)
                .putExtra(EXTRA_CONFIG, configJson)
                .putExtra(EXTRA_NAME, name)
                .putExtra(EXTRA_PING, ping)
                .putExtra(EXTRA_MTU, mtu)
                .putExtra(EXTRA_HOST, host)
                .putExtra(EXTRA_PORT, port)
                .putExtra(EXTRA_FROM_TILE, fromTile)
                .putExtra(EXTRA_PERAPP_MODE, perAppMode)
                .putStringArrayListExtra(
                    EXTRA_PERAPP_PACKAGES,
                    ArrayList(perAppPackages),
                )
            context.startForegroundService(intent)
        }

        fun restart(context: Context) {
            context.startService(
                Intent(context, VlessVpnService::class.java).setAction(ACTION_RESTART)
            )
        }

        fun stop(context: Context) {
            context.startService(
                Intent(context, VlessVpnService::class.java).setAction(ACTION_STOP)
            )
        }
    }
}
