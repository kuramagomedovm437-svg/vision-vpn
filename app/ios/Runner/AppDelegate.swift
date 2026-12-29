import Flutter
import Foundation
import NetworkExtension
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private static let channelName = "dev.example.vpn/engine"
  private static let providerBundleId = "dev.example.vpnApp.PacketTunnel"

  private var engineChannel: FlutterMethodChannel?
  private var tunnelManager: NETunnelProviderManager?
  private var statusObserver: NSObjectProtocol?
  private var startAttemptAt: Date?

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
    NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, _ in
      DispatchQueue.main.async {
        let manager = managers?.first
        if let manager = manager {
          self?.tunnelManager = manager
          self?.observe(manager)
        }
        completion?(manager)
      }
    }
  }

  private func observe(_ manager: NETunnelProviderManager) {
    if let old = statusObserver {
      NotificationCenter.default.removeObserver(old)
    }
    statusObserver = NotificationCenter.default.addObserver(
      forName: .NEVPNStatusDidChange, object: manager.connection, queue: .main
    ) { [weak self, weak manager] _ in
      guard let self = self, let manager = manager else { return }
      self.emitState(manager)
    }
    emitState(manager)
  }

  private func emitState(_ manager: NETunnelProviderManager) {
    let status = manager.connection.status
    let running = isActive(status)
    var args: [String: Any] = ["running": running]
    if status == .connected {
      startAttemptAt = nil
    } else if status == .disconnected {
      if let started = startAttemptAt, Date().timeIntervalSince(started) < 10 {
        args["error"] = "Не удалось запустить VPN. Откройте экран «Подключение» → «Логи движка»."
      }
      startAttemptAt = nil
    }
    engineChannel?.invokeMethod("state", arguments: args)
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

    NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
      if let error = error {
        DispatchQueue.main.async {
          result(FlutterError(code: "vpn", message: error.localizedDescription, details: nil))
        }
        return
      }
      let manager = managers?.first ?? NETunnelProviderManager()
      let proto = NETunnelProviderProtocol()
      proto.providerBundleIdentifier = AppDelegate.providerBundleId
      proto.serverAddress = host
      var providerConfig: [String: Any] = [
        "config": config,
        "mtu": mtu,
        "name": args["name"] as? String ?? "",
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
          DispatchQueue.main.async {
            result(
              FlutterError(code: "vpn_save", message: saveError.localizedDescription, details: nil))
          }
          return
        }
        manager.loadFromPreferences { loadError in
          if let loadError = loadError {
            DispatchQueue.main.async {
              result(
                FlutterError(
                  code: "vpn_load", message: loadError.localizedDescription, details: nil))
            }
            return
          }
          DispatchQueue.main.async {
            self?.tunnelManager = manager
            self?.startAttemptAt = Date()
            self?.observe(manager)
            do {
              try manager.connection.startVPNTunnel()
              result(nil)
            } catch {
              self?.startAttemptAt = nil
              result(
                FlutterError(
                  code: "vpn_start", message: error.localizedDescription, details: nil))
            }
          }
        }
      }
    }
  }

  private func stopTunnel(result: @escaping FlutterResult) {
    NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, _ in
      guard let manager = managers?.first else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      manager.connection.stopVPNTunnel()
      DispatchQueue.main.async {
        self?.startAttemptAt = nil
        self?.emitState(manager)
        result(nil)
      }
    }
  }

  private func restartTunnel(result: @escaping FlutterResult) {
    NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, _ in
      guard let manager = managers?.first,
        let proto = manager.protocolConfiguration as? NETunnelProviderProtocol,
        let cfg = proto.providerConfiguration,
        let config = cfg["config"] as? String, !config.isEmpty
      else {
        DispatchQueue.main.async {
          result(FlutterError(code: "restart", message: "Нет сохранённого конфига", details: nil))
        }
        return
      }
      let args: [String: Any] = [
        "config": config,
        "name": cfg["name"] as? String ?? "",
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
