import Foundation
import NetworkExtension

/// Network Extension packet tunnel that hosts the Go sing-box engine.
///
/// The engine receives the utun file descriptor through `vpn_engine_set_fd`
/// (the Go platform shim implements `UnderNetworkExtension() == true` and
/// `IncludeAllNetworks`-compatible TUN options), then starts sing-box with the
/// JSON config produced by the Rust core.
final class PacketTunnelProvider: NEPacketTunnelProvider {
  private let engineQueue = DispatchQueue(label: "dev.example.vpnApp.engine")
  private var clashController = "127.0.0.1:9099"
  private var clashSecret = ""
  private var lastUpTotal: Int64 = 0
  private var lastDownTotal: Int64 = 0
  private var lastSampleAt: Date?
  private var lastUpBps: Int64 = 0
  private var lastDownBps: Int64 = 0

  override func startTunnel(
    options: [String: NSObject]? = nil,
    completionHandler: @escaping (Error?) -> Void
  ) {
    guard let proto = self.protocol as? NETunnelProviderProtocol,
      let providerConfig = proto.providerConfiguration,
      let config = providerConfig["config"] as? String, !config.isEmpty
    else {
      completionHandler(
        NSError(
          domain: "dev.example.vpnApp.PacketTunnel", code: 1,
          userInfo: [NSLocalizedDescriptionKey: "VPN конфиг не передан расширению"]))
      return
    }

    parseConfigMeta(config)

    let settings = buildNetworkSettings(config: config, providerConfig: providerConfig)
    setTunnelNetworkSettings(settings) { [weak self] error in
      if let error = error {
        completionHandler(error)
        return
      }
      guard let self = self else { return }
      let fd = (self.packetFlow.value(forKeyPath: "socket.fileDescriptor") as? NSNumber)?
        .int32Value ?? -1
      if fd < 0 {
        completionHandler(
          NSError(
            domain: "dev.example.vpnApp.PacketTunnel", code: 2,
            userInfo: [
              NSLocalizedDescriptionKey:
                "Не удалось получить file descriptor TUN (packetFlow)"
            ]))
        return
      }
      self.engineQueue.async {
        let setFdResult = vpn_engine_set_fd(fd)
        if setFdResult != 0 {
          completionHandler(
            NSError(
              domain: "dev.example.vpnApp.PacketTunnel", code: 3,
              userInfo: [
                NSLocalizedDescriptionKey:
                  "Движок отклонил TUN fd (код \(setFdResult))"
              ]))
          return
        }
        let rc = config.withCString { vpn_engine_start(UnsafeMutablePointer(mutating: $0)) }
        if rc != 0 {
          completionHandler(
            NSError(
              domain: "dev.example.vpnApp.PacketTunnel", code: Int(rc),
              userInfo: [
                NSLocalizedDescriptionKey:
                  "sing-box не запустился (код \(rc)). Проверьте лог движка."
              ]))
          return
        }
        completionHandler(nil)
      }
    }
  }

  override func stopTunnel(
    with reason: NEProviderStopReason, completionHandler: @escaping () -> Void
  ) {
    engineQueue.async {
      _ = vpn_engine_stop()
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
      default:
        completion(nil)
      }
    }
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

    let dns = NEDNSSettings(servers: ["172.19.0.2"])
    if !ipv6.isEmpty {
      // The engine answers on the IPv4 TUN DNS address; IPv6 DNS would bypass
      // the hijack when IPv6 is enabled, so keep the v4 server only.
      dns.servers = ["172.19.0.2"]
    }
    settings.dnsSettings = dns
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
    let semaphore = DispatchSemaphore(value: 0)
    var ok = false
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

  private func engineLogs(lines: Int) -> Data? {
    let capacity = 32768
    var buffer = [CChar](repeating: 0, count: capacity)
    let written = buffer.withUnsafeMutableBufferPointer { pointer -> Int32 in
      guard let base = pointer.baseAddress else { return 0 }
      return vpn_engine_logs(base, Int32(capacity - 1))
    }
    if written <= 0 { return "".data(using: .utf8) }
    let count = min(Int(written), capacity - 1)
    let data = Data(bytes: buffer, count: count)
    guard let text = String(data: data, encoding: .utf8) else { return nil }
    let all = text.split(separator: "\n", omittingEmptySubsequences: false)
    let tail = lines > 0 ? all.suffix(lines) : all[...]
    return tail.joined(separator: "\n").data(using: .utf8)
  }
}
