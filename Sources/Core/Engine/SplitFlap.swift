import SwiftUI

// A split-flap ("a palette") display unit, as on departure boards and mechanical flip clocks.
// Each glyph is printed on a card split horizontally at a hinge: the upper half falls forward and
// down around the hinge, revealing the upper half of the next card behind it, and becomes the
// lower half of the next glyph when it lands.
//
// Two layers:
// - `SplitFlapFrame` draws ONE frame of a flip, as a pure function of `progress` (0…1). Use it for
//   static drawing and for deterministic snapshots of mid-flip frames.
// - `SplitFlapCell` owns the animation: when `value` changes it flips (optionally through the last
//   few glyphs of a `drum` before the new one, like a real board) and settles on the new value.

/// Glyph sequences printed on a unit's drum. A cell flips forward through the drum, wrapping around.
public enum SplitFlapDrum {
    /// Departure-board drum: blank, A–Z, 0–9 and a few signs.
    public static let board: [String] = {
        let letters: [String] = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { String($0) }
        let numbers: [String] = "0123456789".map { String($0) }
        let signs: [String] = [".", "-", "/", ":", "'", "+", "&"]
        return [" "] + letters + numbers + signs
    }()

    /// 0–9.
    public static let digits: [String] = "0123456789".map { String($0) }

    /// Blank then 0–9 (12 h hour tens, optional digits).
    public static let blankDigits: [String] = [" "] + digits

    /// The glyphs a unit shows turning from `from` to `to`, both included: forward through `drum`,
    /// wrapping around, with at most `intermediates` glyphs in between. A longer walk keeps the
    /// glyphs just before `to`, the ones that lead into it, and skips the others in its first flip.
    /// A direct flip when either glyph is not on the drum.
    public static func path(from: String, to: String, drum: [String]?, intermediates: Int = .max) -> [String] {
        guard from != to else { return [to] }
        guard let drum, let start = drum.firstIndex(of: from), let end = drum.firstIndex(of: to) else {
            return [from, to]
        }
        let distance = (end - start + drum.count) % drum.count
        let first = distance - min(max(intermediates, 0), distance - 1)
        return [from] + (first...distance).map { drum[(start + $0) % drum.count] }
    }
}

/// How a flip moves and is shaded.
public struct FlipAnimationStyle: Equatable, Sendable {
    public enum Curve: Equatable, Sendable {
        /// Constant speed: fast motor-driven board units.
        case linear
        /// Accelerates like a falling flap: big mechanical clock cards.
        case gravity
    }

    /// Seconds for one glyph-to-glyph flip (both halves).
    public var stepDuration: Double
    /// Seconds for the last flip of a sequence (lets a drum walk settle a bit slower), and for a
    /// single flip.
    public var finalStepDuration: Double
    /// Most glyphs a unit turns through between the old glyph and the new one (see
    /// `SplitFlapDrum.path`). A real unit walks its whole drum; cut short, a change of a whole
    /// board is over in under two seconds instead of keeping hundreds of units turning for four.
    public var maximumIntermediates: Int
    public var curve: Curve
    /// Rebound in degrees when the flap lands (0 = none).
    public var bounce: Double
    /// SwiftUI `rotation3DEffect` perspective (0 = orthographic, ~0.3–0.7 looks natural).
    public var perspective: CGFloat
    /// Maximum darkening (0…1) of the moving flap and of the half it falls onto.
    public var shading: Double
    /// Most times a second a flipping unit is redrawn (nil = at every display refresh): it only
    /// matters on displays faster than this. It limits the unit's own redraws, not the frames its
    /// hosting view processes, and its effect on a 120 Hz display was never measured: measure it
    /// there before relying on it for energy.
    public var maximumFrameRate: Double?

    public init(
        stepDuration: Double,
        finalStepDuration: Double? = nil,
        maximumIntermediates: Int = 4,
        curve: Curve = .linear,
        bounce: Double = 0,
        perspective: CGFloat = 0.5,
        shading: Double = 0.5,
        maximumFrameRate: Double? = nil
    ) {
        self.stepDuration = stepDuration
        self.finalStepDuration = finalStepDuration ?? stepDuration
        self.maximumIntermediates = maximumIntermediates
        self.curve = curve
        self.bounce = bounce
        self.perspective = perspective
        self.shading = shading
        self.maximumFrameRate = maximumFrameRate
    }

