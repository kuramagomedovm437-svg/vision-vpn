import Darwin
import Foundation
import NetworkExtension
import WidgetKit

// Shared by the main app, the PacketTunnel extension and the VisionControl
// widget extension. Keep this file free of UIKit/Flutter dependencies so all
// three targets can compile it (Runner/PacketTunnel on iOS 15+, widget on 18+).

enum VpnSharedConfig {
  static let appGroup = "group.dev.example.vpn"
  static let providerBundleId = "dev.example.vpnApp.PacketTunnel"
  static let stateChangedNotification = "dev.example.vpn.stateChanged"
  static let controlKind = "dev.example.vpn.control"
}

enum VpnKeys {
  static let running = "vpn.running"
  static let status = "vpn.status"
  static let error = "vpn.error"
  static let updatedAt = "vpn.updatedAt"
  static let profileId = "vpn.activeProfileId"
  static let profileTitle = "vpn.activeProfileTitle"
  static let nodeName = "vpn.activeNodeName"
  static let protocolTag = "vpn.activeNodeProtocol"
  static let autoModeId = "vpn.activeAutoModeId"
  static let autoModeTitle = "vpn.activeAutoModeTitle"
  static let appVersion = "vpn.appVersion"
}

/// State shared through the App Group container. Every mutation that changes
/// the tunnel state posts a Darwin notification so other processes can react
/// without polling the NetworkExtension daemon.
enum SharedVpnState {
  static var defaults: UserDefaults {
    UserDefaults(suiteName: VpnSharedConfig.appGroup) ?? .standard
  }

  static var isEnabled: Bool {
    defaults.bool(forKey: VpnKeys.running)
  }

  static var status: String {
    defaults.string(forKey: VpnKeys.status) ?? "disconnected"
  }

  static var errorText: String {
    defaults.string(forKey: VpnKeys.error) ?? ""
  }

  static var nodeName: String {
    defaults.string(forKey: VpnKeys.nodeName) ?? ""
  }

  static var protocolTag: String {
    defaults.string(forKey: VpnKeys.protocolTag) ?? ""
  }

  static var profileTitle: String {
    let title = defaults.string(forKey: VpnKeys.profileTitle) ?? ""
    return title.isEmpty ? "Vision VPN" : title
  }

  /// Returns true when the visible connection state actually changed.
  @discardableResult
  static func setConnection(
    running: Bool, status: String, error: String? = nil, reloadControls: Bool = true
  ) -> Bool {
    let d = defaults
    let oldRunning = d.bool(forKey: VpnKeys.running)
    let oldStatus = d.string(forKey: VpnKeys.status) ?? ""
    let oldError = d.string(forKey: VpnKeys.error) ?? ""
    let newError = error ?? ""
    let changed = oldRunning != running || oldStatus != status || oldError != newError
    d.set(running, forKey: VpnKeys.running)
    d.set(status, forKey: VpnKeys.status)
    d.set(newError, forKey: VpnKeys.error)
    d.set(Date().timeIntervalSince1970, forKey: VpnKeys.updatedAt)
    if changed { postStateChanged(reloadControls: reloadControls) }
    return changed
  }

  /// Updates the active profile shown by the Control Center widget.
  @discardableResult
  static func setProfile(
    profileId: String,
    profileTitle: String,
    nodeName: String,
    protocolTag: String,
    autoModeId: String,
    autoModeTitle: String,
    reloadControls: Bool = true
  ) -> Bool {
    let d = defaults
    let oldSignature = [
      d.string(forKey: VpnKeys.profileId) ?? "",
      d.string(forKey: VpnKeys.profileTitle) ?? "",
      d.string(forKey: VpnKeys.nodeName) ?? "",
      d.string(forKey: VpnKeys.protocolTag) ?? "",
      d.string(forKey: VpnKeys.autoModeId) ?? "",
      d.string(forKey: VpnKeys.autoModeTitle) ?? "",
    ].joined(separator: "\u{1f}")
    let newSignature = [
      profileId, profileTitle, nodeName, protocolTag, autoModeId, autoModeTitle,
    ].joined(separator: "\u{1f}")
    d.set(profileId, forKey: VpnKeys.profileId)
    d.set(profileTitle, forKey: VpnKeys.profileTitle)
    d.set(nodeName, forKey: VpnKeys.nodeName)
    d.set(protocolTag, forKey: VpnKeys.protocolTag)
    d.set(autoModeId, forKey: VpnKeys.autoModeId)
    d.set(autoModeTitle, forKey: VpnKeys.autoModeTitle)
    d.set(Date().timeIntervalSince1970, forKey: VpnKeys.updatedAt)
    let changed = oldSignature != newSignature
    if changed { postStateChanged(reloadControls: reloadControls) }
    return changed
  }

