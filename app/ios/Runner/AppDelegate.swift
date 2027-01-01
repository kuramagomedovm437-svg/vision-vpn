import Flutter
import Foundation
import NetworkExtension
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private static let channelName = "vpn/service"
  private static let providerBundleId = VpnSharedConfig.providerBundleId

  private var engineChannel: Flut
[slim: 14.4 KB of this argument elided]