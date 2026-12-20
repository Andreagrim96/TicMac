import AppKit

/// Entry point. The command-line modes used by the build and by tests (`--snapshot`,
/// `--saver-thumbnails`) render PNGs and exit without starting the app; `--selftest-wallpaper`
/// runs only the wallpaper; anything else runs TicMac as a menu bar app, unless a copy of it is
/// already running.
@main
enum TicMacMain {
    @MainActor
    static func main() {
        if let status = CommandLineModes.run(Array(CommandLine.arguments.dropFirst())) {
            exit(status)
        }
        if let duration = WallpaperSelfTest.requestedDuration {
            WallpaperSelfTest.run(duration: duration)
        } else {
            SingleInstance.handOverToRunningCopy()
            TicMacApp.main()
        }
    }
}
