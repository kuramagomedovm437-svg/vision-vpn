import AppIntents
import Foundation
import SwiftUI
import WidgetKit

/// Runs inside the VisionControl extension when the user taps the Control
/// Center toggle. Uses the App Group to start or stop the existing tunnel.
@available(iOS 18.0, *)
struct ToggleVisionVpnIntent: SetValueIntent {
  static let title: LocalizedStringResource = "Vision VPN"
  static let isDiscoverable = false

  @Parameter(title: "VPN")
  var value: Bool

  init() {}

  init(value: Bool) {
    self.value = value
  }

  func perform() async throws -> some IntentResult {
    do {
      try await SharedTunnelController.setEnabled(value)
    } catch {
      VpnLog.error("WIDGET", "Toggle failed: \(error.localizedDescription)")
      throw error
    }
    return .result()
  }
}

@available(iOS 18.0, *)
struct VisionVpnControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: VpnSharedConfig.controlKind, provider: Provider()) { isOn in
      ControlWidgetToggle(
        "Vision VPN",
        isOn: isOn,
        action: ToggleVisionVpnIntent()
      ) { on in
        Label(
          on ? "VPN включён" : "VPN выключен",
          systemImage: on ? "lock.shield.fill" : "lock.shield")
      }
    }
    .displayName("Vision VPN")
    .description("Подключить или отключить Vision VPN из Пункта управления.")
  }

  struct Provider: ControlValueProvider {
    let previewValue = false

    func currentValue() async throws -> Bool {
      SharedVpnState.isEnabled
    }
  }
}

@main
struct VisionControlBundle: WidgetBundle {
  var body: some Widget {
    VisionVpnControl()
  }
}