    /// Small, fast units of a departure board. A whole board can turn at once, and a flap this small
    /// and quick looks the same at 60 frames a second as at 120.
    public static let board = FlipAnimationStyle(
        stepDuration: 0.075, finalStepDuration: 0.12, curve: .linear, bounce: 0, perspective: 0.38, shading: 0.55,
        maximumFrameRate: 60
    )

    /// Large cards of a mechanical flip clock. Redrawn at most 60 times a second like the board
    /// units, so a faster display does not redraw a big card more often than a 60 Hz one.
    public static let card = FlipAnimationStyle(
        stepDuration: 0.55, curve: .gravity, bounce: 9, perspective: 0.32, shading: 0.5, maximumFrameRate: 60
    )

    /// Flap angle in degrees for a flip at `progress`: 0 = upper half upright (old glyph showing),
    /// 90 = flap edge-on at the hinge, 180 = flap down (new glyph showing).
    public func angle(at progress: Double) -> Double {
        let p = min(max(progress, 0), 1)
        switch curve {
        case .linear:
            return 180 * p
        case .gravity:
            guard bounce > 0 else { return 180 * pow(p, 1.7) }
            let fall = 0.78
            if p < fall { return 180 * pow(p / fall, 1.7) }
            let q = (p - fall) / (1 - fall)
            return 180 - bounce * sin(.pi * q) * (1 - q * 0.5)
        }
    }
}

/// One frame of a flip from `from` to `to`. With `from == to` (or progress 1) it is the static unit.
public struct SplitFlapFrame<Face: View>: View {
    public let from: String
    public let to: String
    public let progress: Double
    public let size: CGSize
    public let hingeGap: CGFloat
    public let style: FlipAnimationStyle
    public let face: (String) -> Face

    @Environment(\.displayScale) private var displayScale

    /// - Parameters:
    ///   - size: the whole unit (both halves plus the hinge gap).
    ///   - hingeGap: height of the dark slit between the halves.
    ///   - face: draws a complete card (background + glyph) filling the frame it is given; the frame
    ///     splits it in two halves, so centre the glyph vertically.
    public init(
        from: String,
        to: String,
        progress: Double,
        size: CGSize,
        hingeGap: CGFloat = 1,
        style: FlipAnimationStyle = .board,
        @ViewBuilder face: @escaping (String) -> Face
    ) {
        self.from = from
        self.to = to
        self.progress = progress
        self.size = size
        self.hingeGap = hingeGap
        self.style = style
        self.face = face
    }

    public var body: some View {
        if from == to || progress >= 1 {
            // At rest: one card cut at the hinge, half the views of a flip. Most units of a board
            // spend nearly all their time like this.
            face(to)
                .frame(width: size.width, height: size.height)
                .clipShape(HingeSlit(gap: hingeGap, scale: displayScale))
        } else {
            flipping
        }
    }

    private var flipping: some View {
        let theta = style.angle(at: progress)
        let upperFalling = theta < 90
        let half = max((size.height - hingeGap) / 2, 0)
        // Both moving halves stay in the view tree, the one not moving edge-on and hidden: inserting
        // and removing them at every half flip made a flipping unit about a quarter more expensive.
        let falling = min(theta, 90)
        let landing = max(180 - max(theta, 90), 0)

        return VStack(spacing: hingeGap) {
            ZStack {
                // Behind: the new glyph's upper half, uncovered as the flap falls.
                halfCard(to, upper: true, height: half)
                // The old glyph's upper half, rotating forward/down around the hinge (its bottom edge).
                halfCard(from, upper: true, height: half)
                    .shaded(style.shading * falling / 90)
                    .rotation3DEffect(
                        .degrees(-falling), axis: (x: 1, y: 0, z: 0),
                        anchor: .bottom, perspective: style.perspective
                    )
                    .opacity(upperFalling ? 1 : 0)
            }
            .zIndex(upperFalling ? 1 : 0)

            ZStack {
                // Behind: the old glyph's lower half, covered when the flap lands.
                halfCard(from, upper: false, height: half)
                    .shaded(upperFalling ? 0 : style.shading * 0.6 * min((theta - 90) / 90, 1))
                // The flap, now showing the new glyph's lower half, landing around the hinge (its top edge).
                halfCard(to, upper: false, height: half)
                    .shaded(style.shading * landing / 90)
                    .rotation3DEffect(
                        .degrees(landing), axis: (x: 1, y: 0, z: 0),
                        anchor: .top, perspective: style.perspective
                    )
                    .opacity(upperFalling ? 0 : 1)
            }
            .zIndex(upperFalling ? 0 : 1)
        }
        .frame(width: size.width, height: size.height)
        // Perspective makes a flap near edge-on wider than its unit. The unit's window hides the
        // excess, as the housing of a real unit does, so a flap never covers its neighbours.
        .clipped()
    }

