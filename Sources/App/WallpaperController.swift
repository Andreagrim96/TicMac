import AppKit
import Combine
import TicMacCore

/// Shows the clock as the desktop wallpaper. macOS has no live-wallpaper API, so TicMac puts one
/// borderless window per screen at the desktop window level: above the system wallpaper, below the
/// desktop icons, on every Space, transparent to the mouse.
///
/// The windows stay open while the wallpaper is on, and each one pauses its clock, which then does
/// no work at all, while nobody can see it: when it is covered (by a full-screen app, say), its
/// display sleeps, another user's session is in front, the screen is locked or the screen saver
/// runs. As soon as it can be seen again it shows the current time, without replaying any animation.
@MainActor
final class WallpaperController: NSObject {
    /// Creates or closes the wallpaper windows.
    var isEnabled = false {
        didSet { if isEnabled != oldValue { updateWindows() } }
    }

    /// The wallpaper windows by display. Empty while disabled.
    var windows: [CGDirectDisplayID: NSWindow] { wallpapers.mapValues(\.window) }

    /// A wallpaper window and the face it shows.
    private struct Wallpaper {
        let window: NSWindow
        let face: ClockFaceHostView
        /// AppKit reports a new window's occlusion a moment after ordering it in; until then the
        /// window reads as hidden, which must not pause a face that is about to appear.
        var occlusionKnown = false
        /// Occlusion pauses a window only once AppKit has reported it visible: should it never do
        /// so on some setup, the clock keeps running (energy) instead of freezing in plain sight.
        var seenVisible = false
        var pauseReasons: [WallpaperPauseReason] = []
    }

    /// The longest AppKit takes to report a new window's occlusion.
    static let occlusionDelay = Duration.seconds(2)
    /// How often the state is read again while a window is paused, in case a notification that
    /// should have resumed it was missed.
    private static let recheckInterval: TimeInterval = 30
    /// How late the periodic re-check may run, so macOS can group it with other wake-ups.
    private static let recheckTolerance: TimeInterval = 5

    private unowned let model: AppModel
    private var wallpapers: [CGDirectDisplayID: Wallpaper] = [:]
    private var policy = WallpaperPausePolicy()
    private var settingsSubscription: AnyCancellable?
    private var recheckTimer: Timer?
    /// The re-check a moment after the last system event; a burst of events schedules only one.
    private var delayedRecheck: Task<Void, Never>?

    init(model: AppModel) {
        self.model = model
        super.init()
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        center.addObserver(
            self, selector: #selector(occlusionChanged(_:)),
            name: NSWindow.didChangeOcclusionStateNotification, object: nil
        )
        WallpaperPausePolicy.observeSystemEvents(self, selector: #selector(systemEvent(_:)))
        settingsSubscription = model.$settings.dropFirst().sink { [weak self] settings in
            self?.show(settings)
        }
    }

    /// Why the face on `display` is paused: empty while it runs.
    func pauseReasons(on display: CGDirectDisplayID) -> [WallpaperPauseReason] {
        wallpapers[display]?.pauseReasons ?? []
    }

    /// Whether the face on `display` is paused.
    func isPaused(on display: CGDirectDisplayID) -> Bool {
        wallpapers[display]?.face.isPaused ?? false
    }

    // MARK: - Windows

    @objc private func screensChanged() { updateWindows() }

    /// Matches the windows to the current screens: keeps and resizes the window of every screen
    /// still connected, creates the missing ones and closes the rest.
    private func updateWindows() {
        var leftover = wallpapers
        var updated: [CGDirectDisplayID: Wallpaper] = [:]
        if isEnabled {
            for screen in NSScreen.screens {
                guard let display = screen.displayID else { continue }
                let wallpaper = leftover.removeValue(forKey: display) ?? makeWallpaper(for: screen, display: display)
                wallpaper.window.setFrame(screen.frame, display: true)
                wallpaper.window.orderFrontRegardless()
                updated[display] = wallpaper
            }
        }
        for wallpaper in leftover.values {
            wallpaper.window.close()
        }
        wallpapers = updated
        updatePause()
    }

    private func makeWallpaper(for screen: NSScreen, display: CGDirectDisplayID) -> Wallpaper {
        let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.ignoresMouseEvents = true
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = false
        window.canHide = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.isExcludedFromWindowsMenu = true
        // TicMac recreates these windows itself at launch; macOS must not save or restore them.
        window.isRestorable = false

        let face = ClockFaceHostView(settings: model.settings)
        // A face nobody would see (display asleep, screen locked…) starts paused, without playing
        // its appear animation.
        let system = WallpaperSystemState.current(displays: [display])
        face.isPaused = !policy.reasons(display: display, isOccluded: false, system: system).isEmpty
        window.contentView = face

        Task { [weak self, weak window] in
            try? await Task.sleep(for: Self.occlusionDelay)
            if let self, let window { self.occlusionIsKnown(for: window) }
        }
        return Wallpaper(window: window, face: face)
    }

    private func show(_ settings: ClockSettings) {
        for wallpaper in wallpapers.values {
            wallpaper.face.settings = settings
        }
    }

    // MARK: - Pausing

    @objc private func occlusionChanged(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        occlusionIsKnown(for: window)
    }

    private func occlusionIsKnown(for window: NSWindow) {
        guard let display = wallpapers.first(where: { $0.value.window === window })?.key else { return }
        wallpapers[display]?.occlusionKnown = true
        recheck()
    }

    /// Checks now and once more a moment after the last of a burst of events, in case the state
    /// the system reports lags behind its notifications.
    @objc private func systemEvent(_ notification: Notification) {
        policy.note(notification)
        updatePause()
        delayedRecheck?.cancel()
        delayedRecheck = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.recheck()
        }
    }

