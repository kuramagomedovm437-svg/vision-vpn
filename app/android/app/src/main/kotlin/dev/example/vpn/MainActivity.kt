package dev.example.vpn

import android.Manifest
import android.app.Activity
import android.app.AppOpsManager
import android.app.usage.NetworkStats
import android.app.usage.NetworkStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import android.os.Process
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingConfig: String? = null
    private var pendingName: String = "VLESS"
    private var pendingPing: Int = -1
    private var pendingMtu: Int = 1500
    private var pendingHost: String = ""
    private var pendingPort: Int = 443
    private var pendingPerAppMode: String = "off"
    private var pendingPerAppPackages: List<String> = emptyList()
    private var channel: MethodChannel? = null
    private var pendingDeepLink: String? = null
    private var pendingQuickStart = false
    private var pendingSpeedTest = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleDeepLink(intent)
        pendingQuickStart = intent?.getBooleanExtra(EXTRA_QUICK_START, false) == true
        pendingSpeedTest = intent?.getBooleanExtra(EXTRA_SPEED_TEST, false) == true
        // Android 13+: without this permission the VPN notification is not shown.
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIF)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        VlessVpnService.stateListener = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        flutterEngine.platformViewsController.registry.registerViewFactory(
            "dev.example.vpn/browser",
            BrowserViewFactory(flutterEngine.dartExecutor.binaryMessenger),
        )

        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vpn/service")
        // Lets the UI follow the service (e.g. "Отключиться" pressed in the notification).
        VlessVpnService.stateListener = { running, error ->
            channel?.invokeMethod("state", mapOf("running" to running, "error" to error))
        }
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val config = call.argument<String>("config")
                    if (config == null) {
                        result.error("bad_args", "config is required", null)
                    } else {
                        startWithConsent(
                            config,
                            call.argument<String>("name") ?: "VLESS",
                            call.argument<Int>("ping") ?: -1,
                            call.argument<Int>("mtu") ?: 1500,
                            call.argument<String>("host") ?: "",
                            call.argument<Int>("port") ?: 443,
                            call.argument<String>("perAppMode") ?: "off",
                            call.argument<List<String>>("perAppPackages") ?: emptyList(),
                        )
                        result.success(null)
                    }
                }
                "stop" -> {
                    VlessVpnService.stop(this)
                    result.success(null)
                }
                "restart" -> {
                    VlessVpnService.restart(this)
                    result.success(null)
                }
                "deepLink" -> {
                    result.success(pendingDeepLink)
                    pendingDeepLink = null
                }
                "quickStart" -> {
                    result.success(pendingQuickStart)
                    pendingQuickStart = false
                }
                "speedTest" -> {
                    result.success(pendingSpeedTest)
                    pendingSpeedTest = false
                }
                "apps.list" -> result.success(installedApps())
                "usageAccess" -> result.success(hasUsageAccess())
                "usageSettings" -> {
                    runCatching { startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)) }
                    result.success(null)
                }
                "usageStats" -> {
                    val days = call.argument<Int>("days") ?: 1
                    result.success(usageStats(days))
                }
                "openVpnSettings" -> {
                    val intent = Intent(Settings.ACTION_VPN_SETTINGS)
                    if (intent.resolveActivity(packageManager) == null) {
                        intent.action = Settings.ACTION_SETTINGS
                    }
                    runCatching { startActivity(intent) }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleDeepLink(intent)
        if (intent.getBooleanExtra(EXTRA_QUICK_START, false)) {
            pendingQuickStart = true
            channel?.invokeMethod("quickStart", null)
        }
        if (intent.getBooleanExtra(EXTRA_SPEED_TEST, false)) {
            pendingSpeedTest = true
            channel?.invokeMethod("speedTest", null)
        }
    }

    /// `vpnclient://add?url=https%3A%2F%2F...` — subscription imported from a
    /// browser or another app. The link is kept until Dart asks for it, so a
    /// cold start does not lose the intent.
    private fun handleDeepLink(intent: Intent?) {
        val data = intent?.data ?: return
        if (data.scheme != "vpnclient") return
        val url = data.getQueryParameter("url") ?: intent.getStringExtra("url")
        if (url.isNullOrBlank()) return
        pendingDeepLink = url
        channel?.invokeMethod("deepLink", mapOf("url" to url))
    }

    private fun startWithConsent(
        config: String,
        name: String,
        ping: Int,
        mtu: Int,
        host: String,
        port: Int,
        perAppMode: String = "off",
        perAppPackages: List<String> = emptyList(),
    ) {
        VlessVpnService.perAppMode = perAppMode
        VlessVpnService.perAppPackages = perAppPackages
        val consent: Intent? = VpnService.prepare(this)
        if (consent == null) {
            VlessVpnService.start(this, config, name, ping, mtu, host, port)
        } else {
            pendingConfig = config
            pendingName = name
            pendingPing = ping
            pendingMtu = mtu
            pendingHost = host
            pendingPort = port
            pendingPerAppMode = perAppMode
            pendingPerAppPackages = perAppPackages
            startActivityForResult(consent, REQUEST_VPN)
        }
    }

    /** Usage Access is a special app-op, so it has no runtime dialog. */
    private fun hasUsageAccess(): Boolean {
        val ops = getSystemService(AppOpsManager::class.java) ?: return false
        val mode = ops.checkOpNoThrow(
            AppOpsManager.OPSTR_GET_USAGE_STATS,
            Process.myUid(),
            packageName,
        )
        return mode == AppOpsManager.MODE_ALLOWED
    }

    /** Per-app traffic for the last [days] days from Android's own counters. */
    private fun usageStats(days: Int): List<Map<String, Any>> {
        if (!hasUsageAccess()) return emptyList()
        val manager = getSystemService(NetworkStatsManager::class.java) ?: return emptyList()
        val end = System.currentTimeMillis()
        val start = end - days.coerceIn(1, 30) * 24L * 60L * 60L * 1000L
        val byUid = HashMap<Int, LongArray>()
        for (type in intArrayOf(
            ConnectivityManager.TYPE_WIFI,
            ConnectivityManager.TYPE_MOBILE,
        )) {
            try {
                val stats = manager.queryDetails(type, null, start, end)
                val bucket = NetworkStats.Bucket()
                while (stats.hasNextBucket()) {
                    stats.getNextBucket(bucket)
                    val entry = byUid.getOrPut(bucket.uid) { LongArray(2) }
                    entry[0] += bucket.rxBytes
                    entry[1] += bucket.txBytes
                }
                stats.close()
            } catch (_: Exception) {
                // A type can be unavailable (no SIM, Wi-Fi off); keep the other.
            }
        }
        val pm = packageManager
        val rows = ArrayList<Map<String, Any>>()
        for ((uid, bytes) in byUid) {
            if (bytes[0] + bytes[1] <= 0) continue
            val pkg = pm.getPackagesForUid(uid)?.firstOrNull() ?: continue
            val label = try {
                pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
            } catch (_: Exception) {
                pkg
            }
            rows.add(
                mapOf(
                    "package" to pkg,
                    "label" to label,
                    "rx" to bytes[0],
                    "tx" to bytes[1],
                ),
            )
        }
        return rows
    }

    /** Apps for the per-app VPN picker: all user apps plus launchable system
     *  apps, sorted by label. QUERY_ALL_PACKAGES in the manifest lifts the
     *  Android 11+ package-visibility filter that hid most of them. */
    private fun installedApps(): List<Map<String, String>> {
        val pm = packageManager
        val launchable = pm.queryIntentActivities(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER),
            0,
        ).mapNotNull { it.activityInfo?.packageName }.toHashSet()

        return pm.getInstalledApplications(PackageManager.GET_META_DATA)
            .asSequence()
            .filter { it.packageName != packageName }
            .filter { it.packageName != "android" }
            .filter { info ->
                val system = (info.flags and ApplicationInfo.FLAG_SYSTEM) != 0
                !system || launchable.contains(info.packageName)
            }
            .map { info ->
                mapOf(
                    "label" to pm.getApplicationLabel(info).toString(),
                    "package" to info.packageName,
                )
            }
            .distinctBy { it["package"] }
            .sortedBy { it["label"]?.lowercase() }
            .toList()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_VPN) {
            val config = pendingConfig
            pendingConfig = null
            if (resultCode == Activity.RESULT_OK && config != null) {
                VlessVpnService.perAppMode = pendingPerAppMode
                VlessVpnService.perAppPackages = pendingPerAppPackages
                VlessVpnService.start(
                    this, config, pendingName, pendingPing, pendingMtu, pendingHost, pendingPort,
                )
            } else {
                channel?.invokeMethod(
                    "state",
                    mapOf("running" to false, "error" to "Разрешение на VPN не выдано"),
                )
            }
        }
    }

    companion object {
        private const val REQUEST_VPN = 1001
        private const val REQUEST_NOTIF = 1002
        const val EXTRA_QUICK_START = "quickStart"
        const val EXTRA_SPEED_TEST = "speedTest"

        /** Used by the 4x1 widget: the measurement needs the Rust engine. */
        fun openForSpeedTest(context: Context) {
            val intent = Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .putExtra(EXTRA_SPEED_TEST, true)
            context.startActivity(intent)
        }
    }
}
