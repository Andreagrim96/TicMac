import AppKit
import ServiceManagement
import TicMacCore

/// UserDefaults keys of the app's own preferences (the screen saver doesn't need them).
enum DefaultsKey {
    static let wallpaperEnabled = "wallpaperEnabled"
    static let hasLaunchedBefore = "hasLaunchedBefore"
}

/// The app's state, shared by the menu bar, the gallery and the wallpaper windows.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel(persistsChanges: WallpaperSelfTest.requestedDuration == nil)

    /// The selected face and its options. Saved, debounced, to the file the screen saver reads.
    @Published var settings: ClockSettings {
        didSet { if settings != oldValue { scheduleSave() } }
    }

    /// Whether the clock is drawn as the desktop wallpaper.
    @Published var wallpaperEnabled: Bool {
        didSet {
            if persistsChanges {
                UserDefaults.standard.set(wallpaperEnabled, forKey: DefaultsKey.wallpaperEnabled)
            }
            wallpaper.isEnabled = wallpaperEnabled
        }
    }

    /// Whether macOS opens TicMac at login. Change it with `setLaunchAtLogin(_:)`.
    @Published private(set) var launchAtLogin = false

    /// Whether TicMac.saver is in ~/Library/Screen Savers.
    @Published private(set) var screenSaverInstalled = false

    /// Presents the screen saver instructions in the gallery.
    @Published var showsScreenSaverInstructions = false

    private(set) lazy var wallpaper = WallpaperController(model: self)

    /// False for `--selftest-wallpaper` runs, which must leave settings.json and UserDefaults alone.
    private let persistsChanges: Bool
    private var pendingSave: Task<Void, Never>?

    private init(persistsChanges: Bool) {
        self.persistsChanges = persistsChanges
        settings = SharedSettingsStore.load()
        wallpaperEnabled = persistsChanges && UserDefaults.standard.bool(forKey: DefaultsKey.wallpaperEnabled)
        refreshSystemStatus()
    }

    /// Restores the wallpaper and keeps the installed screen saver in sync with this version of the app.
    func start() {
        wallpaper.isEnabled = wallpaperEnabled
        ScreenSaverInstaller.updateInstalledCopyIfOutdated()
        refreshSystemStatus()
    }

    /// Re-reads what can change outside TicMac (System Settings, Finder).
    func refreshSystemStatus() {
        let loginItemEnabled = SMAppService.mainApp.status == .enabled
        if launchAtLogin != loginItemEnabled { launchAtLogin = loginItemEnabled }
        let installed = ScreenSaverInstaller.isInstalled
        if screenSaverInstalled != installed { screenSaverInstalled = installed }
    }

    // MARK: - Screen saver and lock screen

    /// Installs the screen saver if needed, then opens System Settings and explains what to choose there.
    func setUpScreenSaver() {
        defer { refreshSystemStatus() }
        if !ScreenSaverInstaller.isInstalled {
            do {
                try ScreenSaverInstaller.install()
            } catch {
                Alerts.show(error)
                return
            }
        }
        GalleryWindowController.shared.show()
        showsScreenSaverInstructions = true
        ScreenSaverInstaller.openSystemSettings()
    }

    /// Starts the screen saver now. The Mac locks only if the password is required immediately (no
    /// public API locks it), so the UI promises the screen saver, not a lock. Offers to install the
    /// saver first when it is missing.
    func startScreenSaver() {
        refreshSystemStatus()
        guard screenSaverInstalled else {
            Alerts.confirm(
                "Installare il salvaschermo TicMac?",
                message: "Per mostrare l’orologio quando il Mac è bloccato, TicMac usa il proprio salvaschermo. "
                    + "Installalo e sceglilo in Impostazioni di Sistema: da quel momento “Avvia salvaschermo” mostrerà subito l’orologio.",
                confirmButton: "Installa…"
            ) { [weak self] in
                self?.setUpScreenSaver()
            }
            return
        }
        Task {
            do {
                try await ScreenSaverInstaller.startScreenSaver()
            } catch {
                Alerts.show(AppError(title: "Impossibile avviare il salvaschermo", message: error.localizedDescription))
            }
        }
    }

    // MARK: - Launch at login

    func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        var failure: Error?
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            failure = error
        }
        refreshSystemStatus()

        if enabled, service.status == .requiresApproval {
            Alerts.confirm(
                "Consenti a TicMac di aprirsi al login",
                message: "Attiva TicMac in Impostazioni di Sistema › Generali › \(Self.loginItemsSettingsName).",
                confirmButton: "Apri Impostazioni di Sistema"
            ) {
                SMAppService.openSystemSettingsLoginItems()
            }
        } else if let failure {
            Alerts.show(AppError(
                title: enabled ? "Impossibile aprire TicMac al login" : "Impossibile disattivare l’apertura al login",
                message: "Assicurati che TicMac si trovi nella cartella Applicazioni e riprova.\n\n\(failure.localizedDescription)"
            ))
        }
    }

    /// The login items' name under System Settings › General, which macOS 15 renamed.
    private static var loginItemsSettingsName: String {
        if #available(macOS 15, *) { return "Elementi login ed estensioni" }
        return "Elementi login"
    }

    // MARK: - Saving

    /// Saves shortly after the last change, so a burst of changes (clicking through the faces)
    /// writes the file, and wakes a running screen saver, only once.
    private func scheduleSave() {
        guard persistsChanges else { return }
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.savePendingSettings()
        }
    }

    /// Writes unsaved changes now. Also called when the app quits.
    func savePendingSettings() {
        guard let pendingSave else { return }
        pendingSave.cancel()
        self.pendingSave = nil
        do {
            try SharedSettingsStore.save(settings)
        } catch {
            Alerts.show(AppError(title: "Impossibile salvare le impostazioni", message: error.localizedDescription))
        }
    }
}
