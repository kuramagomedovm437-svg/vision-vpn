import Foundation
import WebKit

/// Bundled ad/tracker filter lists for the in-app WKWebView browser.
/// Mirrors `AdBlocker.kt` from the Android app:
/// - `adblock_hosts.txt`: domain suffixes
/// - `adblock_urls.txt`: URL substrings (video-ad manifests etc.)
/// - `adblock_cosmetic.txt`: `domain<TAB>css-selector`, `*` = any site
final class AdBlocker {
  static let shared = AdBlocker()

  private let lock = NSLock()
  private var loaded = false
  private var hosts = Set<String>()
  private var urlParts: [String] = []
  private var genericCss: [String] = []
  private var siteCss: [String: [String]] = [:]
  private var cssCache: [String: String] = [:]

  private func listURL(_ name: String) -> URL? {
    if let url = Bundle.main.url(forResource: name, withExtension: "txt") {
      return url
    }
    let base = Bundle.main.bundleURL
      .appendingPathComponent("Frameworks/App.framework/flutter_assets/assets")
    let url = base.appendingPathComponent("\(name).txt")
    return FileManager.default.fileExists(atPath: url.path) ? url : nil
  }

  private func readLines(_ name: String) -> [String] {
    guard let url = listURL(name),
      let text = try? String(contentsOf: url, encoding: .utf8)
    else { return [] }
    return text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).map(String.init)
  }

  private static func isExtendedSelector(_ selector: String) -> Bool {
    for marker in [
      ":-abp-", ":has-text(", ":xpath(", ":upward(", ":remove(", ":style(",
      ":contains(", ":matches-", "`",
    ] {
      if selector.contains(marker) { return true }
    }
    return false
  }

  func ensureLoaded() {
    lock.lock()
    defer { lock.unlock() }
    if loaded { return }

    var hostSet = Set<String>()
    for raw in readLines("adblock_hosts") {
      let line = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if !line.isEmpty && !line.hasPrefix("#") { hostSet.insert(line) }
    }
    var parts: [String] = []
    for raw in readLines("adblock_urls") {
      let line = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if !line.isEmpty && !line.hasPrefix("#") { parts.append(line) }
    }
    var generic: [String] = []
    var perSite: [String: [String]] = [:]
    for raw in readLines("adblock_cosmetic") {
      guard let tab = raw.firstIndex(of: "\t") else { continue }
      let domain = String(raw[raw.startIndex..<tab])
        .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      let selector = String(raw[raw.index(after: tab)...])
        .trimmingCharacters(in: .whitespacesAndNewlines)
      if domain.isEmpty || selector.isEmpty { continue }
      if Self.isExtendedSelector(selector) { continue }
      if domain == "*" {
        generic.append(selector)
      } else {
        perSite[domain, default: []].append(selector)
      }
    }
    hosts = hostSet
    urlParts = parts
    genericCss = generic
    siteCss = perSite
    cssCache.removeAll()
    loaded = true
    NSLog(
      "VisionAdBlock loaded hosts=%d urls=%d genericCss=%d siteCss=%d",
      hostSet.count, parts.count, generic.count, perSite.count)
  }

  private func hostOf(_ url: String) -> String {
    return URL(string: url)?.host?.lowercased() ?? ""
  }

  private func blockedHost(_ host: String) -> Bool {
    if host.isEmpty { return false }
    let labels = host.split(separator: ".")
    if labels.isEmpty { return false }
    for i in 0..<labels.count {
      if hosts.contains(labels[i...].joined(separator: ".")) { return true }
    }
    return false
  }

  func shouldBlock(_ url: String) -> Bool {
    ensureLoaded()
    let lower = url.lowercased()
    if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") { return false }
    if blockedHost(hostOf(lower)) { return true }
    for part in urlParts where lower.contains(part) { return true }
    return false
  }

  func isBlockedHost(_ url: String) -> Bool {
    ensureLoaded()
    let lower = url.lowercased()
    if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") { return false }
    return blockedHost(hostOf(lower))
  }

  private func renderCss(_ selectors: [String]) -> String {
    if selectors.isEmpty { return "" }
    var out = ""
    out.reserveCapacity(selectors.count * 48)
    for selector in selectors {
      out += selector + "{display:none !important;}\n"
    }
    return out
  }

  /// CSS that hides cosmetic-ad elements for the given page host.
  func cssForHost(_ host: String) -> String {
    ensureLoaded()
    let key = host.lowercased()
    lock.lock()
    defer { lock.unlock() }
    if let cached = cssCache[key] { return cached }
    var seen = Set<String>()
    var selectors: [String] = []
    for s in genericCss where seen.insert(s).inserted { selectors.append(s) }
    if !key.isEmpty {
      var labels = key.split(separator: ".").map(String.init)
      while !labels.isEmpty {
        let candidate = labels.joined(separator: ".")
        if let list = siteCss[candidate] {
          for s in list where seen.insert(s).inserted { selectors.append(s) }
        }
        labels.removeFirst()
      }
    }
    let css = renderCss(selectors)
    cssCache[key] = css
    return css
  }

  private static func regexEscape(_ text: String) -> String {
    var out = ""
    let special = Set("\\^$.*+?()[]{}|")
    for ch in text {
      if special.contains(ch) { out.append("\\") }
      out.append(ch)
    }
    return out
  }

  /// WebKit content blocker JSON: hosts as `if-domain` rules and URL parts as
  /// regexes. Compiled once at runtime and attached to the WKWebView.
  func contentBlockerJSON() -> String {
    ensureLoaded()
    lock.lock()
    let hostList = Array(hosts)
    let parts = urlParts
    lock.unlock()
    var rules: [[String: Any]] = []
    rules.reserveCapacity(hostList.count + parts.count)
    for host in hostList {
      rules.append([
        "trigger": ["url-filter": ".*", "if-domain": ["*" + host]],
        "action": ["type": "block"],
      ])
    }
    for part in parts {
      rules.append([
        "trigger": ["url-filter": Self.regexEscape(part)],
        "action": ["type": "block"],
      ])
    }
    guard let data = try? JSONSerialization.data(withJSONObject: rules),
      let json = String(data: data, encoding: .utf8)
    else { return "[]" }
    return json
  }
}
