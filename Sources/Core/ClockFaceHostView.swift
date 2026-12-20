import AppKit
import SwiftUI

/// A live clock face for AppKit: the wallpaper windows and the screen saver show their face
/// through it. It fills its bounds, under the menu bar and the notch too.
///
/// A face whose clock changes more often than the rest of it (the airport board: departures once
/// a minute, the clock up to every second) is drawn in two sibling hosting views, the clock above
/// the board. Every frame of a flip makes its hosting view process everything that view holds, so
/// in one view the clock's flips would reprocess the hundreds of units of the board at every frame.
/// Other faces take a single hosting view.
@MainActor
public final class ClockFaceHostView: NSView {
    /// When the face is drawn in its simplified thumbnail style (`ticMacIsThumbnail`).
    public enum Thumbnail: Sendable {
        case never
        case always
        /// When the view is narrower than this many points.
        case narrowerThan(CGFloat)
    }

    /// The face and its options. A different face gets new hosting views and appears as at launch;
    /// any other change updates the face in place.
    public var settings: ClockSettings {
        get { state.settings }
        set {
            guard newValue != state.settings else { return }
            let faceChanged = newValue.face != state.settings.face
            state.settings = newValue
            if faceChanged { makeLayers() }
        }
    }

    /// While true the face does no work at all: no ticks, no flips (one in progress ends on its
    /// final glyph). When it turns false, the face shows the current time at once, without
    /// animating what changed in the meantime.
    public var isPaused: Bool {
        get { state.isPaused }
        set { if newValue != state.isPaused { state.isPaused = newValue } }
    }

    private let state: ClockFaceHostState
    private let thumbnail: Thumbnail

    public init(settings: ClockSettings, thumbnail: Thumbnail = .never) {
        state = ClockFaceHostState(settings: settings)
        self.thumbnail = thumbnail
        super.init(frame: .zero)
        makeLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Replaces the hosting views with one per layer of the current face, bottom to top.
    private func makeLayers() {
        subviews = ClockFacePart.layers(of: state.settings.face).map { part in
            let layer = NSHostingView(rootView: ClockFaceLayerView(state: state, part: part, thumbnail: thumbnail))
            layer.sizingOptions = []   // sized by this view, never by SwiftUI
            layer.frame = bounds
            layer.autoresizingMask = [.width, .height]
            return layer
        }
    }
}

/// What the hosting views of one `ClockFaceHostView` share.
@MainActor
final class ClockFaceHostState: ObservableObject {
    @Published var settings: ClockSettings
    @Published var isPaused = false

    init(settings: ClockSettings) {
        self.settings = settings
    }
}

/// The SwiftUI root of one hosting view.
private struct ClockFaceLayerView: View {
    @ObservedObject var state: ClockFaceHostState
    let part: ClockFacePart
    let thumbnail: ClockFaceHostView.Thumbnail

    var body: some View {
        GeometryReader { proxy in
            ClockFaceView(settings: state.settings, part: part)
                .environment(\.ticMacIsThumbnail, thumbnail.applies(to: proxy.size))
        }
        .environment(\.ticMacIsPaused, state.isPaused)
        .ignoresSafeArea()
    }
}

private extension ClockFaceHostView.Thumbnail {
    func applies(to size: CGSize) -> Bool {
        switch self {
        case .never: return false
        case .always: return true
        case .narrowerThan(let width): return size.width < width
        }
    }
}
