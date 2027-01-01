import AppIntents
import ControlCenter
import Foundation
import SwiftUI
import WidgetKit

/// Runs inside the VisionControl extension when the user taps the Control
/// Center toggle. Uses the App Group state for the active profile label and
/// NetworkExtension to start/stop the existing VPN configuration.
@available(iOS 18.0, *)
struct ToggleVisionVpnIntent: SetValueIntent {
  static var title: LocalizedStringResource = "Vision VPN"
  static var description = IntentDescription("Starts or stops the Vision VPN tunnel.")

  @Parameter(title: "Enabled")
  var value: Bool

  init() {}

  init(value: Bool) {
    self.value = value
  }

  func perform() async throws -> some IntentResult {
    do {
      try await SharedTunnelController.setEnabled(value)
    } catch {
      VpnLog.error("WIDGET", "Control toggle failed: \(error.localizedDescription)")
      throw error
    }
    return .result()
  }
}

@available(iOS 18.0, *)
struct VisionVpnControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: VpnSharedConfig.controlKind) {
      ControlWidgetToggle(
        "Vision VPN",
        isOn: SharedVpnState.isEnabled,
        action: ToggleVisionVpnIntent()
      )
    }
    .displayName("Vision VPN")
    .description("Connect or disconnect Vision VPN from Control Center.")
  }
}

@main
struct VisionControlBundle: WidgetBundle {
  var body: some Widget {
    VisionVpnControl()
  }
}
