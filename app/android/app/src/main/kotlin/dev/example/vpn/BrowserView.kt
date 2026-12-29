package dev.example.vpn

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.ProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebViewFeature
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.util.concurrent.Executor

private const val TAG = "VisionAdBlock"

/** Creates the embedded WebView for the «Браузер» tab. */
class BrowserViewFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        @Suppress("UNCHECKED_CAST")
        val params = args as? Map<String, Any?> ?: emptyMap()
        return BrowserView(context, messenger, viewId, params)
    }
}

/**
 * WebView with the bundled ad filters applied: blocked subresource requests
 * are answered with an empty body, ad frames/pop-ups are stopped, and cosmetic
 * CSS is injected on every page commit.
 */
class BrowserView(
    context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    params: Map<String, Any?>,
) : PlatformView {
    private val appContext = context.applicationContext
    private val web = WebView(context)
    private val channel = MethodChannel(messenger, "dev.example.vpn/browser_$viewId")
    private var lastUrl: String = params["startUrl"] as? String ?: "https://www.google.com/"
    private var lastTitle: String = ""
    private var lastProgress: Int = 0
    private val mainHandler = Handler(Looper.getMainLooper())
    private val mainExecutor = Executor { command -> mainHandler.post(command) }
    private var proxyEnabled = false
    private var blockedCount = 0

    init {
        AdBlocker.ensureLoaded(appContext)

        @SuppressLint("SetJavaScriptEnabled")
        with(web.settings) {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = true
            mediaPlaybackRequiresUserGesture = false
            useWideViewPort = true
            loadWithOverviewMode = true
            setSupportMultipleWindows(false)
            javaScriptCanOpenWindowsAutomatically = false
            mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
        }
        CookieManager.getInstance().apply {
            setAcceptCookie(true)
            setAcceptThirdPartyCookies(web, true)
        }

        web.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(
                view: WebView?,
                request: WebResourceRequest?,
            ): WebResourceResponse? {
                if (request == null || request.isForMainFrame) return null
                val url = request.url?.toString() ?: return null
                if (!AdBlocker.shouldBlock(appContext, url)) return null
                blockedCount++
                if (blockedCount <= 40) Log.d(TAG, "blocked request: $url")
                return WebResourceResponse(
                    "text/plain",
                    "utf-8",
                    ByteArrayInputStream(ByteArray(0)),
                )
            }

            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: WebResourceRequest?,
            ): Boolean {
                val uri = request?.url ?: return false
                val scheme = uri.scheme?.lowercase()
                if (scheme == "http" || scheme == "https") {
                    // Consume navigations to known ad servers (pop-unders etc.).
                    return AdBlocker.isBlockedHost(appContext, uri.toString())
                }
                openExternal(uri)
                return true
            }

            override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                if (!url.isNullOrBlank()) lastUrl = url
                lastProgress = 0
                channel.invokeMethod("progress", mapOf("value" to 0))
                notifyState()
            }

            override fun onPageCommitVisible(view: WebView?, url: String?) {
                injectCosmetic(url)
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                if (!url.isNullOrBlank()) lastUrl = url
                injectCosmetic(url)
                lastProgress = 100
                channel.invokeMethod("progress", mapOf("value" to 100))
                notifyState()
            }

            override fun doUpdateVisitedHistory(view: WebView?, url: String?, isReload: Boolean) {
                if (!url.isNullOrBlank()) lastUrl = url
                notifyState()
            }

            override fun onReceivedError(
                view: WebView?,
                request: WebResourceRequest?,
                error: WebResourceError?,
            ) {
                if (request?.isForMainFrame != true) return
                channel.invokeMethod(
                    "error",
                    mapOf("text" to (error?.description?.toString() ?: "Страница недоступна")),
                )
                notifyState()
            }
        }

        web.webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView?, newProgress: Int) {
                lastProgress = newProgress
                channel.invokeMethod("progress", mapOf("value" to newProgress))
            }

            override fun onReceivedTitle(view: WebView?, title: String?) {
                lastTitle = title.orEmpty()
                notifyState()
            }
        }

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "load" -> {
                    val url = call.argument<String>("url")
                    if (!url.isNullOrBlank()) web.loadUrl(url)
                    result.success(null)
                }
                "back" -> {
                    if (web.canGoBack()) web.goBack()
                    result.success(null)
                }
                "forward" -> {
                    if (web.canGoForward()) web.goForward()
                    result.success(null)
                }
                "reload" -> {
                    web.reload()
                    result.success(null)
                }
                "stop" -> {
                    web.stopLoading()
                    result.success(null)
                }
                "setProxy" -> {
                    val args = call.arguments as? Map<*, *>
                    val host = args?.get("host") as? String
                    val port = (args?.get("port") as? Number)?.toInt() ?: 0
                    applyProxy(host, port)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        web.loadUrl(lastUrl)
    }

    private fun injectCosmetic(url: String?) {
        val host = runCatching { Uri.parse(url.orEmpty()).host }.getOrNull().orEmpty()
        val css = AdBlocker.cssForHost(appContext, host)
        Log.d(TAG, "inject cosmetic host=$host bytes=${css.length}")
        val script = "(function(){" +
            "var s=document.getElementById('__vision_adblock');" +
            "if(!s){s=document.createElement('style');s.id='__vision_adblock';" +
            "(document.head||document.documentElement).appendChild(s);}" +
            "s.textContent=" + JSONObject.quote(css) + ";" +
            "})()"
        web.evaluateJavascript(script, null)
    }

    /**
     * While the VPN is running the app's own UID is excluded from the tunnel
     * (so the engine does not loop); route the WebView through sing-box's
     * loopback mixed inbound instead, which enters the tunnel from the engine.
     */
    private fun applyProxy(host: String?, port: Int) {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
            Log.w(TAG, "PROXY_OVERRIDE not supported by WebView")
            return
        }
        try {
            val controller = ProxyController.getInstance()
            if (host.isNullOrBlank() || port <= 0) {
                if (proxyEnabled) {
                    controller.clearProxyOverride(mainExecutor) {
                        Log.d(TAG, "proxy override cleared")
                    }
                }
                proxyEnabled = false
            } else {
                val config = ProxyConfig.Builder()
                    .addProxyRule("$host:$port")
                    .build()
                controller.setProxyOverride(config, mainExecutor) {
                    Log.d(TAG, "proxy override set to $host:$port")
                }
                proxyEnabled = true
            }
        } catch (e: Exception) {
            Log.w(TAG, "applyProxy failed: ${e.message}")
        }
    }

    private fun notifyState() {
        channel.invokeMethod(
            "state",
            mapOf(
                "url" to (web.url ?: lastUrl),
                "title" to (web.title ?: lastTitle),
                "canGoBack" to web.canGoBack(),
                "canGoForward" to web.canGoForward(),
                "progress" to lastProgress,
            ),
        )
    }

    private fun openExternal(uri: Uri) {
        try {
            val intent = if (uri.scheme == "intent") {
                Intent.parseUri(uri.toString(), Intent.URI_INTENT_SCHEME)
            } else {
                Intent(Intent.ACTION_VIEW, uri)
            }
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            appContext.startActivity(intent)
        } catch (_: Exception) {
            // No handler for this scheme (tg:// on a device without Telegram etc.).
        }
    }

    override fun getView(): View = web

    override fun dispose() {
        runCatching { channel.setMethodCallHandler(null) }
        runCatching {
            web.stopLoading()
            web.loadUrl("about:blank")
            web.removeAllViews()
            web.destroy()
        }
    }
}
