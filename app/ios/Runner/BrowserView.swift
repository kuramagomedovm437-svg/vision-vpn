import Flutter
import UIKit
import WebKit

final class BrowserViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return BrowserPlatformView(
      frame: frame,
      viewId: viewId,
      args: args as? [String: Any],
      messenger: messenger)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

/// Native WKWebView used by the Flutter "Браузер" tab on iOS.
/// Channel: `dev.example.vpn/browser_<viewId>` with methods load/back/forward/
/// reload/stop/setProxy and events state/progress/title/error.
final class BrowserPlatformView: NSObject, FlutterPlatformView, WKNavigationDelegate {
  private let container: UIView
  private let webView: WKWebView
  private let channel: FlutterMethodChannel
  private let startUrl: String
  private var started = false
  private var ruleListInstalled = false
  private var startRequested = false

  init(
    frame: CGRect,
    viewId: Int64,
    args: [String: Any]?,
    messenger: FlutterBinaryMessenger
  ) {
    let urlString = (args?["startUrl"] as? String) ?? "https://m.youtube.com"
    self.startUrl = urlString
    self.container = UIView(frame: frame)
    self.container.backgroundColor = .black
    self.container.autoresizingMask = [.flexibleWidth, .flexibleHeight]

    let config = WKWebViewConfiguration()
    config.allowsInlineMediaPlayback = true
    config.mediaTypesRequiringUserActionForPlayback = []

    // Generic cosmetic rules as a document-start/end style injection. Site
    // specific rules are injected in didFinish (host is known only then).
    AdBlocker.shared.ensureLoaded()
    let genericCss = AdBlocker.shared.cssForHost("")
    if !genericCss.isEmpty {
      let literal = BrowserPlatformView.jsStringLiteral(genericCss)
      let source = """
        (function(){
          try {
            if (window.top !== window) return;
            if (document.getElementById('vision-adblock-generic')) return;
            var s = document.createElement('style');
            s.id = 'vision-adblock-generic';
            s.textContent = \(literal);
            (document.head || document.documentElement).appendChild(s);
          } catch (e) {}
        })();
        """
      config.userContentController.addUserScript(
        WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    }

    let web = WKWebView(frame: self.container.bounds, configuration: config)
    web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    web.allowsBackForwardNavigationGestures = true
    web.backgroundColor = .black
    web.isOpaque = false
    self.webView = web
    self.container.addSubview(web)

    self.channel = FlutterMethodChannel(
      name: "dev.example.vpn/browser_\(viewId)", binaryMessenger: messenger)
    super.init()
    web.navigationDelegate = self
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }

    // Compile the host/URL blocker and attach it before the first load.
    let json = AdBlocker.shared.contentBlockerJSON()
    WKContentRuleListStore.default().compileContentRuleList(
      forIdentifier: "vision-adblock-v1", encodedContentRuleList: json
    ) { [weak self] list, error in
      DispatchQueue.main.async {
        guard let self = self else { return }
        if let list = list {
          self.webView.configuration.userContentController.add(list)
          self.ruleListInstalled = true
        } else if let error = error {
          NSLog("VisionBrowser rule list compile failed: %@", error.localizedDescription)
        }
        self.loadStartIfNeeded()
      }
    }
    // Safety net: load even if compilation hangs.
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
      self?.loadStartIfNeeded()
    }
  }

  func view() -> UIView { return container }

  private func loadStartIfNeeded() {
    if started { return }
    started = true
    let urlString = normalize(startUrl)
    guard let url = URL(string: urlString) else { return }
    webView.load(URLRequest(url: url))
  }

  private func normalize(_ raw: String) -> String {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty { return "https://m.youtube.com" }
    if text.contains("://") { return text }
    if text.contains(" ") || !text.contains(".") {
      var comps = URLComponents(string: "https://www.google.com/search")
      comps?.queryItems = [URLQueryItem(name: "q", value: text)]
      return comps?.url?.absoluteString ?? text
    }
    return "https://" + text
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "load":
      guard let raw = call.arguments as? String,
        let url = URL(string: normalize(raw))
      else {
        result(nil)
        return
      }
      started = true
      webView.load(URLRequest(url: url))
      result(nil)
    case "back":
      if webView.canGoBack { webView.goBack() }
      result(nil)
    case "forward":
      if webView.canGoForward { webView.goForward() }
      result(nil)
    case "reload":
      webView.reload()
      result(nil)
    case "stop":
      webView.stopLoading()
      result(nil)
    case "setProxy":
      // iOS routes the whole app through the system VPN tunnel, so the
      // WebView needs no per-view proxy override.
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func sendState() {
    var args: [String: Any] = [
      "url": webView.url?.absoluteString ?? startUrl,
      "title": webView.title ?? "",
      "progress": Double(webView.estimatedProgress),
      "canGoBack": webView.canGoBack,
      "canGoForward": webView.canGoForward,
    ]
    if webView.estimatedProgress >= 1 { args["progress"] = 1.0 }
    channel.invokeMethod("state", arguments: args)
    channel.invokeMethod("progress", arguments: ["value": Double(webView.estimatedProgress)])
  }

  private static func jsStringLiteral(_ text: String) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: [text], options: []),
      let arr = String(data: data, encoding: .utf8), arr.count >= 2
    else { return "\"\"" }
    return String(arr.dropFirst().dropLast())
  }

  private func injectCosmeticCss() {
    let host = webView.url?.host ?? ""
    let css = AdBlocker.shared.cssForHost(host)
    if css.isEmpty { return }
    let literal = BrowserPlatformView.jsStringLiteral(css)
    let script = """
      (function(){
        try {
          var old = document.getElementById('vision-adblock-site');
          if (old) old.remove();
          var s = document.createElement('style');
          s.id = 'vision-adblock-site';
          s.textContent = \(literal);
          (document.head || document.documentElement).appendChild(s);
        } catch (e) {}
      })();
      """
    webView.evaluateJavaScript(script, completionHandler: nil)
  }

  // MARK: - WKNavigationDelegate

  func webView(
    _ webView: WKWebView,
    decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    if let url = navigationAction.request.url?.absoluteString,
      AdBlocker.shared.shouldBlock(url)
    {
      if navigationAction.targetFrame?.isMainFrame ?? true {
        channel.invokeMethod("error", arguments: "Заблокировано AdBlock: \(url)")
      }
      decisionHandler(.cancel)
      return
    }
    decisionHandler(.allow)
  }

  func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
    channel.invokeMethod("progress", arguments: ["value": 0.1])
    sendState()
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    injectCosmeticCss()
    channel.invokeMethod("title", arguments: webView.title ?? "")
    sendState()
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    if (error as NSError).code == NSURLErrorCancelled { return }
    channel.invokeMethod("error", arguments: error.localizedDescription)
    sendState()
  }

  func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    if (error as NSError).code == NSURLErrorCancelled { return }
    channel.invokeMethod("error", arguments: error.localizedDescription)
    sendState()
  }
}
