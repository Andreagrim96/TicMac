import AppKit
import ScreenSaver
import TicMacCore

/// The TicMac screen saver: the clock face chosen in TicMac.app, full screen. With "require
/// password immediately after the screen saver starts" this is what the user sees when the Mac
/// locks. It has no configuration sheet: it reads the settings file written by the app.
///
/// Runs inside Apple's `legacyScreenSaver` process, shared with other screen savers: the
/// Objective-C class name (the bundle's NSPrincipalClass) carries the TicMac prefix, while the
/// Swift-only types below are namespaced by their module.
@objc(TicMacSaverView)
final class TicMacSaverView: ScreenSaverView {
    private static let willStopNotification = Notification.Name("com.apple.screensaver.willstop")

    /// Below this width the face is drawn in its simplified thumbnail style.
    private static let thumbnailMaxWidth: CGFloat = 600

    /// The `exit(0)` scheduled by `screenSaverWillStop(_:)`, shared by every instance in the process.
    private static var pendingExit: DispatchWorkItem?

    /// The settings shown, re-read from the file shared with TicMac.app.
    private var settings = SharedSettingsStore.load()
    private var clockView: ClockFaceHostView?

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    override var hasConfigureSheet: Bool { false }

    // Black via the layer instead of ScreenSaverView's draw(_:), which would need a
    // screen-sized backing bitmap just to fill it with black.
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.black.cgColor
    }

    override func startAnimation() {
        super.startAnimation()
        if !isPreview {
            // The screen saver started again before the previous run's exit fired: keep the process.
            Self.pendingExit?.cancel()
            Self.pendingExit = nil
        }
        reloadSettings()
        showClock()
    }

    override func stopAnimation() {
        super.stopAnimation()
        hideClock()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            hideClock()
        } else if isAnimating {
            showClock()
        }
    }

    private func setUp() {
        // SwiftUI redraws the face by itself (TimelineView), so the saver's own timer has nothing
        // to do: keep it slow. `animateOneFrame` is not overridden.
        animationTimeInterval = 1
        wantsLayer = true

        let center = DistributedNotificationCenter.default()
        center.addObserver(
            self, selector: #selector(settingsDidChange(_:)),
            name: SharedSettingsStore.didChangeNotification, object: nil
        )
        if !isPreview {
            center.addObserver(
                self, selector: #selector(screenSaverWillStop(_:)),
                name: Self.willStopNotification, object: nil
            )
        }
        showClock()
    }

    private func showClock() {
        guard clockView == nil else { return }
        let clock = ClockFaceHostView(
            settings: settings,
            thumbnail: isPreview ? .always : .narrowerThan(Self.thumbnailMaxWidth)
        )
        clock.frame = bounds
        clock.autoresizingMask = [.width, .height]
        addSubview(clock)
        clockView = clock
    }

    /// Tears the SwiftUI hierarchy down, which stops its timelines and any running flip.
    private func hideClock() {
        clockView?.removeFromSuperview()
        clockView = nil
    }

    @objc private func settingsDidChange(_ notification: Notification) {
        reloadSettings()
    }

    private func reloadSettings() {
        settings = SharedSettingsStore.load()
        clockView?.settings = settings
    }

    /// Workaround for a macOS 14+ bug: `legacyScreenSaver` keeps every ScreenSaverView it created
    /// alive and running after the screen saver is dismissed (`stopAnimation` is often not called),
    /// so instances pile up and keep using CPU. Like other maintained screen savers, quit the host
    /// process shortly after the screen saver stops (the delay lets the fade-out finish); macOS
    /// starts a fresh process next time. Only registered for full-screen instances, never for the
    /// System Settings preview.
    @objc private func screenSaverWillStop(_ notification: Notification) {
        guard Self.pendingExit == nil else { return }
        let exitProcess = DispatchWorkItem { exit(0) }
        Self.pendingExit = exitProcess
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: exitProcess)
    }
}
