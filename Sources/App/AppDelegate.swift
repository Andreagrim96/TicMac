import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // AppKit sends this while it handles the launch Apple Event, so the event is only readable now.
        let launchedAsLoginItem = Self.isLoginItemLaunch(NSAppleEventManager.shared().currentAppleEvent)
        let model = AppModel.shared
        model.start()

        let defaults = UserDefaults.standard
        let isFirstLaunch = !defaults.bool(forKey: DefaultsKey.hasLaunchedBefore)
        defaults.set(true, forKey: DefaultsKey.hasLaunchedBefore)
        // A clock already on the desktop, or a launch at login, needs no window in the way.
        if isFirstLaunch || !(model.wallpaperEnabled || launchedAsLoginItem) {
            GalleryWindowController.shared.show()
        }
    }

    /// The user opened TicMac again (Finder, Launchpad, Spotlight) while it was running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        GalleryWindowController.shared.show()
        return false
    }

    /// Closing the gallery leaves TicMac running in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.savePendingSettings()
    }

    /// Best effort: classic login items mark their launch event; SMAppService launches may not.
    private static func isLoginItemLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}