    private func halfCard(_ glyph: String, upper: Bool, height: CGFloat) -> some View {
        face(glyph)
            .frame(width: size.width, height: size.height)
            .frame(width: size.width, height: height, alignment: upper ? .top : .bottom)
            .clipped()
    }
}

private extension View {
    /// Darkens the view by `amount` (0…1). A multiply keeps alpha, so the transparent parts of a
    /// face (rounded corners) stay transparent instead of turning grey.
    func shaded(_ amount: Double) -> some View {
        colorMultiply(Color(white: 1 - amount))
    }
}

/// The two halves of a card with the hinge slit between them cut out, so a card drawn once and
/// clipped by this looks like its two separately drawn halves. The cut is snapped to device pixels,
/// as layout snaps the halves of a flip, so the slit stays a crisp line.
private struct HingeSlit: Shape {
    var gap: CGFloat
    var scale: CGFloat

    func path(in rect: CGRect) -> Path {
        let half = max((rect.height - gap) / 2, 0)
        let upperEnd = snapped(half)
        let lowerStart = snapped(half + gap)
        var path = Path()
        path.addRect(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: upperEnd))
        path.addRect(CGRect(x: rect.minX, y: rect.minY + lowerStart, width: rect.width, height: rect.height - lowerStart))
        return path
    }

    private func snapped(_ value: CGFloat) -> CGFloat {
        scale > 0 ? (value * scale).rounded() / scale : value
    }
}

/// A self-animating split-flap unit. Give it the glyph to show; when the glyph changes it flips.
///
/// Identity matters: keep a cell at a stable position in the view tree (e.g. `ForEach` over column
/// indices, not over characters) so it flips in place instead of being recreated.
///
/// A unit only draws frames while it turns: waiting for its `delay` it shows the glyph it is about
/// to leave, drawn once. Saving energy (`ticMacEnergySaving`) it turns straight to the new glyph in
/// one flip, and it appears without flipping.
public struct SplitFlapCell<Face: View>: View {
    private let value: String
    private let size: CGSize
    private let drum: [String]?
    private let hingeGap: CGFloat
    private let style: FlipAnimationStyle
    private let delay: Double
    private let appearFrom: String?
    private let face: (String) -> Face

    @Environment(\.ticMacAnimationsEnabled) private var animationsEnabled
    @Environment(\.ticMacEnergySaving) private var energySaving
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The change being shown, from the change of `value` until the unit rests on it.
    @State private var run: SplitFlapRun?
    /// Whether the run's delay is over: only then is the unit redrawn at every display refresh.
    @State private var isFlipping = false
    /// Starts the run's flips when its delay is over, then ends the run.
    @State private var timer: Task<Void, Never>?

    /// - Parameters:
    ///   - value: glyph to display (usually one character; any short string works).
    ///   - size: size of the whole unit.
    ///   - drum: if set, the unit flips through the glyphs of this drum that lead to the new one.
    ///   - delay: seconds to wait before flipping (stagger units so a row ripples, like a real board).
    ///   - appearFrom: if set, the unit flips once from this glyph to `value` when it first appears.
    ///   - face: draws a complete card for a glyph (see `SplitFlapFrame`).
    public init(
        _ value: String,
        size: CGSize,
        drum: [String]? = nil,
        hingeGap: CGFloat = 1,
        style: FlipAnimationStyle = .board,
        delay: Double = 0,
        appearFrom: String? = nil,
        @ViewBuilder face: @escaping (String) -> Face
    ) {
        self.value = value
        self.size = size
        self.drum = drum
        self.hingeGap = hingeGap
        self.style = style
        self.delay = delay
        self.appearFrom = appearFrom
        self.face = face
    }

