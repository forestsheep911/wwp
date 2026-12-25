#if os(macOS)
  import SwiftUI

  @main
  struct MacCinema: App {
    var body: some Scene {
      Window("WWP", id: "cinema") {
        DesktopCatalog()
          .frame(minWidth: 860, minHeight: 610)
          .preferredColorScheme(.dark)
          .tint(.mint)
      }
      .defaultSize(width: 1120, height: 760)
      .windowResizability(.contentMinSize)
    }
  }

  struct DesktopCatalog: View {
    @StateObject private var account = Account()

    var body: some View {
      OnlineLibrary(account: account)
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
        account.lockParentGate()
      }
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.willMiniaturizeNotification)) { _ in
        account.lockParentGate()
      }
      .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in
        account.lockParentGate()
      }
      .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in
        account.lockParentGate()
      }
      .onDisappear {
        account.lockParentGate()
      }
    }
  }
#endif
