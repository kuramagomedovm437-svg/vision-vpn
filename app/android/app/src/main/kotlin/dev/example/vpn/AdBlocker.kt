package dev.example.vpn

import android.content.Context
import android.net.Uri
import android.util.Log
import java.util.concurrent.ConcurrentHashMap

/**
 * Bundled ad/tracker filter lists for the in-app browser.
 *
 * - `adblock_hosts.txt`: domain suffixes (AdGuard Base ad servers + RU AdvBlock)
 * - `adblock_urls.txt`: URL substrings for video-ad manifests/requests
 * - `adblock_cosmetic.txt`: `domain<TAB>css-selector` rules, `*` = any site
 *
 * Everything is loaded once from APK assets; `shouldBlock` is called from
 * WebView's background request thread and therefore thread-safe.
 */
object AdBlocker {
    private val lock = Any()
    @Volatile
    private var loaded = false

    private var hosts: Set<String> = emptySet()
    private var urlParts: List<String> = emptyList()
    private var genericCss: List<String> = emptyList()
    private var siteCss: Map<String, List<String>> = emptyMap()
    private val cssCache = ConcurrentHashMap<String, String>()

    fun ensureLoaded(context: Context) {
        if (loaded) return
        synchronized(lock) {
            if (loaded) return
            val assets = context.applicationContext.assets

            val hostSet = HashSet<String>(4096)
            assets.open("adblock_hosts.txt").bufferedReader().useLines { lines ->
                lines.forEach { raw ->
                    val line = raw.trim().lowercase()
                    if (line.isNotEmpty() && !line.startsWith("#")) hostSet.add(line)
                }
            }

            val urls = ArrayList<String>(64)
            assets.open("adblock_urls.txt").bufferedReader().useLines { lines ->
                lines.forEach { raw ->
                    val line = raw.trim().lowercase()
                    if (line.isNotEmpty() && !line.startsWith("#")) urls.add(line)
                }
            }

            val generic = ArrayList<String>(1024)
            val perSite = HashMap<String, MutableList<String>>(8192)
            assets.open("adblock_cosmetic.txt").bufferedReader().useLines { lines ->
                lines.forEach { raw ->
                    val tab = raw.indexOf('\t')
                    if (tab <= 0) return@forEach
                    val domain = raw.substring(0, tab).trim().lowercase()
                    val selector = raw.substring(tab + 1).trim()
                    if (domain.isEmpty() || selector.isEmpty()) return@forEach
                    // Rules with ABP-extended syntax are not valid CSS.
                    if (selector.contains(":-abp-") ||
                        selector.contains(":has-text(") ||
                        selector.contains(":xpath(") ||
                        selector.contains(":upward(") ||
                        selector.contains(":remove(") ||
                        selector.contains(":style(") ||
                        selector.contains(":contains(") ||
                        selector.contains(":matches-") ||
                        selector.contains('`')
                    ) {
                        return@forEach
                    }
                    if (domain == "*") {
                        generic.add(selector)
                    } else {
                        perSite.getOrPut(domain) { ArrayList(16) }.add(selector)
                    }
                }
            }

            hosts = hostSet
            urlParts = urls
            genericCss = generic
            siteCss = perSite
            cssCache.clear()
            loaded = true
            Log.d(
                "VisionAdBlock",
                "loaded hosts=${hostSet.size} urls=${urls.size} " +
                    "genericCss=${generic.size} siteCss=${perSite.size}",
            )
        }
    }

    private fun hostOf(url: String): String =
        runCatching { Uri.parse(url).host }.getOrNull()?.lowercase().orEmpty()

    private fun matchesHost(host: String, domain: String): Boolean =
        host == domain || host.endsWith(".$domain")

    private fun blockedHost(host: String): Boolean {
        if (host.isEmpty()) return false
        if (hosts.contains(host)) return true
        var idx = host.indexOf('.')
        while (idx > 0) {
            if (hosts.contains(host.substring(idx + 1))) return true
            idx = host.indexOf('.', idx + 1)
        }
        return false
    }

    fun isBlockedHost(context: Context, url: String): Boolean {
        ensureLoaded(context)
        val lower = url.lowercase()
        if (!lower.startsWith("http://") && !lower.startsWith("https://")) return false
        return blockedHost(hostOf(url))
    }

    /** True when a subresource request should be answered with an empty body. */
    fun shouldBlock(context: Context, url: String): Boolean {
        ensureLoaded(context)
        val lower = url.lowercase()
        if (!lower.startsWith("http://") && !lower.startsWith("https://")) return false
        if (blockedHost(hostOf(url))) return true
        for (part in urlParts) {
            if (lower.contains(part)) return true
        }
        return false
    }

    private fun renderCss(selectors: List<String>): String {
        if (selectors.isEmpty()) return ""
        val sb = StringBuilder(selectors.size * 48)
        for (selector in selectors) {
            sb.append(selector).append("{display:none !important;}\n")
        }
        return sb.toString()
    }

    /** CSS that hides cosmetic-ad elements for the given page host. */
    fun cssForHost(context: Context, host: String): String {
        ensureLoaded(context)
        val key = host.lowercase()
        cssCache[key]?.let { return it }
        val selectors = LinkedHashSet<String>(genericCss.size + 64)
        selectors.addAll(genericCss)
        if (key.isNotEmpty()) {
            var candidate = key
            while (true) {
                siteCss[candidate]?.let { selectors.addAll(it) }
                val dot = candidate.indexOf('.')
                if (dot <= 0) break
                candidate = candidate.substring(dot + 1)
            }
        }
        val css = renderCss(selectors.toList())
        cssCache[key] = css
        return css
    }
}