    @objc private func recheck() {
        let windowSeen = wallpapers.values.contains { $0.occlusionKnown && $0.window.occlusionState.contains(.visible) }
        policy.forgetWhatEnded(system: WallpaperSystemState.current(displays: wallpapers.keys), windowSeen: windowSeen)
        updatePause()
    }

    /// Pauses the face of every window that nobody can see and resumes the others.
    private func updatePause() {
        var system = WallpaperSystemState.current(displays: wallpapers.keys)
        for (display, wallpaper) in wallpapers where wallpaper.window.occlusionState.contains(.visible) {
            wallpapers[display]?.seenVisible = true
        }
        // A wallpaper window in view means the screen isn't locked, whatever the session reports.
        if wallpapers.values.contains(where: { $0.occlusionKnown && $0.window.occlusionState.contains(.visible) }) {
            system.screenLocked = false
        }
        for (display, wallpaper) in wallpapers {
            let isOccluded = wallpaper.occlusionKnown && wallpaper.seenVisible
                && !wallpaper.window.occlusionState.contains(.visible)
            let reasons = policy.reasons(display: display, isOccluded: isOccluded, system: system)
            wallpapers[display]?.pauseReasons = reasons
            wallpaper.face.isPaused = !reasons.isEmpty
        }
        let anyPaused = wallpapers.values.contains { !$0.pauseReasons.isEmpty }
        if anyPaused, recheckTimer == nil {
            let timer = Timer(
                timeInterval: Self.recheckInterval, target: self, selector: #selector(recheck),
                userInfo: nil, repeats: true
            )
            timer.tolerance = Self.recheckTolerance
            RunLoop.main.add(timer, forMode: .common)
            recheckTimer = timer
        } else if !anyPaused {
            recheckTimer?.invalidate()
            recheckTimer = nil
        }
    }
}

/// Why a wallpaper window is paused. The raw values appear in the self-test's output.
enum WallpaperPauseReason: String {
    case occluded, displayAsleep, sessionInactive, screenLocked, screenSaver
}

/// What macOS reports at one moment, read afresh at every check.
struct WallpaperSystemState {
    var asleepDisplays: Set<CGDirectDisplayID> = []
    var sessionActive = true
    var screenLocked = false
    var screenSaverRunning = false