  /// Posts a Darwin notification so the app refreshes its state. WidgetKit and
  /// ControlCenter reload APIs are only safe from the main app / widget, not
  /// from the PacketTunnel process, so extensions pass reloadControls: false.
  static func postStateChanged(reloadControls: Bool = true) {
    CFNotificationCenterPostNotification(
      CFNotificationCenterGetDarwinNotifyCenter(),
      CFNotificationName(VpnSharedConfig.stateChangedNotification as CFString),
      nil, nil, true)
    if reloadControls {
      reloadSystemControls()
    }
  }

  /// Asks WidgetKit / Control Center to re-read the shared state.
  static func reloadSystemControls() {
    WidgetCenter.shared.reloadAllTimelines()
    if #available(iOS 18.0, *) {
      ControlCenter.shared.reloadAllControls()
    }
  }

  static func snapshotForLog() -> String {
    let d = defaults
    return
      "running=\(d.bool(forKey: VpnKeys.running)) status=\(d.string(forKey: VpnKeys.status) ?? "") "
      + "node=\(d.string(forKey: VpnKeys.nodeName) ?? "") auto=\(d.string(forKey: VpnKeys.autoModeId) ?? "") "
      + "error=\(d.string(forKey: VpnKeys.error) ?? "")"
  }
}

/// Small wrapper around Darwin notifications. Unlike NotificationCenter this
/// crosses process boundaries (Main App <-> PacketTunnel <-> Widget).
final class DarwinCenter {
  static let shared = DarwinCenter()
  private let queue = DispatchQueue(label: "dev.example.vpn.darwin-center")
  private var handlers: [String: [UUID: () -> Void]] = [:]
  private var registered: Set<String> = []

  @discardableResult
  func observe(_ name: String, handler: @escaping () -> Void) -> UUID {
    let id = UUID()
    queue.sync {
      handlers[name, default: [:]][id] = handler
      if !registered.contains(name) {
        registered.insert(name)
        CFNotificationCenterAddObserver(
          CFNotificationCenterGetDarwinNotifyCenter(),
          Unmanaged.passUnretained(self).toOpaque(),
          vpnDarwinCallback,
          name as CFString,
          nil,
          .deliverImmediately)
      }
    }
    return id
  }

  func remove(_ name: String, id: UUID) {
    queue.sync {
      handlers[name]?[id] = nil
    }
  }

  func post(_ name: String) {
    CFNotificationCenterPostNotification(
      CFNotificationCenterGetDarwinNotifyCenter(),
      CFNotificationName(name as CFString),
      nil, nil, true)
  }

  fileprivate func fire(_ name: String) {
    let callbacks: [() -> Void] = queue.sync {
      guard let map = handlers[name] else { return [] }
      return Array(map.values)
    }
    guard !callbacks.isEmpty else { return }
    DispatchQueue.main.async {
      callbacks.forEach { $0() }
    }
  }
}

private func vpnDarwinCallback(
  _ center: CFNotificationCenter?,
  _ observer: UnsafeMutableRawPointer?,
  _ name: CFNotificationName?,
  _ object: UnsafeRawPointer?,
  _ userInfo: CFDictionary?
) {
  guard let observer = observer, let name = name else { return }
  let center = Unmanaged<DarwinCenter>.fromOpaque(observer).takeUnretainedValue()
  center.fire(name.rawValue as String)
}

enum VpnLogLevel: String {
  case debug = "DEBUG"
  case info = "INFO"
  case warn = "WARN"
  case error = "ERROR"
}

