import AppKit
import SwiftUI
import TicMacCore

/// A live clock face laid out at `referenceSize` (a whole screen) and scaled down to fit, so that it
/// looks exactly like the face drawn at that size. It is drawn as the wallpaper draws it, by
/// `ClockFaceHostView`, and does no work while its window can't be seen. Faces displayed narrower
/// than 320 points switch to their thumbnail rendering, which drops detail too fine to see.
struct FacePreview: View {
    let settings: ClockSettings
    let referenceSize: CGSize

    /// Faces displayed narrower than this are drawn in their thumbnail style.
    static let thumbnailWidth: CGFloat = 320

    var body: some View {
        LiveFace(settings: settings, referenceSize: referenceSize)
            .aspectRatio(referenceSize.width / referenceSize.height, contentMode: .fit)
            // A departures board would make a very long VoiceOver description: describe it by name.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Anteprima di \(settings.face.displayName)"))
    }
}

private struct LiveFace: NSViewRepresentable {
    let settings: ClockSettings
    let referenceSize: CGSize

    func makeNSView(context: Context) -> LiveFaceView {
        LiveFaceView(settings: settings, referenceSize: referenceSize)
    }

    func updateNSView(_ view: LiveFaceView, context: Context) {
        view.settings = settings
        view.referenceSize = referenceSize
    }
}

/// Shows the face and pauses it whenever nobody can see its window: covered, minimized, on another
/// Space, hidden with the app or closed; on a display asleep, behind the lock screen or the screen
/// saver, or in a session that isn't in front. Like the wallpaper (see `WallpaperController`), it
/// trusts occlusion only once AppKit has reported the window visible, and a window reported visible
/// always runs, so that the clock never freezes in plain sight.
final class LiveFaceView: NSView {
    var settings: ClockSettings {
        get { face.settings }
        set { face.settings = newValue }
    }

    var referenceSize: CGSize {
        didSet { face.layoutSize = referenceSize }
    }

    private var isPaused: Bool {
        get { face.isPaused }
        set { face.isPaused = newValue }
    }

    private let face: ClockFaceHostView
    private var policy = WallpaperPausePolicy()
    /// Whether AppKit has reported the window visible since the view moved into it.
    private var seenVisible = false

    init(settings: ClockSettings, referenceSize: CGSize) {
        self.referenceSize = referenceSize
        face = ClockFaceHostView(settings: settings, thumbnail: .narrowerThan(FacePreview.thumbnailWidth))
        face.layoutSize = referenceSize
        super.init(frame: .zero)
        clipsToBounds = true
        face.frame = bounds
        face.autoresizingMask = [.width, .height]
        addSubview(face)

        let center = NotificationCenter.default
        let windowEvents = [
            NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification, NSApplication.didHideNotification,
            NSApplication.didUnhideNotification,
        ]
        for name in windowEvents {
            center.addObserver(self, selector: #selector(windowEvent(_:)), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(windowWillClose(_:)), name: NSWindow.willCloseNotification, object: nil)
        WallpaperPausePolicy.observeSystemEvents(self, selector: #selector(systemEvent(_:)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        seenVisible = false
        updatePause()
    }

    // MARK: - Pausing

    /// The occlusion or minimization of a window changed, or the app was hidden or shown.
    @objc private func windowEvent(_ notification: Notification) {
        if let changed = notification.object as? NSWindow, changed !== window { return }
        updatePause()
    }

    @objc private func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === window { isPaused = true }
    }

    @objc private func systemEvent(_ notification: Notification) {
        policy.note(notification)
        updatePause()
    }

    private func updatePause() {
        guard let window else {
            isPaused = true
            return
        }
        if window.occlusionState.contains(.visible) {
            seenVisible = true
            isPaused = false
            return
        }
        // Not in view: once the window has been seen, that alone means nobody can see it. Before,
        // only what AppKit and the system report for sure counts.
        let hidden = seenVisible || window.isMiniaturized || NSApp.isHidden
        let display = window.screen?.displayID
        let system = WallpaperSystemState.current(displays: display.map { [$0] } ?? [])
        let reasons = policy.reasons(display: display ?? kCGNullDirectDisplay, isOccluded: hidden, system: system)
        isPaused = !reasons.isEmpty
    }
}
