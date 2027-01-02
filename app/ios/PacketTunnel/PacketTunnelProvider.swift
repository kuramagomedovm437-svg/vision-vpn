import Darwin
import Foundation
import NetworkExtension
import ObjectiveC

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
  private var flushedEngineLogSeq: Int64 = 0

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
      SharedVpnState.setConnection(
        running: false, status: "error", error: error.localizedDescription, reloadControls: false)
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
    guard !engineStarted else {
      completionHandler(nil)
      return
    }
    SharedVpnState.setProfile(
      profileId: autoModeId.isEmpty ? nodeName : autoModeId,
      profileTitle: autoModeTitle.isEmpty ? nodeName : autoModeTitle,
      nodeName: nodeName, protocolTag: protocolTag, autoModeId: autoModeId, autoModeTitle: autoModeTitle,
      reloadControls: false)
    SharedVpnState.setConnection(
      running: true, status: "connecting", error: nil, reloadControls: false)

    let meta = parseConfigMeta(config)
    VpnLog.info(
      "TUNNEL",
      "config parsed bytes=\(config.utf8.count) addresses=\(meta.addresses.joined(separator: ",")) "
        + "dns=\(meta.dnsServers.count) mtu=\(meta.mtu.intValue)")
    let settings = buildNetworkSettings(meta: meta, providerConfig: providerConfig)
    VpnLog.info("TUNNEL", "applying NetworkSettings mtu=\(settings.mtu?.intValue ?? 0)")
    setTunnelNetworkSettings(settings) { [weak self] error in
      if let error = error {
        let message = "Настройки туннеля отклонены iOS: \(error.localizedDescription)"
        VpnLog.error("TUNNEL", "setTunnelNetworkSettings failed: \(error.localizedDescription)")
        SharedVpnState.setConnection(
          running: false, status: "error", error: message, reloadControls: false)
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
    // KVC on the private `socket.fileDescriptor` key path can raise
    // NSUnknownKeyException (uncatchable in Swift), so verify that KVC can
    // resolve each key (getter or backing ivar) before reading it.
    let fd = packetFlowSocketFD()
    guard fd >= 0 else {
      let message = "Не удалось получить файловый дескриптор TUN"
      let error = NSError(
        domain: "dev.example.vpnApp.PacketTunnel", code: 2,
        userInfo: [NSLocalizedDescriptionKey: message])
      VpnLog.error("TUNNEL", "packetFlow socket.fileDescriptor is missing")
      SharedVpnState.setConnection(
        running: false, status: "error", error: message, reloadControls: false)
      completionHandler(error)
      return
    }

    VpnLog.info("TUNNEL", "TUN fd=\(fd); lowering Go memory limit before engine start")
    _ = vpn_engine_set_memory_limit(40 * 1024 * 1024)
    let includeAllNetworks =
      (self.protocolConfiguration as? NETunnelProviderProtocol)?.includeAllNetworks ?? false
    _ = vpn_engine_set_include_all_networks(includeAllNetworks ? 1 : 0)
    if vpn_engine_set_fd(fd) != 0 {
      let message = "Движок не принял TUN-дескриптор"
      let error = NSError(
        domain: "dev.example.vpnApp.PacketTunnel", code: 3,
        userInfo: [NSLocalizedDescriptionKey: message])
      VpnLog.error("TUNNEL", "vpn_engine_set_fd(\(fd)) failed")
      SharedVpnState.setConnection(
        running: false, status: "error", error: message, reloadControls: false)
      completionHandler(error)
      return
    }

    VpnLog.info("TUNNEL", "starting sing-box engine node=\(SharedVpnState.nodeName)")
    // vpn_engine_start resets its log buffer; restart delta tracking with it.
    flushedEngineLogSeq = 0
    let rc = config.withCString { ptr in
      vpn_engine_start(UnsafeMutablePointer(mutating: ptr))
    }
    if rc != 0 {
      flushEngineLogs(force: true)
      let tail = engineLogText(lines: 40)
      let lastLine = tail.split(separator: "\n").last.map(String.init) ?? ""
      let message =
        "Движок sing-box не запустился (код \(rc))"
        + (lastLine.isEmpty ? "" : ": \(lastLine.prefix(240))")
      VpnLog.error("TUNNEL", "\(message)\n\(tail)")
      _ = vpn_engine_free_memory()
      SharedVpnState.setConnection(
        running: false, status: "error", error: message, reloadControls: false)
      completionHandler(
        NSError(
          domain: "dev.example.vpnApp.PacketTunnel", code: Int(rc),
          userInfo: [NSLocalizedDescriptionKey: message]))
      return
    }

    engineStarted = true
    VpnLog.info("TUNNEL", "sing-box engine started; node=\(SharedVpnState.nodeName)")
    SharedVpnState.setConnection(
      running: true, status: "connected", error: nil, reloadControls: false)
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
      // Do not wipe the startup error that caused iOS to tear the tunnel down:
      // the app reads it from shared state to show the real reason to the user.
      if SharedVpnState.status == "error" && !SharedVpnState.errorText.isEmpty {
        VpnLog.info("TUNNEL", "Tunnel stopped; keeping startup error=\(SharedVpnState.errorText)")
      } else {
        SharedVpnState.setConnection(
          running: false, status: "disconnected", error: nil, reloadControls: false)
        VpnLog.info("TUNNEL", "Tunnel stopped")
      }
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
    let total = vpn_engine_log_count()
    if total < flushedEngineLogSeq { flushedEngineLogSeq = 0 }
    var fresh: [String] = []
    if total > flushedEngineLogSeq {
      let newCount = min(Int(total - flushedEngineLogSeq), lines.count)
      fresh = Array(lines.suffix(newCount))
      flushedEngineLogSeq = total
    } else if force {
      fresh = Array(lines.suffix(40))
      flushedEngineLogSeq = total
    }
    guard !fresh.isEmpty else { return }
    VpnLog.info("TUNNEL", "engine log:\n" + fresh.joined(separator: "\n"))
  }

  // MARK: - TUN descriptor

  private static func kvcCanResolve(_ object: NSObject, key: String) -> Bool {
    if object.responds(to: NSSelectorFromString(key)) { return true }
    let ivarName = "_" + key
    var found = false
    ivarName.withCString { name in
      var cls: AnyClass? = object_getClass(object)
      while let current = cls {
        if class_getInstanceVariable(current, name) != nil {
          found = true
          break
        }
        cls = class_getSuperclass(current)
      }
    }
    return found
  }

  private func packetFlowSocketFD() -> Int32 {
    let flow = packetFlow as NSObject
    guard Self.kvcCanResolve(flow, key: "socket"),
      let socket = flow.value(forKey: "socket") as? NSObject,
      Self.kvcCanResolve(socket, key: "fileDescriptor")
    else { return -1 }
    let value = socket.value(forKey: "fileDescriptor")
    if let number = value as? NSNumber { return number.int32Value }
    if let fd = value as? Int32 { return fd }
    if let fd = value as? Int { return Int32(fd) }
    return -1
  }

  // MARK: - Config parsing

  private struct TunnelConfigMeta {
    var addresses: [String] = []
    var dnsServers: [String] = []
    var mtu: Int = 1420
    var isValidJSON: Bool = false
  }

  private func parseConfigMeta(_ config: String) -> TunnelConfigMeta {
    var meta = TunnelConfigMeta()
    guard let data = config.data(using: .utf8),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return meta }
    meta.isValidJSON = true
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
    if let inbounds = root["inbounds"] as? [[String: Any]],
      let tun = inbounds.first(where: { ($0["type"] as? String) == "tun" })
    {
      if let list = tun["address"] as? [String] {
        meta.addresses = list
      } else if let single = tun["address"] as? String, !single.isEmpty {
        meta.addresses = [single]
      }
      if let mtu = tun["mtu"] as? NSNumber, mtu.intValue > 0 {
        meta.mtu = mtu.intValue
      }
      if let stack = tun["stack"] as? String, !stack.isEmpty {
        VpnLog.info("TUNNEL", "config tun stack=\(stack)")
      }
    }
    if let dns = root["dns"] as? [String: Any], let servers = dns["servers"] as? [[String: Any]] {
      meta.dnsServers = servers.compactMap { $0["server"] as? String }
    }
    return meta
  }

  /// Converts address entries like "172.19.0.1/30" into validated NetworkExtension
  /// settings. Out-of-range prefixes used to raise an Objective-C exception inside
  /// NEIPv4/IPv6Settings and kill the extension; all values are clamped here.
  private func buildNetworkSettings(
    meta: TunnelConfigMeta, providerConfig: [String: Any]
  ) -> NEPacketTunnelNetworkSettings {
    var defaults = ["172.19.0.1/30"]
    if (providerConfig["ipv6"] as? Bool) ?? false {
      defaults.append("fdfe:dcba:9876::1/126")
    }
    let rawAddresses = meta.addresses.isEmpty ? defaults : meta.addresses
    var v4Addresses: [String] = []
    var v4Prefixes: [Int] = []
    var v6Addresses: [String] = []
    var v6Prefixes: [Int] = []

    for raw in rawAddresses {
      let parts = splitAddress(raw)
      let isV6 = parts.address.contains(":")
      let maxPrefix = isV6 ? 128 : 32
      let prefix = max(0, min(maxPrefix, parts.prefix))
      if isV6 {
        guard PacketTunnelProvider.isValidIP(parts.address, v6: true) else { continue }
        v6Addresses.append(parts.address)
        v6Prefixes.append(prefix)
      } else {
        guard PacketTunnelProvider.isValidIP(parts.address, v6: false) else { continue }
        v4Addresses.append(parts.address)
        v4Prefixes.append(prefix)
      }
    }
    if v4Addresses.isEmpty && v6Addresses.isEmpty {
      v4Addresses = ["172.19.0.1"]
      v4Prefixes = [30]
    }
    // Never hand an empty/malformed array to NetworkExtension.
    if v4Addresses.isEmpty {
      v4Addresses = ["172.19.0.1"]
      v4Prefixes = [30]
    }

    let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "172.19.0.2")
    let requestedMtu = meta.mtu > 0 ? meta.mtu : ((providerConfig["mtu"] as? Int) ?? 1420)
    settings.mtu = NSNumber(value: max(1280, min(9000, requestedMtu)))

    let v4 = NEIPv4Settings(
      addresses: v4Addresses,
      subnetMasks: v4Prefixes.map { PacketTunnelProvider.ipv4Mask(prefix: $0) })
    v4.includedRoutes = [NEIPv4Route.default()]
    settings.ipv4Settings = v4

    if !v6Addresses.isEmpty {
      let v6 = NEIPv6Settings(
        addresses: v6Addresses, networkPrefixLengths: v6Prefixes.map { NSNumber(value: $0) })
      v6.includedRoutes = [NEIPv6Route.default()]
      settings.ipv6Settings = v6
    }

    // The engine hijacks DNS to its internal resolver; keep the v4 TUN DNS
    // address even when IPv6 is enabled.
    settings.dnsSettings = NEDNSSettings(servers: ["172.19.0.2"])
    return settings
  }

  private static func isValidIP(_ address: String, v6: Bool) -> Bool {
    var storage = in6_addr()
    let ok = address.withCString { ptr in
      v6 ? inet_pton(AF_INET6, ptr, &storage) == 1 : inet_pton(AF_INET, ptr, &storage) == 1
    }
    return ok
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
