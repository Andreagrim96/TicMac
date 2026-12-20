import AppKit

/// `TicMac --selftest-wallpaper <seconds>`: shows the real wallpaper windows, enabled in memory only
/// (settings.json and UserDefaults untouched, no gallery, no menu bar item), prints one JSON line
/// per wallpaper window once AppKit has reported whether each window can be seen (after about
/// 2.5 s), then quits when the time is up. Each line also tells whether the window can be seen
/// (its occlusion state) and whether its clock is paused, and why.
@MainActor
enum WallpaperSelfTest {
    /// The requested run time, or nil when the app was not started for the self-test.
    static let requestedDuration = duration(in: CommandLine.arguments)

    /// The number of seconds after `--selftest-wallpaper`, when present and greater than 0.
    static func duration(in arguments: [String]) -> TimeInterval? {
        guard let index = arguments.firstIndex(of: "--selftest-wallpaper"), index + 1 < arguments.count,
              let seconds = TimeInterval(arguments[index + 1]), seconds > 0
        else { return nil }
        return seconds
    }

    /// Runs a plain AppKit application instead of TicMacApp: even a hidden menu bar extra would
    /// make AppKit save its visibility in the app's preferences.
    static func run(duration: TimeInterval) {
        let app = NSApplication.shared
        let delegate = LaunchDelegate(duration: duration)
        app.delegate = delegate
        // NSApplication keeps only a weak reference to its delegate.
        withExtendedLifetime(delegate) { app.run() }
    }

    /// Starts the test once the app has finished launching, which is when the real app creates its
    /// wallpaper windows (AppDelegate.applicationDidFinishLaunching). Work queued before `run()`
    /// would start earlier, before AppKit sends that message.
    @MainActor
    private final class LaunchDelegate: NSObject, NSApplicationDelegate {
        private let duration: TimeInterval

        init(duration: TimeInterval) {
            self.duration = duration
        }

        func applicationDidFinishLaunching(_ notification: Notification) {
            let model = AppModel.shared
            model.wallpaperEnabled = true
            Task { [duration] in
                let reportDelay = WallpaperController.occlusionDelay + .milliseconds(500)
                try? await Task.sleep(for: reportDelay)
                WallpaperSelfTest.printWindows(of: model.wallpaper)
                try? await Task.sleep(for: max(.zero, .seconds(duration) - reportDelay))
                NSApp.terminate(nil)
            }
        }
    }

    private static func printWindows(of wallpaper: WallpaperController) {
        let screens = Dictionary(
            NSScreen.screens.compactMap { screen in screen.displayID.map { ($0, screen) } },
            uniquingKeysWith: { first, _ in first }
        )
        for (display, window) in wallpaper.windows.sorted(by: { $0.key < $1.key }) {
            let screen = screens[display]
            let entry: [String: Any] = [
                "screen": screen?.localizedName ?? "?",
                "displayID": Int(display),
                "frame": numbers(window.frame),
                "screenFrame": screen.map { numbers($0.frame) } ?? [],
                "level": window.level.rawValue,
                "windowNumber": window.windowNumber,
                "isVisible": window.isVisible,
                "ignoresMouseEvents": window.ignoresMouseEvents,
                "occlusionVisible": window.occlusionState.contains(.visible),
                "paused": wallpaper.isPaused(on: display),
                "pauseReasons": wallpaper.pauseReasons(on: display).map(\.rawValue),
            ]
            if let json = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) {
                print(String(decoding: json, as: UTF8.self))
            }
        }
        fflush(stdout)
    }

    private static func numbers(_ rect: NSRect) -> [Double] {
        [rect.origin.x, rect.origin.y, rect.width, rect.height].map { Double($0) }
    }
}
