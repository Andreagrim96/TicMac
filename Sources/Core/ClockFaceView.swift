import AppKit
import Combine
import SwiftUI

// MARK: - Environment

private struct TicMacAnimationsEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

private struct TicMacIsThumbnailKey: EnvironmentKey {
    static let defaultValue = false
}

private struct TicMacIsPausedKey: EnvironmentKey {
    static let defaultValue = false
}

private struct TicMacEnergySavingKey: EnvironmentKey {
    static let defaultValue = false
}

public extension EnvironmentValues {
    /// False in snapshots (ImageRenderer) and when motion should be avoided: faces must then draw
    /// the settled state with no flip or transition animation.
    var ticMacAnimationsEnabled: Bool {
        get { self[TicMacAnimationsEnabledKey.self] }
        set { self[TicMacAnimationsEnabledKey.self] = newValue }
    }

    /// True when the face is drawn small (gallery card, System Settings saver preview).
    /// Faces may drop fine detail (fewer rows, no unlit LED dots…) to stay legible and cheap.
    var ticMacIsThumbnail: Bool {
        get { self[TicMacIsThumbnailKey.self] }
        set { self[TicMacIsThumbnailKey.self] = newValue }
    }

    /// True while nobody can see the face. A live `ClockFaceView` then stops ticking and flipping
    /// (a flip in progress ends on its final glyph); when it turns false again, the face shows the
    /// current time at once, without animating what changed in the meantime.
    var ticMacIsPaused: Bool {
        get { self[TicMacIsPausedKey.self] }
        set { self[TicMacIsPausedKey.self] = newValue }
    }

    /// True while the Mac should save energy (see `EnergySaving`): faces then do the least work that
    /// still shows the time changing (at most one short flip per changed unit, no ripple when they
    /// appear, no decorative animation) and tick once a minute when they show no seconds. A live
    /// `ClockFaceView` sets it; snapshots draw with false.
    var ticMacEnergySaving: Bool {
        get { self[TicMacEnergySavingKey.self] }
        set { self[TicMacEnergySavingKey.self] = newValue }
    }
}

// MARK: - Face dispatcher

/// The single entry point used by the app (wallpaper windows, gallery) and by the screen saver.
/// It fills whatever frame it is given (full screen, thumbnail, any aspect ratio) and re-renders
/// on wall-clock boundaries (every minute, or every second when the face asks for it), at once
/// when the system's time zone or clock changes, and not at all while `ticMacIsPaused` is true.
/// A live face follows `EnergySaving.shared` (`ticMacEnergySaving`).
///
/// Every face is a View with `init(date: Date, settings: ClockSettings)` and a static
/// `updateInterval(for:)`; faces are pure functions of (date, settings) plus their own private
/// animation state, which is what makes deterministic snapshots possible.
public struct ClockFaceView: View {
    public var settings: ClockSettings
    /// When set, the face is drawn once at this date (snapshots); otherwise it follows the clock.
    public var fixedDate: Date?
    /// The part of the face to draw (see `ClockFaceHostView`).
    var part = ClockFacePart.whole

    @Environment(\.ticMacIsPaused) private var isPaused
    @Environment(\.ticMacAnimationsEnabled) private var animationsEnabled
    @ObservedObject private var energySaving = EnergySaving.shared
    /// Changed when the system's time zone or clock changes, so the face re-renders at once
    /// instead of at the next boundary.
    @State private var epoch = 0
    /// Whether the face was last rendered while paused: the next render then jumps to the current
    /// time without flipping, instead of turning every unit that changed in the meantime.
    @State private var showsPausedTime = false

    public init(settings: ClockSettings, fixedDate: Date? = nil) {
        self.settings = settings
        self.fixedDate = fixedDate
    }

    init(settings: ClockSettings, part: ClockFacePart) {
        self.settings = settings
        self.part = part
    }