    public var body: some View {
        content
            .frame(width: size.width, height: size.height)
            .onChange(of: value) { oldValue, newValue in
                begin(from: run?.position(at: Date()).settledGlyph ?? oldValue, to: newValue, drum: drum)
            }
            .onChange(of: animationsEnabled) { _, enabled in
                // Turned off mid-change (the face was paused): the unit rests on its final glyph.
                if !enabled { settle() }
            }
            .onAppear {
                // A single flip, not a drum walk.
                if let appearFrom, !energySaving { begin(from: appearFrom, to: value, drum: nil) }
            }
            .onDisappear { settle() }
    }

    // One timeline for the unit's whole life, paused while the unit rests or waits, so starting and
    // ending a flip only change what its frame shows, not the views that draw it.
    private var content: some View {
        let isTurning = animationsEnabled && isFlipping
        let schedule = AnimationTimelineSchedule(
            minimumInterval: style.maximumFrameRate.map { 1 / $0 }, paused: !isTurning
        )
        return TimelineView(schedule) { timeline in
            let position = isTurning ? run?.position(at: timeline.date) : nil
            // At rest, or waiting for its delay on the glyph it is about to leave.
            let glyph = animationsEnabled ? (run?.sequence[0] ?? value) : value
            frame(from: position?.from ?? glyph, to: position?.to ?? glyph, progress: position?.progress ?? 1)
        }
    }

    private func frame(from: String, to: String, progress: Double) -> some View {
        SplitFlapFrame(
            from: from, to: to, progress: progress, size: size,
            hingeGap: hingeGap, style: style, face: face
        )
    }

    private func begin(from: String, to: String, drum: [String]?) {
        settle()
        guard animationsEnabled, !reduceMotion, from != to else { return }
        let sequence = SplitFlapDrum.path(
            from: from, to: to, drum: energySaving ? nil : drum, intermediates: style.maximumIntermediates
        )
        let run = SplitFlapRun(sequence: sequence, start: Date().addingTimeInterval(delay), style: style)
        self.run = run
        isFlipping = delay <= 0
        timer = Task {
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                isFlipping = true
            }
            try? await Task.sleep(for: .seconds(run.duration))
            guard !Task.isCancelled else { return }
            settle()
        }
    }

    /// Ends any change at once: the unit rests on `value`.
    private func settle() {
        timer?.cancel()
        timer = nil
        run = nil
        isFlipping = false
    }
}

/// A change of a unit's glyph: the glyphs it turns through and when its first flip starts.
struct SplitFlapRun {
    /// At least two glyphs: the one the unit leaves and the one it settles on.
    let sequence: [String]
    let start: Date
    let style: FlipAnimationStyle

    /// Seconds from the start of the first flip to the end of the last.
    var duration: Double {
        Double(max(sequence.count - 2, 0)) * style.stepDuration + style.finalStepDuration
    }

    struct Position {
        var from: String
        var to: String
        var progress: Double
        /// The glyph a re-targeted run should start from.
        var settledGlyph: String
    }

    func position(at date: Date) -> Position {
        let steps = sequence.count - 1
        var t = date.timeIntervalSince(start)
        if t <= 0 {
            return Position(from: sequence[0], to: sequence[0], progress: 1, settledGlyph: sequence[0])
        }
        for step in 0..<steps {
            let duration = step == steps - 1 ? style.finalStepDuration : style.stepDuration
            if t < duration {
                return Position(
                    from: sequence[step], to: sequence[step + 1],
                    progress: t / duration, settledGlyph: sequence[step + 1]
                )
            }
            t -= duration
        }
        let last = sequence[steps]
        return Position(from: last, to: last, progress: 1, settledGlyph: last)
    }
}