/// File logger stored in the App Group container. All three processes append
/// to the same file, so exported logs contain app, tunnel and widget events
/// interleaved in chronological order. The file is rotated at 1 MiB.
final class VpnLog {
  static let shared = VpnLog()
  private let queue = DispatchQueue(label: "dev.example.vpn.file-log")
  private let maxBytes = 1024 * 1024
  private let formatter: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
  }()

  static func debug(_ process: String, _ message: String) {
    shared.write(process: process, level: .debug, message)
  }
  static func info(_ process: String, _ message: String) {
    shared.write(process: process, level: .info, message)
  }
  static func warn(_ process: String, _ message: String) {
    shared.write(process: process, level: .warn, message)
  }
  static func error(_ process: String, _ message: String) {
    shared.write(process: process, level: .error, message)
  }

  var fileURL: URL? {
    guard let dir = directoryURL else { return nil }
    return dir.appendingPathComponent("vision-vpn.log")
  }

  private var oldFileURL: URL? {
    guard let dir = directoryURL else { return nil }
    return dir.appendingPathComponent("vision-vpn.old.log")
  }

  /// Prefer the App Group container. The fallback keeps logging working even
  /// when the entitlement/profile is misconfigured (it will then be local to
  /// the process only, which is itself useful for diagnostics).
  private var directoryURL: URL? {
    let fm = FileManager.default
    let base: URL
    if let group = fm.containerURL(forSecurityApplicationGroupIdentifier: VpnSharedConfig.appGroup) {
      base = group.appendingPathComponent("Library/Application Support/VisionVPN", isDirectory: true)
    } else {
      let fallback = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
        ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
      base = fallback.appendingPathComponent("VisionVPN", isDirectory: true)
    }
    do {
      try fm.createDirectory(at: base, withIntermediateDirectories: true)
      return base
    } catch {
      return nil
    }
  }

  /// Serializes log rotation/append across the app, PacketTunnel and widget
  /// processes. Each process has its own DispatchQueue, so an in-process queue
  /// alone still lets two processes truncate or rotate the same file.
  private func withFileLock(_ dir: URL, _ body: () -> Void) {
    let lockURL = dir.appendingPathComponent("vision-vpn.lock")
    let fd = lockURL.path.withCString { open($0, O_CREAT | O_RDWR, 0o600) }
    guard fd >= 0 else {
      body()
      return
    }
    _ = flock(fd, LOCK_EX)
    defer {
      _ = flock(fd, LOCK_UN)
      _ = close(fd)
    }
    body()
  }

  func write(process: String, level: VpnLogLevel, _ message: String) {
    let text = message.trimmingCharacters(in: .newlines)
    guard !text.isEmpty else { return }
    queue.sync {
      guard let dir = directoryURL else { return }
      let file = dir.appendingPathComponent("vision-vpn.log")
      let old = dir.appendingPathComponent("vision-vpn.old.log")
      let fm = FileManager.default
      withFileLock(dir) {
        let attrs = try? fm.attributesOfItem(atPath: file.path)
        let fileSize = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        if fileSize > maxBytes {
          try? fm.removeItem(at: old)
          try? fm.moveItem(at: file, to: old)
        }
        let stamp = formatter.string(from: Date())
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let rendered = lines.map { "[\(stamp)] [\(process)] [\(level.rawValue)] \($0)\n" }.joined()
        guard let data = rendered.data(using: .utf8) else { return }
        if !fm.fileExists(atPath: file.path) {
          fm.createFile(atPath: file.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: file) else { return }
        do {
          try handle.seekToEnd()
          try handle.write(contentsOf: data)
        } catch {
          // Nothing useful can be logged if the log file itself is unwritable.
        }
        try? handle.close()
      }
    }
  }

  /// Returns the last `lines` lines (0 = whole file, capped at ~2 MiB).
  func tail(lines: Int) -> String {
    queue.sync {
      guard let dir = directoryURL else { return "" }
      var data = Data()
      withFileLock(dir) {
        let fm = FileManager.default
        let file = dir.appendingPathComponent("vision-vpn.log")
        let old = dir.appendingPathComponent("vision-vpn.old.log")
        if let oldData = try? Data(contentsOf: old) {
          data.append(oldData)
        }
        if let current = try? Data(contentsOf: file) {
          data.append(current)
        }
      }
      if data.isEmpty { return "" }
      if data.count > 2 * 1024 * 1024 {
        data = data.suffix(2 * 1024 * 1024)
      }
      let text = String(decoding: data, as: UTF8.self)
      guard lines > 0 else { return text }
      let all = text.split(separator: "\n", omittingEmptySubsequences: false)
      return all.suffix(lines).joined(separator: "\n")
    }
  }

  func clear() {
    queue.sync {
      guard let dir = directoryURL else { return }
      let fm = FileManager.default
      withFileLock(dir) {
        if let file = fileURL { try? fm.removeItem(at: file) }
        if let old = oldFileURL { try? fm.removeItem(at: old) }
      }
    }
  }

  /// Copies the complete log to a temporary .log file for UIActivityViewController.
  func exportCopy() -> URL? {
    let content = tail(lines: 0)
    let stampFormatter = DateFormatter()
    stampFormatter.locale = Locale(identifier: "en_US_POSIX")
    stampFormatter.dateFormat = "yyyyMMdd-HHmmss"
    let name = "VisionVPN-logs-\(stampFormatter.string(from: Date())).log"
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    do {
      try content.data(using: .utf8)?.write(to: url, options: .atomic)
      return url
    } catch {
      return nil
    }
  }
}

