import SwiftUI

// A split-flap ("a palette") display unit, as on departure boards and mechanical flip clocks.
// Each glyph is printed on a card split horizontally at a hinge: the upper half falls forward and
// down around the hinge, revealing the upper half of the next card behind it, and becomes the
// lower half of the next glyph when it lands.
//
// Two layers:
// - `SplitFlapFrame` draws ONE frame of a flip, as a pure function of `progress` (0…1). Use it for
//   static drawing and for deterministic snapshots of mid-flip frames.
// - `SplitFlapCell` owns the animation: when `value` changes it flips (optionally through every
//   intermediate glyph of a `drum`, like a real board) and settles on the new value.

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

    /// Every glyph from `from` to `to` walking forward through `drum` (both ends included).
    /// Falls back to a direct single flip when either glyph is not on the drum.
    public static func path(from: String, to: String, drum: [String]?) -> [String] {
        guard from != to else { return [to] }
        guard let drum, let start = drum.firstIndex(of: from), let end = drum.firstIndex(of: to) else {
            return [from, to]
        }
        var sequence = [from]
        var index = start
        while index != end {
            index = (index + 1) % drum.count
            sequence.append(drum[index])
        }
        return sequence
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
    /// Seconds for the last flip of a sequence (lets a long drum run settle a bit slower).
    public var finalStepDuration: Double
    public var curve: Curve
    /// Rebound in degrees when the flap lands (0 = none).
    public var bounce: Double
    /// SwiftUI `rotation3DEffect` perspective (0 = orthographic, ~0.3–0.7 looks natural).
    public var perspective: CGFloat
    /// Maximum darkening (0…1) of the moving flap and of the half it falls onto.
    public var shading: Double
    /// Most times a second a flipping unit is redrawn (nil = at every display refresh). This limits
    /// the unit's own redraws, not the frames its hosting view processes: on a 60 Hz display it was
    /// not measured to save any CPU. Measure on a 120 Hz display before relying on it for energy.
    public var maximumFrameRate: Double?

    public init(
        stepDuration: Double,
        finalStepDuration: Double? = nil,
        curve: Curve = .linear,
        bounce: Double = 0,
        perspective: CGFloat = 0.5,
        shading: Double = 0.5,
        maximumFrameRate: Double? = nil
    ) {
        self.stepDuration = stepDuration
        self.finalStepDuration = finalStepDuration ?? stepDuration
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

    /// Large cards of a mechanical flip clock.
    public static let card = FlipAnimationStyle(
        stepDuration: 0.55, curve: .gravity, bounce: 9, perspective: 0.32, shading: 0.5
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

        return VStack(spacing: hingeGap) {
            ZStack {
                // Behind: the new glyph's upper half, uncovered as the flap falls.
                halfCard(to, upper: true, height: half)
                if upperFalling {
                    // The old glyph's upper half, rotating forward/down around the hinge (its bottom edge).
                    halfCard(from, upper: true, height: half)
                        .shaded(style.shading * theta / 90)
                        .rotation3DEffect(
                            .degrees(-theta), axis: (x: 1, y: 0, z: 0),
                            anchor: .bottom, perspective: style.perspective
                        )
                }
            }
            .zIndex(upperFalling ? 1 : 0)

            ZStack {
                // Behind: the old glyph's lower half, covered when the flap lands.
                halfCard(from, upper: false, height: half)
                    .shaded(upperFalling ? 0 : style.shading * 0.6 * min((theta - 90) / 90, 1))
                if !upperFalling {
                    // The flap, now showing the new glyph's lower half, landing around the hinge (its top edge).
                    halfCard(to, upper: false, height: half)
                        .shaded(style.shading * max(180 - theta, 0) / 90)
                        .rotation3DEffect(
                            .degrees(180 - theta), axis: (x: 1, y: 0, z: 0),
                            anchor: .top, perspective: style.perspective
                        )
                }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var sequence: [String] = []
    @State private var startDate = Date.distantPast
    @State private var isAnimating = false
    @State private var generation = 0

    /// - Parameters:
    ///   - value: glyph to display (usually one character; any short string works).
    ///   - size: size of the whole unit.
    ///   - drum: if set, the unit flips through every intermediate glyph of this drum.
    ///   - delay: seconds to wait before flipping (stagger units so a row ripples, like a real board).
    ///   - appearFrom: if set, the unit flips from this glyph to `value` when it first appears.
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
                let current = isAnimating ? position(at: Date()).settledGlyph : oldValue
                begin(from: current, to: newValue)
            }
            .onChange(of: animationsEnabled) { _, enabled in
                // Turned off mid-flip (the face was paused): the unit rests on its final glyph.
                if !enabled { settle() }
            }
            .onAppear {
                if let appearFrom, appearFrom != value { begin(from: appearFrom, to: value) }
            }
    }

    @ViewBuilder
    private var content: some View {
        if isAnimating, animationsEnabled, sequence.count >= 2 {
            TimelineView(.animation(minimumInterval: style.maximumFrameRate.map { 1 / $0 })) { timeline in
                let pos = position(at: timeline.date)
                frame(from: pos.from, to: pos.to, progress: pos.progress)
            }
        } else {
            frame(from: value, to: value, progress: 1)
        }
    }

    private func frame(from: String, to: String, progress: Double) -> some View {
        SplitFlapFrame(
            from: from, to: to, progress: progress, size: size,
            hingeGap: hingeGap, style: style, face: face
        )
    }

    private func begin(from: String, to: String) {
        settle()
        guard animationsEnabled, !reduceMotion, from != to else { return }
        let path = SplitFlapDrum.path(from: from, to: to, drum: drum)
        guard path.count >= 2 else { return }
        sequence = path
        startDate = Date()
        isAnimating = true
        let token = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + totalDuration(steps: path.count - 1) + 0.05) {
            if generation == token { isAnimating = false }
        }
    }

    /// Ends any flip: the unit shows `value`.
    private func settle() {
        generation &+= 1
        isAnimating = false
    }

    private func totalDuration(steps: Int) -> Double {
        delay + Double(max(steps - 1, 0)) * style.stepDuration + style.finalStepDuration
    }

    private struct Position {
        var from: String
        var to: String
        var progress: Double
        /// The glyph a re-targeted flip should start from.
        var settledGlyph: String
    }

    private func position(at date: Date) -> Position {
        guard sequence.count >= 2 else { return Position(from: value, to: value, progress: 1, settledGlyph: value) }
        let steps = sequence.count - 1
        var t = date.timeIntervalSince(startDate) - delay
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
