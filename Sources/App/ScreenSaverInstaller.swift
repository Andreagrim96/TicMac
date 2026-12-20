import AppKit
import TicMacCore
import os

/// Installs TicMac.saver, the lock-screen clock, and drives the system screen saver.
///
/// Third-party apps cannot draw on the macOS lock screen, but a screen saver can: with "require
/// password immediately after the screen saver starts", the saver is what the user sees while the
/// Mac is locked. The app embeds the saver at Contents/Resources/TicMac.saver and copies it into
/// ~/Library/Screen Savers on request.
enum ScreenSaverInstaller {
    /// The copy embedded in the app bundle.
    static var embeddedURL: URL? {
        Bundle.main.url(forResource: "TicMac", withExtension: "saver")
    }

    /// ~/Library/Screen Savers/TicMac.saver, in the real home directory.
    static var installedURL: URL {
        SharedSettingsStore.realHomeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Screen Savers", isDirectory: true)
            .appendingPathComponent("TicMac.saver", isDirectory: true)
    }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: installedURL.path)
    }

    /// Copies the embedded saver into ~/Library/Screen Savers, replacing any previous copy.
    static func install() throws {
        guard let source = embeddedURL else {
            throw AppError(
                title: "Salvaschermo non trovato",
                message: "Il salvaschermo TicMac non è incluso in questa copia dell’app. Scarica di nuovo TicMac e riprova."
            )
        }
        let destination = installedURL
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(
                at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.copyItem(at: source, to: destination)
        } catch {
            throw AppError(title: "Impossibile installare il salvaschermo", message: error.localizedDescription)
        }
        try removeQuarantine(from: destination)
    }

    /// Reinstalls the saver when the installed copy comes from another version of TicMac, so that
    /// updating the app also updates the lock-screen clock. Does nothing if the saver isn't installed.
    static func updateInstalledCopyIfOutdated() {
        guard isInstalled, let source = embeddedURL,
              versions(ofBundleAt: installedURL) != versions(ofBundleAt: source)
        else { return }
        do {
            try install()
        } catch {
            logger.error("Could not update the installed screen saver: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// True from macOS 26, where System Settings has no Screen Saver pane: the screen savers are in
    /// the Wallpaper pane, behind its "Screen Saver…" button.
    static var screenSaverIsInWallpaperPane: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    /// Opens System Settings at the pane that lists the screen savers (or just System Settings if
    /// the pane's URL stops working).
    static func openSystemSettings() {
        let pane = screenSaverIsInWallpaperPane
            ? "com.apple.Wallpaper-Settings.extension"
            : "com.apple.ScreenSaver-Settings.extension"
        if let paneURL = URL(string: "x-apple.systempreferences:\(pane)"), NSWorkspace.shared.open(paneURL) {
            return
        }
        NSWorkspace.shared.openApplication(
            at: URL(fileURLWithPath: "/System/Applications/System Settings.app"),
            configuration: NSWorkspace.OpenConfiguration()
        )
    }

    /// Starts the selected screen saver now. If the password is required immediately, the Mac locks.
    static func startScreenSaver() async throws {
        let engine = URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")
        _ = try await NSWorkspace.shared.openApplication(at: engine, configuration: NSWorkspace.OpenConfiguration())
    }

    private static let logger = Logger(subsystem: "com.andreagrim96.TicMac", category: "ScreenSaver")

    /// CFBundleShortVersionString and CFBundleVersion, read from disk: `Bundle` caches Info.plist
    /// per path, so it would not see a copy replaced while the app runs.
    private static func versions(ofBundleAt url: URL) -> [String?] {
        let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
        return [info?["CFBundleShortVersionString"] as? String, info?["CFBundleVersion"] as? String]
    }

    /// Removes com.apple.quarantine from the bundle and everything in it. A saver copied out of a
    /// downloaded app inherits the attribute, and Gatekeeper would then refuse to load it.
    private static func removeQuarantine(from bundle: URL) throws {
        var items = [bundle]
        if let enumerator = FileManager.default.enumerator(at: bundle, includingPropertiesForKeys: nil) {
            for case let url as URL in enumerator {
                items.append(url)
            }
        }
        for url in items {
            guard removexattr(url.path, "com.apple.quarantine", XATTR_NOFOLLOW) != 0 else { continue }
            let code = errno
            guard code != ENOATTR else { continue }
            let reason = NSError(domain: NSPOSIXErrorDomain, code: Int(code)).localizedDescription
            throw AppError(
                title: "Impossibile installare il salvaschermo",
                message: "Non è stato possibile rimuovere la quarantena da “\(url.lastPathComponent)”: \(reason)"
            )
        }
    }
}
