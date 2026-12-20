import SwiftUI

/// TicMac runs as a menu bar app (LSUIElement: no Dock icon). Its only scene is the menu bar
/// extra; the gallery window is opened by GalleryWindowController when needed.
struct TicMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("TicMac", systemImage: "clock.fill") {
            MenuBarContent(model: .shared)
        }
        .menuBarExtraStyle(.menu)
    }
}
