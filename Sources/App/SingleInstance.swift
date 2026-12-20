import AppKit
import os

/// LaunchServices starts a separate process for each copy of TicMac on disk (say, the one in the
/// DMG and the one in Applications). Two copies would stack two wallpapers and overwrite each
/// other's settings, so only the copy that started first keeps running: later ones hand over to it.
enum SingleInstance {
    /// If a copy of TicMac started before this one, asks it to show its gallery, as opening the
    /// app again does, and exits. Returns otherwise.
    static func handOverToRunningCopy() {
        guard let runningCopy = earliestOtherCopy(), let url = runningCopy.bundleURL else { return }
        let reopened = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error {
                logger.error("Could not reopen the running copy: \(error.localizedDescription, privacy: .public)")
            }
            reopened.signal()
        }
        // Exiting before LaunchServices has passed the request on would lose it.
        if reopened.wait(timeout: .now() + 3) == .timedOut {
            logger.error("Reopening the running copy took more than 3 s")
        }
        exit(0)
    }

    /// The TicMac process that started first, if it isn't this one. Copies opened at the same
    /// moment all agree on it, so exactly one of them keeps running.
    private static func earliestOtherCopy() -> NSRunningApplication? {
        guard let bundleIdentifier = Bundle.main.bundleIdentifier else { return nil }
        // A copy started without LaunchServices (from a terminal) has no launch date: it counts as
        // the earliest.
        let earliest = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .filter { !$0.isTerminated }
            .min { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
        let thisProcess = ProcessInfo.processInfo.processIdentifier
        guard let earliest, earliest.processIdentifier != thisProcess else { return nil }
        return earliest
    }

    private static let logger = Logger(subsystem: "com.andreagrim96.TicMac", category: "Launch")
}
