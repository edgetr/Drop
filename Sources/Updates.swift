import AppKit
import Sparkle
import SwiftUI

final class Updates: NSObject, SPUStandardUserDriverDelegate {
  private var controller: SPUStandardUpdaterController?
  var isEnabled: Bool { controller != nil }
  func start() {
    #if !DEBUG
      controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
    #endif
  }
  func check() {
    NSApp.activate(ignoringOtherApps: true)
    controller?.checkForUpdates(nil)
  }
  var automatic: Bool {
    get {
      guard let updater = controller?.updater else { return false }
      return updater.automaticallyChecksForUpdates && updater.automaticallyDownloadsUpdates
    }
    set {
      guard let updater = controller?.updater else { return }
      updater.automaticallyChecksForUpdates = newValue
      updater.automaticallyDownloadsUpdates = newValue
    }
  }

  // Accessory apps don't have a Dock tile to attract attention for a pending update.
  var supportsGentleScheduledUpdateReminders: Bool { true }
  func standardUserDriverWillHandleShowingUpdate(
    _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
  ) {
    if handleShowingUpdate { NSApp.activate(ignoringOtherApps: true) }
  }
}

struct UpdateSettings: View {
  let updates: Updates
  @State private var automatic: Bool
  init(updates: Updates) {
    self.updates = updates
    _automatic = SwiftUI.State(initialValue: updates.automatic)
  }
  var body: some View {
    Toggle("Automatically check for and install updates", isOn: $automatic)
      .onChange(of: automatic) { updates.automatic = automatic }
    Text("Drop checks GitHub every four hours and installs downloaded updates when you quit.").font(
      .caption
    ).foregroundStyle(.secondary)
  }
}