/// Starts/stops the existing VPN configuration. Used by the Control Center
/// widget intent (which runs in the widget extension process).
enum SharedTunnelController {
  enum ControlError: LocalizedError {
    case notConfigured
    case startFailed(String)

    var errorDescription: String? {
      switch self {
      case .notConfigured: return "VPN profile is not configured. Open Vision VPN first."
      case .startFailed(let reason): return reason
      }
    }
  }

  static func matchingManager(_ managers: [NETunnelProviderManager]?) -> NETunnelProviderManager? {
    let list = managers ?? []
    return list.first(where: { manager in
      (manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier
        == VpnSharedConfig.providerBundleId
    }) ?? list.first
  }

  static func setEnabled(_ enabled: Bool) async throws {
    if !enabled {
      if let manager = try await loadManager() {
        manager.connection.stopVPNTunnel()
      }
      let changed = SharedVpnState.setConnection(running: false, status: "disconnected", error: nil)
      if changed { VpnLog.info("WIDGET", "Stop requested from Control Center") }
      return
    }

    guard let manager = try await loadManager() else {
      throw ControlError.notConfigured
    }
    manager.isEnabled = true
    try await save(manager)
    try await reload(manager)

    let current = manager.connection.status
    if current == .connected || current == .connecting || current == .reasserting {
      SharedVpnState.setConnection(running: true, status: statusString(current), error: nil)
      return
    }
    do {
      try await MainActor.run {
        try manager.connection.startVPNTunnel()
      }
    } catch {
      VpnLog.error("WIDGET", "startVPNTunnel failed: \(error.localizedDescription)")
      SharedVpnState.setConnection(running: false, status: "disconnected", error: error.localizedDescription)
      throw ControlError.startFailed(error.localizedDescription)
    }
    let changed = SharedVpnState.setConnection(running: true, status: "connecting", error: nil)
    if changed { VpnLog.info("WIDGET", "Start requested from Control Center") }
  }

  static func statusString(_ status: NEVPNStatus) -> String {
    switch status {
    case .connected: return "connected"
    case .connecting: return "connecting"
    case .disconnecting: return "disconnecting"
    case .reasserting: return "reconnecting"
    case .disconnected: return "disconnected"
    case .invalid: return "invalid"
    @unknown default: return "disconnected"
    }
  }

  private static func loadManager() async throws -> NETunnelProviderManager? {
    try await withCheckedThrowingContinuation { continuation in
      NETunnelProviderManager.loadAllFromPreferences { managers, error in
        if let error = error {
          continuation.resume(throwing: error)
        } else {
          continuation.resume(returning: matchingManager(managers))
        }
      }
    }
  }

  private static func save(_ manager: NETunnelProviderManager) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      manager.saveToPreferences { error in
        if let error = error {
          continuation.resume(throwing: error)
        } else {
          continuation.resume()
        }
      }
    }
  }

  private static func reload(_ manager: NETunnelProviderManager) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      manager.loadFromPreferences { error in
        if let error = error {
          continuation.resume(throwing: error)
        } else {
          continuation.resume()
        }
      }
    }
  }
}
