import Foundation
import NetworkExtension

/// Network Extension packet tunnel that hosts the Go sing-box engine.
///
/// Lifecycle:
///   startTunnel -> parse config -> setTunnelNetworkSettings -> hand utun fd
///   to Go -> vpn_engine_start -> start log pump -> completion(nil)
///   stopTunnel  -> flush engine logs -> vpn_engine_stop -> shared state off
///
/// The extension runs under the ~50 MB jetsam limit, so before starting
/// sing-box we lower the Go memory limit (debug.SetMemoryLimit) and make the
/// GC more aggressive, then release memory explicitly on stop.
final class PacketTunnelProvider: NEPacketTunnelProvider {
  private let engineQueue = DispatchQueue(label: "dev.example.vpnApp.engine")
  private var clashController = "127.0.0.1:9099"
  private var clashSecret = ""
  private var lastUpTotal: Int64 = 0
  private var lastDownTotal: Int64 = 0
  private var lastSampleAt: Date?
  private var lastUpBps: Int64 = 0
  private var lastDownBps: Int64 = 0
  private var engineStarted = false
  private var logPump: DispatchSourceTimer?
  private var flushedEngineLines = 0

  override func startTunnel(
    options: [String: NSObject]? = nil,
    completionHandler: @escaping (Error?) -> Void
  ) {
    guard let proto = self.protocolConfiguration as? NETunnelProviderProtocol,
      let providerConfig = proto.providerConfiguration,
      let config = providerConfig["config"] as? String, !config.isEmpty
    else {
      let error = NSError(
        domain: "dev.example.vpnApp.PacketTunnel", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "VPN configuration is missing"])
      VpnLog.error("TUNNEL", "startTunnel failed: providerConfiguration has no config")
      SharedVpnState.setConnection(running: false, status: "error", error: error.localizedDescription)
      completionHandler(error)
      return
    }

    let nodeName = providerConfig["name"] as? String ?? ""
    let protocolTag = providerConfig["protocol"] as? String ?? ""
    let autoModeId = providerConfig["autoModeId"] as? String ?? ""
    let autoModeTitle = providerConfig["autoModeTitle"] as? String ?? ""
    VpnLog.info(
      "TUNNEL",
      "startTunnel requested node=\"\(nodeName)\" protocol=\"\(protocolTag)\" auto=\"\(autoModeTitle)\"")
    SharedVpnState.setProfile(
      profileId: autoModeId.isEmpty ? nodeName : autoModeId,
      profileTitle: autoModeTitle.isEmpty ? nodeName : autoModeTitle,
      nodeName: nodeName, protocolTag: protocolTag, autoModeId: autoModeId, autoModeTitle: autoModeTitle)
    SharedVpnState.setConnection(running: true, status: "connecting", error: nil)