    public var body: some View {
        Group {
            if let fixedDate {
                face(at: fixedDate)
            } else {
                TimelineView(ClockTickSchedule(interval: tickInterval, isPaused: isPaused, epoch: epoch)) { context in
                    face(at: context.date)
                        .onChange(of: context.date, initial: true) {
                            if showsPausedTime != isPaused { showsPausedTime = isPaused }
                        }
                }
                .environment(\.ticMacAnimationsEnabled, animationsEnabled && !isPaused && !showsPausedTime)
                .environment(\.ticMacEnergySaving, energySaving.isActive)
                .onChange(of: isPaused) { _, paused in
                    if paused { showsPausedTime = true }
                }
                .onReceive(Self.systemTimeChanges) { _ in epoch &+= 1 }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    @ViewBuilder
    private func face(at date: Date) -> some View {
        switch settings.face {
        case .airport: AirportBoardFace(date: date, settings: settings, part: part)
        case .station: StationBoardFace(date: date, settings: settings, part: part)
        case .retro: RetroFlipFace(date: date, settings: settings)
        }
    }

    /// A board part only changes on minute boundaries.
    private var tickInterval: TimeInterval {
        part == .board ? 60 : Self.updateInterval(for: settings, energySaving: energySaving.isActive)
    }

    /// Posted when the user or the network changes the time zone or the clock.
    private static var systemTimeChanges: AnyPublisher<Notification, Never> {
        let center = NotificationCenter.default
        return center.publisher(for: .NSSystemTimeZoneDidChange)
            .merge(with: center.publisher(for: .NSSystemClockDidChange))
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    /// Seconds between re-renders for the given settings (1 or 60), when saving energy
    /// (`ticMacEnergySaving`) or not.
    public static func updateInterval(for settings: ClockSettings, energySaving: Bool = false) -> TimeInterval {
        switch settings.face {
        case .airport: return AirportBoardFace.updateInterval(for: settings)
        case .station: return StationBoardFace.updateInterval(for: settings, energySaving: energySaving)
        case .retro: return RetroFlipFace.updateInterval(for: settings)
        }
    }
}

/// What a `ClockFaceView` draws. A face whose clock changes more often than the rest of it is
/// drawn by `ClockFaceHostView` in two layers: the board, which only changes on minute
/// boundaries, and the clock above it on a clear background.
enum ClockFacePart {
    case whole, board, clock

    /// The layers `face` is drawn in, bottom to top.
    static func layers(of face: ClockFaceID) -> [ClockFacePart] {
        switch face {
        case .airport, .station: return [.board, .clock]
        case .retro: return [.whole]
        }
    }
}

/// Fires exactly on wall-clock boundaries (hh:mm:00 for 60 s, every :ss for 1 s), so a minute
/// flip happens when the minute actually changes, not up to a minute late.
public struct ClockTickSchedule: TimelineSchedule, Equatable {
    public var interval: TimeInterval
    /// When true, the schedule yields only its start date: the view renders once and stops.
    public var isPaused: Bool
    /// Not used for the dates: a new value makes TimelineView ask for the entries again, so the
    /// view re-renders at once.
    public var epoch: Int

    public init(interval: TimeInterval, isPaused: Bool = false, epoch: Int = 0) {
        self.interval = max(1, interval)
        self.isPaused = isPaused
        self.epoch = epoch
    }

    public func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        let step = interval
        let isPaused = isPaused
        // Align to multiples of `step` since 1970 (UTC). All time-zone offsets are whole minutes,
        // so this is also a local minute/second boundary.
        let aligned = (startDate.timeIntervalSince1970 / step).rounded(.down) * step
        var next = Date(timeIntervalSince1970: aligned)
        var first = true
        return AnyIterator {
            if first {
                first = false
                return startDate   // render immediately, then on every boundary
            }
            if isPaused { return nil }
            next = next.addingTimeInterval(step)
            return next
        }
    }
}

// MARK: - Snapshots

/// Renders a face to PNG without any window (used by `TicMac --snapshot` and by the build to make
/// the screen saver thumbnails), settled and as when no energy is being saved. Must run on the
/// main thread.
@MainActor
public enum ClockSnapshot {
    public static func pngData(
        settings: ClockSettings,
        date: Date,
        size: CGSize,
        scale: CGFloat = 1,
        thumbnail: Bool = false
    ) -> Data? {
        let view = ClockFaceView(settings: settings, fixedDate: date)
            .frame(width: size.width, height: size.height)
            .environment(\.ticMacAnimationsEnabled, false)
            .environment(\.ticMacEnergySaving, false)
            .environment(\.ticMacIsThumbnail, thumbnail)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let image = renderer.cgImage else { return nil }
        let rep = NSBitmapImageRep(cgImage: image)
        return rep.representation(using: .png, properties: [:])
    }
}