    static func current(displays: some Sequence<CGDirectDisplayID>) -> WallpaperSystemState {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
        return WallpaperSystemState(
            asleepDisplays: Set(displays.filter { CGDisplayIsAsleep($0) != 0 }),
            sessionActive: session[kCGSessionOnConsoleKey] as? Bool ?? true,
            // Not documented, but kept up to date by loginwindow; present only while locked.
            screenLocked: session["CGSSessionScreenIsLocked"] as? Bool ?? false,
            screenSaverRunning: !NSRunningApplication
                .runningApplications(withBundleIdentifier: "com.apple.ScreenSaver.Engine").isEmpty
        )
    }
}

/// Decides when a wallpaper window, or the gallery's live preview, pauses: whenever nobody can see
/// it. It holds no system state of its own, so tests can drive it with made-up signals.
///
/// Occlusion, display sleep, the session and the lock are read from the system at every check.
/// The lock and the screen saver also come from their notifications, which can arrive before the
/// system reports the change. The screen saver process is not trusted to pause on its own: it is
/// still running when its stop notification arrives.
struct WallpaperPausePolicy {
    /// Set by com.apple.screenIsLocked, cleared by com.apple.screenIsUnlocked.
    var screenLocked = false
    /// Set by com.apple.screensaver.didstart, cleared by com.apple.screensaver.didstop.
    var screenSaverRunning = false

    private static let screenIsLocked = Notification.Name("com.apple.screenIsLocked")
    private static let screenIsUnlocked = Notification.Name("com.apple.screenIsUnlocked")
    private static let screenSaverDidStart = Notification.Name("com.apple.screensaver.didstart")
    private static let screenSaverDidStop = Notification.Name("com.apple.screensaver.didstop")

    /// Sends `selector` to `observer` after every system event that can show or hide a window:
    /// displays sleeping or waking, the session switching, the screen locking or unlocking, the
    /// screen saver starting or stopping. The observer passes each notification to `note(_:)`.
    @MainActor
    static func observeSystemEvents(_ observer: Any, selector: Selector) {
        // Workspace notifications are only posted on NSWorkspace's own notification center.
        let workspaceEvents = [
            NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.didWakeNotification,
        ]
        for name in workspaceEvents {
            NSWorkspace.shared.notificationCenter.addObserver(observer, selector: selector, name: name, object: nil)
        }
        // Posted to every app by loginwindow and the screen saver; only observed here. Delivered at
        // once even while TicMac is in the background, which is almost always.
        for name in [screenIsLocked, screenIsUnlocked, screenSaverDidStart, screenSaverDidStop] {
            DistributedNotificationCenter.default().addObserver(
                observer, selector: selector, name: name, object: nil, suspensionBehavior: .deliverImmediately
            )
        }
    }

    /// Takes in what a lock or screen saver notification announces; other notifications change nothing.
    mutating func note(_ notification: Notification) {
        switch notification.name {
        case Self.screenIsLocked: screenLocked = true
        case Self.screenIsUnlocked: screenLocked = false
        case Self.screenSaverDidStart: screenSaverRunning = true
        case Self.screenSaverDidStop: screenSaverRunning = false
        default: break
        }
    }

    func reasons(display: CGDirectDisplayID, isOccluded: Bool, system: WallpaperSystemState) -> [WallpaperPauseReason] {
        var reasons: [WallpaperPauseReason] = []
        if isOccluded { reasons.append(.occluded) }
        if system.asleepDisplays.contains(display) { reasons.append(.displayAsleep) }
        if !system.sessionActive { reasons.append(.sessionInactive) }
        if screenLocked || system.screenLocked { reasons.append(.screenLocked) }
        if screenSaverRunning { reasons.append(.screenSaver) }
        return reasons
    }

    /// Forgets a lock or a screen saver that has ended, in case the notification that ended it was
    /// missed: the system no longer reports it or, since both cover every screen, a wallpaper
    /// window can be seen. Never sets one: a missed start costs energy at worst (the windows are
    /// covered anyway), while a stale one would freeze a clock in plain sight.
    mutating func forgetWhatEnded(system: WallpaperSystemState, windowSeen: Bool) {
        if !system.screenLocked || windowSeen { screenLocked = false }
        if !system.screenSaverRunning || windowSeen { screenSaverRunning = false }
    }
}

extension NSScreen {
    /// The Core Graphics display shown by this screen.
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