    parseConfigMeta(config)
    let settings = buildNetworkSettings(config: config, providerConfig: providerConfig)
    setTunnelNetworkSettings(settings) { [weak self] error in
      if let error = error {
        VpnLog.error("TUNNEL", "setTunnelNetworkSettings failed: \(error.localizedDescription)")
        SharedVpnState.setConnection(
          running: false, status: "error", error: error.localizedDescription)
        completionHandler(error)
        return
      }
      guard let self = self else {
        completionHandler(
          NSError(
            domain: "dev.example.vpnApp.PacketTunnel", code: 0,
            userInfo: [NSLocalizedDescriptionKey: "Tunnel provider was released"]))
        return
      }
      self.engineQueue.async {
        self.finishStart(config: config, completionHandler: completionHandler)
      }
    }
  }

  /// Runs on engineQueue, after NetworkSettings have been applied.
  private func finishStart(config: String, completionHandler: @escaping (Error?) -> Void) {
    if engineStarted {
      completionHandler(nil)
      return
    }
    let fd = (packetFlow.value(forKeyPath: "socket.fileDescriptor") as? NSNumber)?.int32Value ?? -1
    guard fd >= 0 else {
      let error = NSError(
        domain: "dev.example.vpnApp.PacketTunnel", code: 2,
        userInfo: [NSLocalizedDescriptionKey: "Failed to obtain TUN file descriptor"])
      VpnLog.error("TUNNEL", "packetFlow socket.fileDescriptor is missing")
      SharedVpnState.setConnection(running: false, status: "error", error: error.localizedDescription)
      completionHandler(error)
      return
    }

    VpnLog.info("TUNNEL", "TUN fd=\(fd); lowering Go memory limit before engine start")
    _ = vpn_engine_set_memory_limit(40 * 1024 * 1024)
    if vpn_engine_set_fd(fd) != 0 {
      let error = NSError(
        domain: "dev.example.vpnApp.PacketTunnel", code: 3,
        userInfo: [NSLocalizedDescriptionKey: "Failed to pass TUN fd to the engine"])
      VpnLog.error("TUNNEL", "vpn_engine_set_fd(\(fd)) failed")
      SharedVpnState.setConnection(running: false, status: "error", error: error.localizedDescription)
      completionHandler(error)
      return
    }

    let rc = config.withCString { ptr in
      vpn_engine_start(UnsafeMutablePointer(mutating: ptr))
    }
    if rc != 0 {
      flushEngineLogs(force: true)
      let tail = engineLogText(lines: 40)
      let message = "sing-box failed to start (code \(rc))"
      VpnLog.error("TUNNEL", "\(message)\n\(tail)")
      _ = vpn_engine_free_memory()
      SharedVpnState.setConnection(running: false, status: "error", error: message)
      completionHandler(
        NSError(
          domain: "dev.example.vpnApp.PacketTunnel", code: Int(rc),
          userInfo: [NSLocalizedDescriptionKey: message]))
      return
    }

    engineStarted = true
    VpnLog.info("TUNNEL", "sing-box engine started; node=\(SharedVpnState.nodeName)")
    SharedVpnState.setConnection(running: true, status: "connected", error: nil)
    startLogPump()
    flushEngineLogs(force: false)
    completionHandler(nil)
  }

  override func stopTunnel(
    with reason: NEProviderStopReason, completionHandler: @escaping () -> Void
  ) {
    VpnLog.info("TUNNEL", "stopTunnel requested reason=\(reason.rawValue)")
    engineQueue.async {
      self.stopLogPump()
      self.flushEngineLogs(force: false)
      if self.engineStarted {
        _ = vpn_engine_stop()
        self.engineStarted = false
        _ = vpn_engine_free_memory()
        VpnLog.info("TUNNEL", "sing-box engine stopped")
      }
      SharedVpnState.setConnection(running: false, status: "disconnected", error: nil)
      VpnLog.info("TUNNEL", "Tunnel stopped")
      completionHandler()
    }
  }

  override func handleAppMessage(
    _ messageData: Data, completionHandler: ((Data?) -> Void)?
  ) {
    guard let completion = completionHandler else { return }
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      guard let self = self,
        let raw = try? JSONSerialization.jsonObject(with: messageData),
        let msg = raw as? [String: Any],
        let cmd = msg["cmd"] as? String
      else {
        completion(nil)
        return
      }
      switch cmd {
      case "traffic":
        completion(self.trafficSnapshot())
      case "probe":
        completion(self.probe())
      case "logs":
        let lines = (msg["lines"] as? Int) ?? 40
        completion(self.engineLogs(lines: lines))
      case "free":
        self.engineQueue.async {
          _ = vpn_engine_free_memory()
          VpnLog.info("TUNNEL", "Memory released on request")
          completion(Data())
        }
      default:
        completion(nil)
      }
    }
  }

  // MARK: - Shared engine log pump

  private func startLogPump() {
    stopLogPump()
    let timer = DispatchSource.makeTimerSource(queue: engineQueue)
    timer.schedule(deadline: .now() + 2, repeating: 2)
    timer.setEventHandler { [weak self] in
      self?.flushEngineLogs(force: false)
    }
    timer.resume()
    logPump = timer
  }

  private func stopLogPump() {
    logPump?.cancel()
    logPump = nil
  }

  /// Copies new sing-box lines into the App Group log file. Must run on engineQueue.
  private func flushEngineLogs(force: Bool) {
    let text = engineLogText(lines: 0)
    guard !text.isEmpty else { return }
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    if lines.count < flushedEngineLines { flushedEngineLines = 0 }
    var fresh: [String] = []
    if lines.count > flushedEngineLines {
      fresh = Array(lines[flushedEngineLines...])
      flushedEngineLines = lines.count
    } else if force {
      fresh = Array(lines.suffix(40))
    }
    guard !fresh.isEmpty else { return }
    VpnLog.info("TUNNEL", "engine log:\n" + fresh.joined(separator: "\n"))
  }

  // MARK: - Config parsing

  private func parseConfigMeta(_ config: String) {
    guard let data = config.data(using: .utf8),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return }
    if let exp = root["experimental"] as? [String: Any],
      let clash = exp["clash_api"] as? [String: Any]
    {
      if let controller = clash["external_controller"] as? String, !controller.isEmpty {
        clashController = controller
      }
      if let secret = clash["secret"] as? String {
        clashSecret = secret
      }
    }
  }

  private func buildNetworkSettings(
    config: String, providerConfig: [String: Any]
  ) -> NEPacketTunnelNetworkSettings {
    var addresses: [String] = ["172.19.0.1/30", "fdfe:dcba:9876::1/126"]
    var mtu = (providerConfig["mtu"] as? Int) ?? 1420

    if let data = config.data(using: .utf8),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let inbounds = root["inbounds"] as? [[String: Any]],
      let tun = inbounds.first(where: { ($0["type"] as? String) == "tun" })
    {
      if let list = tun["address"] as? [String], !list.isEmpty {
        addresses = list
      }
      if let configuredMtu = tun["mtu"] as? Int, configuredMtu > 0 {
        mtu = configuredMtu
      }
    }

    let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "172.19.0.2")
    settings.mtu = NSNumber(value: mtu)

    let ipv4 = addresses.filter { !$0.contains(":") }
    let ipv6 = addresses.filter { $0.contains(":") }

    if let first = ipv4.first {
      let parts = splitAddress(first)
      let v4 = NEIPv4Settings(
        addresses: [parts.address],
        subnetMasks: [PacketTunnelProvider.ipv4Mask(prefix: parts.prefix)])
      v4.includedRoutes = [NEIPv4Route.default()]
      settings.ipv4Settings = v4
    }

    if !ipv6.isEmpty {
      var v6Addresses: [String] = []
      var v6Prefixes: [NSNumber] = []
      for item in ipv6 {
        let parts = splitAddress(item)
        v6Addresses.append(parts.address)
        v6Prefixes.append(NSNumber(value: parts.prefix))
      }
      let v6 = NEIPv6Settings(addresses: v6Addresses, networkPrefixLengths: v6Prefixes)
      v6.includedRoutes = [NEIPv6Route.default()]
      settings.ipv6Settings = v6
    }

    // The engine hijacks DNS to its internal resolver; keep the v4 TUN DNS
    // address even when IPv6 is enabled.
    settings.dnsSettings = NEDNSSettings(servers: ["172.19.0.2"])
    return settings
  }

  private func splitAddress(_ raw: String) -> (address: String, prefix: Int) {
    let parts = raw.split(separator: "/", maxSplits: 1).map(String.init)
    let address = parts.first ?? raw
    let defaultPrefix = address.contains(":") ? 126 : 30
    let prefix = parts.count > 1 ? (Int(parts[1]) ?? defaultPrefix) : defaultPrefix
    return (address, prefix)
  }

  private static func ipv4Mask(prefix: Int) -> String {
    let clamped = max(0, min(32, prefix))
    let bits: UInt32 =
      clamped == 0 ? 0 : (clamped == 32 ? 0xFFFF_FFFF : ~UInt32(0) << UInt32(32 - clamped))
    return [24, 16, 8, 0].map { String((bits >> UInt32($0)) & 255) }.joined(separator: ".")
  }

  // MARK: - Clash API stats / probe / logs

  private func clashGet(_ path: String, timeout: TimeInterval = 3) -> [String: Any]? {
    guard let url = URL(string: "http://\(clashController)\(path)") else { return nil }
    var request = URLRequest(url: url, timeoutInterval: timeout)
    if !clashSecret.isEmpty {
      request.setValue("Bearer \(clashSecret)", forHTTPHeaderField: "Authorization")
    }
    request.cachePolicy = .reloadIgnoringLocalCacheData
    let semaphore = DispatchSemaphore(value: 0)
    var result: [String: Any]?
    let task = URLSession.shared.dataTask(with: request) { data, _, _ in
      if let data = data,
        let raw = try? JSONSerialization.jsonObject(with: data),
        let obj = raw as? [String: Any]
      {
        result = obj
      }
      semaphore.signal()
    }
    task.resume()
    _ = semaphore.wait(timeout: .now() + timeout + 1)
    return result
  }

  private func trafficSnapshot() -> Data? {
    guard let obj = clashGet("/connections") else { return nil }
    let down = (obj["downloadTotal"] as? NSNumber)?.int64Value ?? 0
    let up = (obj["uploadTotal"] as? NSNumber)?.int64Value ?? 0
    let now = Date()
    if let previous = lastSampleAt {
      let dt = max(now.timeIntervalSince(previous), 0.25)
      let downDelta = max(0, down - lastDownTotal)
      let upDelta = max(0, up - lastUpTotal)
      lastDownBps = Int64(Double(downDelta) / dt)
      lastUpBps = Int64(Double(upDelta) / dt)
    } else {
      lastDownBps = 0
      lastUpBps = 0
    }
    lastDownTotal = down
    lastUpTotal = up
    lastSampleAt = now
    let payload: [String: Any] = [
      "upBps": lastUpBps,
      "downBps": lastDownBps,
      "upTotal": up,
      "downTotal": down,
    ]
    return try? JSONSerialization.data(withJSONObject: payload)
  }

  /// Health probe routed through sing-box's loopback mixed inbound using an
  /// HTTP CONNECT proxy (the target hostname is resolved by the engine through
  /// the tunnel, never by the OS resolver).
  private func probe() -> Data? {
    guard let url = URL(string: "https://www.gstatic.com/generate_204") else { return nil }
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 5
    config.timeoutIntervalForResource = 7
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    let proxy = "127.0.0.1"
    config.connectionProxyDictionary = [
      "HTTPEnable": 1,
      "HTTPProxy": proxy,
      "HTTPPort": 2081,
      "HTTPSEnable": 1,
      "HTTPSProxy": proxy,
      "HTTPSPort": 2081,
    ]
    let session = URLSession(configuration: config)
    var ok = false
    let semaphore = DispatchSemaphore(value: 0)
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    session.dataTask(with: request) { _, response, error in
      if error == nil, let http = response as? HTTPURLResponse,
        http.statusCode == 204 || http.statusCode == 200
      {
        ok = true
      }
      semaphore.signal()
    }.resume()
    _ = semaphore.wait(timeout: .now() + 8)
    session.invalidateAndCancel()
    return try? JSONSerialization.data(withJSONObject: ["ok": ok])
  }

  private func engineLogText(lines: Int) -> String {
    let capacity = 32768
    var buffer = [CChar](repeating: 0, count: capacity)
    let written = buffer.withUnsafeMutableBufferPointer { pointer -> Int32 in
      guard let base = pointer.baseAddress else { return 0 }
      return vpn_engine_logs(base, Int32(capacity - 1))
    }
    if written <= 0 { return "" }
    let count = min(Int(written), capacity - 1)
    let data = Data(bytes: buffer, count: count)
    let text = String(decoding: data, as: UTF8.self)
    guard lines > 0 else { return text }
    let all = text.split(separator: "\n", omittingEmptySubsequences: false)
    return all.suffix(lines).joined(separator: "\n")
  }

  private func engineLogs(lines: Int) -> Data? {
    return engineLogText(lines: lines).data(using: .utf8)
  }
}
