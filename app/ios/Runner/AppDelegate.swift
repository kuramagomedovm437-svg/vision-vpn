import Flutter
import Foundation
import NetworkExtension
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private static let channelName = "vpn/service"
  private static let providerBundleId = "dev.example.vpnApp.PacketTunnel"

  private var engineChannel: FlutterMethodChannel?
  private var tunnelManager: NETunnelProviderManager?
  private var statusObserver: NSObjectProtocol?
  private var startAttemptAt: Date?
  private var darwinObserverToken: UUID?
  private var observedConnection: NEVPNConnection?
  private var lastLoggedStatus: NEVPNStatus?
  private var startFailureTimer: DispatchWorkItem?
  private var refreshWorkItem: DispatchWorkItem?
  private var isStartingTunnel = false
  private var sawStartTransition = false
  private var lastStateSig: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()
    let channel = FlutterMethodChannel(name: AppDelegate.channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    engineChannel = channel

    if let browserRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "VisionBrowser") {
      browserRegistrar.register(
        BrowserViewFactory(messenger: browserRegistrar.messenger()),
        withId: "dev.example.vpn/browser")
    }

    loadExistingManager()
    setupSharedIntegration()
    VpnLog.info("APP", "App started, \(SharedVpnState.snapshotForLog())")
  }

  // MARK: - App Group / Control Center integration

  private func setupSharedIntegration() {
    darwinObserverToken = DarwinCenter.shared.observe(VpnSharedConfig.stateChangedNotification) {
      [weak self] in
      // Coalesce bursts: a single start/stop can emit profile + status + logs.
      DispatchQueue.main.async {
        guard let self = self else { return }
        self.refreshWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.refreshFromSystem() }
        self.refreshWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: item)
      }
    }
  }

  /// Called after the Control Center widget or the PacketTunnel extension wrote
  /// shared state. It only observes the connection and asks WidgetKit to redraw;
  /// it must never synthesize a status, because that used to overwrite the real
  /// extension error with a stale "disconnected".
  private func refreshFromSystem() {
    loadExistingManager { manager in
      guard let manager = manager else { return }
      self.observe(manager, emit: !self.isStartingTunnel)
      SharedVpnState.reloadSystemControls()
    }
  }

  // MARK: - Method channel

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      guard let args = call.arguments as? [String: Any] else {
        result(FlutterError(code: "bad_args", message: "start expects a map", details: nil))
        return
      }
      startTunnel(args, result: result)
    case "stop":
      stopTunnel(result: result)
    case "restart":
      restartTunnel(result: result)
    case "status":
      loadExistingManager { [weak self] manager in
        let active = self?.isActive(manager?.connection.status)
        result(active)
      }
    case "traffic":
      sendProvider(["cmd": "traffic"]) { data in
        if let data = data,
          let raw = try? JSONSerialization.jsonObject(with: data),
          let obj = raw as? [String: Any]
        {
          result(obj)
        } else {
          result(nil)
        }
      }
    case "probe":
      sendProvider(["cmd": "probe"]) { data in
        var ok = false
        if let data = data,
          let raw = try? JSONSerialization.jsonObject(with: data),
          let obj = raw as? [String: Any]
        {
          ok = (obj["ok"] as? Bool) ?? false
        }
        result(ok)
      }
    case "logs":
      let args = call.arguments as? [String: Any]
      let lines = (args?["lines"] as? Int) ?? 40
      sendProvider(["cmd": "logs", "lines": lines]) { data in
        if let data = data, let text = String(data: data, encoding: .utf8) {
          result(text)
        } else {
          result("")
        }
      }
    case "quickStart":
      // One-shot launch flag is not used on iOS (no Quick Settings tile).
      result(false)
    case "externalIp":
      fetchExternalIp { ip in result(ip) }
    case "speedTest":
      runSpeedTest { mbps in
        if let mbps = mbps {
          result(mbps)
        } else {
          result(
            FlutterError(
              code: "speed", message: "Не удалось измерить скорость", details: nil))
        }
      }
    case "syncState":
      if let args = call.arguments as? [String: Any] {
        syncState(args)
      }
      result(nil)
    case "readLogs":
      let args = call.arguments as? [String: Any]
      let lines = (args?["lines"] as? Int) ?? 400
      result(VpnLog.shared.tail(lines: lines))
    case "clearLogs":
      VpnLog.shared.clear()
      VpnLog.info("APP", "Log cleared by user")
      result(nil)
    case "exportLogFile":
      exportLog(result: result)
    case "log":
      let args = call.arguments as? [String: Any]
      let message = args?["message"] as? String ?? ""
      let level = (args?["level"] as? String ?? "INFO").uppercased()
      switch level {
      case "ERROR": VpnLog.error("APP", message)
      case "WARN": VpnLog.warn("APP", message)
      case "DEBUG": VpnLog.debug("APP", message)
      default: VpnLog.info("APP", message)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func isActive(_ status: NEVPNStatus?) -> Bool {
    guard let status = status else { return false }
    return status == .connected || status == .connecting || status == .reasserting
  }

  // MARK: - VPN manager

  private func loadExistingManager(_ completion: ((NETunnelProviderManager?) -> Void)? = nil) {
    NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
      DispatchQueue.main.async {
        if let error = error {
          VpnLog.error("APP", "loadAllFromPreferences: \(error.localizedDescription)")
        }
        let manager = SharedTunnelController.matchingManager(managers)
        if let manager = manager {
          self?.tunnelManager = manager
          self?.observe(manager, emit: false)
        }
        completion?(manager)
      }
    }
  }

  private func observe(_ manager: NETunnelProviderManager, emit: Bool = false) {
    if observedConnection === manager.connection {
      if emit { emitState(manager) }
      return
    }
    // Switching to a re-saved manager must drop the old KVO observer, otherwise
    // callbacks keep arriving for a dead NEVPNConnection.
    if let old = statusObserver {
      NotificationCenter.default.removeObserver(old)
      statusObserver = nil
    }
    observedConnection = manager.connection
    lastLoggedStatus = nil
    lastStateSig = nil
    statusObserver = NotificationCenter.default.addObserver(
      forName: .NEVPNStatusDidChange, object: manager.connection, queue: .main
    ) { [weak self, weak manager] _ in
      guard let self = self, let manager = manager else { return }
      self.emitState(manager)
    }
    if emit { emitState(manager) }
  }

  private func cancelStartTimer() {
    startFailureTimer?.cancel()
    startFailureTimer = nil
  }

  private func resetStartAttempt() {
    cancelStartTimer()
    isStartingTunnel = false
    sawStartTransition = false
    startAttemptAt = nil
  }

  /// Called right before startVPNTunnel() on the main queue. It deliberately
  /// does NOT call emitState(): the connection is still .disconnected at this
  /// moment, and the old code treated that stale snapshot as a startup failure
  /// 18 ms after the tap (the "Tunnel disconnected soon after start" bug).
  private func beginStartAttempt(_ manager: NETunnelProviderManager) {
    cancelStartTimer()
    isStartingTunnel = true
    sawStartTransition = false
    startAttemptAt = Date()
    lastStateSig = nil
    observe(manager, emit: false)
    SharedVpnState.setConnection(running: true, status: "connecting", error: nil)
    sendStateToDart(running: true, status: "connecting", error: "")
    let timer = DispatchWorkItem { [weak self, weak manager] in
      guard let self = self, let manager = manager else { return }
      guard self.isStartingTunnel else { return }
      let status = manager.connection.status
      if status == .disconnected && !self.sawStartTransition {
        let detail = SharedVpnState.errorText
        self.failStart(
          detail.isEmpty ? "VPN не запустился за 6 секунд. Проверьте логи PacketTunnel." : detail)
      }
    }
    startFailureTimer = timer
    DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: timer)
  }

  private func failStart(_ message: String) {
    resetStartAttempt()
    VpnLog.error("APP", "Tunnel failed to start: \(message)")
    SharedVpnState.setConnection(running: false, status: "error", error: message)
    sendStateToDart(running: false, status: "error", error: message)
  }

  private func sendStateToDart(running: Bool, status: String, error: String) {
    var args: [String: Any] = ["running": running, "status": status]
    if !error.isEmpty { args["error"] = error }
    engineChannel?.invokeMethod("state", arguments: args)
  }

  private func emitState(_ manager: NETunnelProviderManager) {
    let status = manager.connection.status
    let rawStatusText = SharedTunnelController.statusString(status)
    var errorText = ""

    switch status {
    case .connected:
      sawStartTransition = true
      resetStartAttempt()
    case .connecting, .reasserting:
      sawStartTransition = true
    case .disconnecting:
      break
    case .disconnected:
      if isStartingTunnel {
        // The extension may report a concrete startup error before iOS flips
        // the connection status; surface it immediately instead of waiting for
        // the fallback timer. Otherwise ignore the stale .disconnected KVO
        // event that arrives right after startVPNTunnel(), before .connecting.
        let shared = SharedVpnState.status == "error" ? SharedVpnState.errorText : ""
        let elapsed = Date().timeIntervalSince(startAttemptAt ?? Date())
        if shared.isEmpty && !sawStartTransition && elapsed < 6 {
          VpnLog.debug("APP", "Ignoring stale disconnected snapshot during start (\(String(format: "%.3f", elapsed))s)")
          return
        }
        errorText = shared.isEmpty
          ? "VPN не запустился. Откройте экран «Подключение» → «Логи движка»."
          : shared
        resetStartAttempt()
        VpnLog.error("APP", "Tunnel disconnected during start: \(errorText)")
      } else if SharedVpnState.status == "error", !SharedVpnState.errorText.isEmpty {
        // Preserve the startup error written by PacketTunnel instead of
        // replacing it with a blank disconnected state.
        errorText = SharedVpnState.errorText
      }
    @unknown default:
      break
    }

    let running = isActive(status) && errorText.isEmpty
    let stateStatus = errorText.isEmpty ? rawStatusText : "error"
    if lastLoggedStatus != status {
      VpnLog.info("APP", "VPN status -> \(rawStatusText)")
      lastLoggedStatus = status
    }
    // Deduplicate: KVO + Darwin notifications + Dart syncState previously caused
    // a burst of identical state writes and WidgetKit reloads.
    let sig = "\(running)|\(stateStatus)|\(errorText)"
    if sig != lastStateSig {
      lastStateSig = sig
      SharedVpnState.setConnection(
        running: running, status: stateStatus, error: errorText.isEmpty ? nil : errorText)
      sendStateToDart(running: running, status: stateStatus, error: errorText)
    }
  }

  /// State pushed by Dart: active profile, busy flag, selected AUTO mode.
  /// Connection state (running/status/error) is intentionally ignored here: it
  /// is owned by the native lifecycle. Dart used to echo running=true while the
  /// extension was failing, overwriting the error in the shared App Group state.
  private func syncState(_ args: [String: Any]) {
    let profileChanged = SharedVpnState.setProfile(
      profileId: args["profileId"] as? String ?? "",
      profileTitle: args["profileTitle"] as? String ?? "Vision VPN",
      nodeName: args["nodeName"] as? String ?? "",
      protocolTag: args["protocol"] as? String ?? "",
      autoModeId: args["autoModeId"] as? String ?? "",
      autoModeTitle: args["autoModeTitle"] as? String ?? "")
    if let version = args["appVersion"] as? String {
      UserDefaults(suiteName: VpnSharedConfig.appGroup)?.set(version, forKey: VpnKeys.appVersion)
    }
    if profileChanged {
      VpnLog.info(
        "APP",
        "Active profile -> \(SharedVpnState.profileTitle) "
          + "[\(SharedVpnState.protocolTag)] node=\(SharedVpnState.nodeName)")
    }
  }

  private func exportLog(result: @escaping FlutterResult) {
    guard let url = VpnLog.shared.exportCopy() else {
      result(FlutterError(code: "log", message: "Не удалось создать файл лога", details: nil))
      return
    }
    VpnLog.info("APP", "Exported log: \(url.lastPathComponent)")
    DispatchQueue.main.async {
      guard let root = UIApplication.shared.connectedScenes
        .compactMap({ ($0 as? UIWindowScene)?.keyWindow })
        .first?.rootViewController
      else {
        result(nil)
        return
      }
      var presenter = root
      while let next = presenter.presentedViewController {
        presenter = next
      }
      let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
      if let popover = controller.popoverPresentationController {
        popover.sourceView = presenter.view
        popover.sourceRect = CGRect(
          x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 0, height: 0)
        popover.permittedArrowDirections = []
      }
      presenter.present(controller, animated: true) {
        result(url.path)
      }
    }
  }

  private func startTunnel(_ args: [String: Any], result: @escaping FlutterResult) {
    let config = args["config"] as? String ?? ""
    if config.isEmpty {
      result(FlutterError(code: "config", message: "Пустой конфиг движка", details: nil))
      return
    }
    let killSwitch = args["killSwitch"] as? Bool ?? false
    let mtu = args["mtu"] as? Int ?? 1420
    let host = args["host"] as? String ?? "Vision"
    let name = args["name"] as? String ?? ""
    let protocolTag = args["protocol"] as? String ?? ""
    let autoModeId = args["autoModeId"] as? String ?? ""
    let autoModeTitle = args["autoModeTitle"] as? String ?? ""
    VpnLog.info(
      "APP",
      "startTunnel requested name=\(name) host=\(host) proto=\(protocolTag) "
        + "auto=\(autoModeTitle) mtu=\(mtu) killSwitch=\(killSwitch)")

    NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
      if let error = error {
        VpnLog.error("APP", "loadAllFromPreferences failed: \(error.localizedDescription)")
        DispatchQueue.main.async {
          result(FlutterError(code: "vpn", message: error.localizedDescription, details: nil))
        }
        return
      }
      let manager = SharedTunnelController.matchingManager(managers) ?? NETunnelProviderManager()
      let proto = NETunnelProviderProtocol()
      proto.providerBundleIdentifier = AppDelegate.providerBundleId
      proto.serverAddress = host
      var providerConfig: [String: Any] = [
        "config": config,
        "mtu": mtu,
        "name": name,
        "protocol": protocolTag,
        "autoModeId": autoModeId,
        "autoModeTitle": autoModeTitle,
      ]
      // Forward extra split-tunnel hints for future use.
      if let perApp = args["perAppPackages"] as? [String] { providerConfig["perApp"] = perApp }
      proto.providerConfiguration = providerConfig
      proto.includeAllNetworks = killSwitch
      proto.disconnectOnSleep = false
      manager.protocolConfiguration = proto
      manager.localizedDescription = "Vision"
      manager.isEnabled = true
      manager.isOnDemandEnabled = false

      manager.saveToPreferences { saveError in
        if let saveError = saveError {
          VpnLog.error("APP", "saveToPreferences failed: \(saveError.localizedDescription)")
          DispatchQueue.main.async {
            result(
              FlutterError(code: "vpn_save", message: saveError.localizedDescription, details: nil))
          }
          return
        }
        manager.loadFromPreferences { loadError in
          if let loadError = loadError {
            VpnLog.error("APP", "loadFromPreferences failed: \(loadError.localizedDescription)")
            DispatchQueue.main.async {
              result(
                FlutterError(
                  code: "vpn_load", message: loadError.localizedDescription, details: nil))
            }
            return
          }
          DispatchQueue.main.async {
            guard let self = self else {
              result(
                FlutterError(
                  code: "vpn_start", message: "Приложение закрыто", details: nil))
              return
            }
            self.tunnelManager = manager
            SharedVpnState.setProfile(
              profileId: autoModeId.isEmpty ? name : autoModeId,
              profileTitle: autoModeTitle.isEmpty ? name : "\(autoModeTitle) | AUTO",
              nodeName: name, protocolTag: protocolTag,
              autoModeId: autoModeId, autoModeTitle: autoModeTitle)
            self.beginStartAttempt(manager)
            do {
              try manager.connection.startVPNTunnel()
              VpnLog.info("APP", "startVPNTunnel() called")
              result(nil)
            } catch {
              self.resetStartAttempt()
              let message = "Не удалось запустить VPN: \(error.localizedDescription)"
              VpnLog.error("APP", "startVPNTunnel failed: \(error.localizedDescription)")
              SharedVpnState.setConnection(running: false, status: "error", error: message)
              self.sendStateToDart(running: false, status: "error", error: message)
              result(FlutterError(code: "vpn_start", message: message, details: nil))
            }
          }
        }
      }
    }
  }

  private func stopTunnel(result: @escaping FlutterResult) {
    VpnLog.info("APP", "stopTunnel requested")
    NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, _ in
      guard let manager = SharedTunnelController.matchingManager(managers) else {
        VpnLog.warn("APP", "stopTunnel: no saved VPN configuration")
        DispatchQueue.main.async { result(nil) }
        return
      }
      manager.connection.stopVPNTunnel()
      DispatchQueue.main.async {
        self?.resetStartAttempt()
        if let self = self {
          self.emitState(manager)
        }
        result(nil)
      }
    }
  }

  private func restartTunnel(result: @escaping FlutterResult) {
    VpnLog.info("APP", "restartTunnel requested")
    NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, _ in
      guard let manager = SharedTunnelController.matchingManager(managers),
        let proto = manager.protocolConfiguration as? NETunnelProviderProtocol,
        let cfg = proto.providerConfiguration,
        let config = cfg["config"] as? String, !config.isEmpty
      else {
        VpnLog.error("APP", "restartTunnel: no saved provider configuration")
        DispatchQueue.main.async {
          result(FlutterError(code: "restart", message: "Нет сохранённого конфига", details: nil))
        }
        return
      }
      let args: [String: Any] = [
        "config": config,
        "name": cfg["name"] as? String ?? "",
        "protocol": cfg["protocol"] as? String ?? "",
        "autoModeId": cfg["autoModeId"] as? String ?? "",
        "autoModeTitle": cfg["autoModeTitle"] as? String ?? "",
        "mtu": cfg["mtu"] as? Int ?? 1420,
        "host": proto.serverAddress ?? "Vision",
        "killSwitch": proto.includeAllNetworks,
      ]
      manager.connection.stopVPNTunnel()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
        self?.startTunnel(args, result: result)
      }
    }
  }

  private func sendProvider(_ payload: [String: Any], completion: @escaping (Data?) -> Void) {
    guard let manager = tunnelManager,
      isActive(manager.connection.status),
      let session = manager.connection as? NETunnelProviderSession,
      let data = try? JSONSerialization.data(withJSONObject: payload)
    else {
      DispatchQueue.main.async { completion(nil) }
      return
    }
    do {
      try session.sendProviderMessage(data) { response in
        DispatchQueue.main.async { completion(response) }
      }
    } catch {
      DispatchQueue.main.async { completion(nil) }
    }
  }

  // MARK: - App-side network helpers (go through the system tunnel when up)

  private func fetchExternalIp(_ completion: @escaping (String) -> Void) {
    guard let url = URL(string: "https://1.1.1.1/cdn-cgi/trace") else {
      completion("")
      return
    }
    var request = URLRequest(url: url, timeoutInterval: 6)
    request.cachePolicy = .reloadIgnoringLocalCacheData
    URLSession.shared.dataTask(with: request) { data, _, _ in
      var ip = ""
      if let data = data, let text = String(data: data, encoding: .utf8) {
        for line in text.split(separator: "\n") where line.hasPrefix("ip=") {
          ip = String(line.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
          break
        }
      }
      DispatchQueue.main.async { completion(ip) }
    }.resume()
  }

  private func runSpeedTest(_ completion: @escaping (Double?) -> Void) {
    guard
      let url = URL(
        string: "https://speed.cloudflare.com/__down?bytes=10000000&r=\(Int.random(in: 0...999999))")
    else {
      completion(nil)
      return
    }
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 20
    config.timeoutIntervalForResource = 30
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    let session = URLSession(configuration: config)
    let started = Date()
    session.dataTask(with: url) { data, response, error in
      defer { session.invalidateAndCancel() }
      guard let data = data, error == nil, (response as? HTTPURLResponse)?.statusCode == 200,
        data.count > 100_000
      else {
        DispatchQueue.main.async { completion(nil) }
        return
      }
      let elapsed = max(Date().timeIntervalSince(started), 0.001)
      let mbps = Double(data.count) * 8.0 / elapsed / 1_000_000.0
      DispatchQueue.main.async { completion(mbps) }
    }.resume()
  }
}
