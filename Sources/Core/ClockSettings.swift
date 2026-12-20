import Foundation

/// Identifies one clock design ("quadrante"). Add a case here to add a new face to the catalog.
public enum ClockFaceID: String, CaseIterable, Codable, Identifiable, Sendable {
    case airport
    case station
    case retro

    public var id: String { rawValue }

    /// Name shown in the gallery and in the menu bar (Italian UI).
    public var displayName: String {
        switch self {
        case .airport: return "Aeroporto"
        case .station: return "Stazione"
        case .retro: return "Retrò"
        }
    }

    /// One-line description shown under the name in the gallery.
    public var subtitle: String {
        switch self {
        case .airport: return "Tabellone partenze a palette con l’ora al centro"
        case .station: return "Tabellone LED dei treni a matrice di punti"
        case .retro: return "Orologio a palette, minimalista e retrò"
        }
    }

    /// SF Symbol used in menus.
    public var symbolName: String {
        switch self {
        case .airport: return "airplane.departure"
        case .station: return "tram.fill"
        case .retro: return "clock"
        }
    }
}

/// Colour variant of the retro flip clock.
public enum RetroTheme: String, CaseIterable, Codable, Identifiable, Sendable {
    case dark
    case light

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .dark: return "Scuro"
        case .light: return "Chiaro"
        }
    }
}

/// Everything a clock face needs to know to render. Shared between the app and the screen saver
/// through `SharedSettingsStore` (a JSON file), so keep it small, Codable and backwards compatible:
/// every new property needs a default value and a `decodeIfPresent` line below.
public struct ClockSettings: Codable, Equatable, Sendable {
    public var face: ClockFaceID
    public var use24Hour: Bool
    public var showSeconds: Bool
    public var showDate: Bool
    public var retroTheme: RetroTheme

    public init(
        face: ClockFaceID = .airport,
        use24Hour: Bool = true,
        showSeconds: Bool = false,
        showDate: Bool = true,
        retroTheme: RetroTheme = .dark
    ) {
        self.face = face
        self.use24Hour = use24Hour
        self.showSeconds = showSeconds
        self.showDate = showDate
        self.retroTheme = retroTheme
    }

    public static let `default` = ClockSettings()

    private enum CodingKeys: String, CodingKey {
        case face, use24Hour, showSeconds, showDate, retroTheme
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ClockSettings.default
        // Unknown enum raw values (e.g. a face added by a newer version) fall back to defaults.
        face = (try? c.decodeIfPresent(ClockFaceID.self, forKey: .face)) .flatMap { $0 } ?? d.face
        use24Hour = (try? c.decodeIfPresent(Bool.self, forKey: .use24Hour)) .flatMap { $0 } ?? d.use24Hour
        showSeconds = (try? c.decodeIfPresent(Bool.self, forKey: .showSeconds)) .flatMap { $0 } ?? d.showSeconds
        showDate = (try? c.decodeIfPresent(Bool.self, forKey: .showDate)) .flatMap { $0 } ?? d.showDate
        retroTheme = (try? c.decodeIfPresent(RetroTheme.self, forKey: .retroTheme)) .flatMap { $0 } ?? d.retroTheme
    }
}

/// Reads and writes the settings file shared by TicMac.app and TicMac.saver.
///
/// The screen saver runs inside Apple's sandboxed `legacyScreenSaver` process, whose sandbox grants
/// read-only access to the whole file system ("/") but whose home directory is redirected to its
/// container. So the path is built from the *real* home directory (getpwuid), not NSHomeDirectory().
/// Only the app writes; the saver only reads.
public enum SharedSettingsStore {
    /// Posted (distributed) by the app after every save so a running screen saver can reload.
    /// Sandboxed receivers get no userInfo, so the notification carries nothing: just re-read the file.
    public static let didChangeNotification = Notification.Name("com.andreagrim96.TicMac.settingsChanged")

    /// The user's real home directory, also from inside a sandbox.
    public static var realHomeDirectory: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// ~/Library/Application Support/TicMac
    public static var directoryURL: URL {
        realHomeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("TicMac", isDirectory: true)
    }

    /// ~/Library/Application Support/TicMac/settings.json
    public static var fileURL: URL {
        directoryURL.appendingPathComponent("settings.json", isDirectory: false)
    }

    /// Returns the saved settings, or defaults when the file is missing or unreadable.
    public static func load() -> ClockSettings {
        guard let data = try? Data(contentsOf: fileURL),
              let settings = try? JSONDecoder().decode(ClockSettings.self, from: data)
        else { return .default }
        return settings
    }

    /// Atomically writes the settings and notifies other processes. Call from the app only.
    public static func save(_ settings: ClockSettings) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(settings)
        try data.write(to: fileURL, options: .atomic)
        DistributedNotificationCenter.default().postNotificationName(
            didChangeNotification, object: nil, userInfo: nil, deliverImmediately: true
        )
    }
}
