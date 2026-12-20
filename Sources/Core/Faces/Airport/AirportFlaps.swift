import SwiftUI

enum AirportPalette {
    static let housing = LinearGradient(
        colors: [Color(red: 0.052, green: 0.055, blue: 0.063), Color(red: 0.026, green: 0.027, blue: 0.032)],
        startPoint: .top, endPoint: .bottom
    )
    static let bandFill = LinearGradient(
        colors: [Color(red: 0.088, green: 0.090, blue: 0.101), Color(red: 0.066, green: 0.068, blue: 0.077)],
        startPoint: .top, endPoint: .bottom
    )
    static let bandEdge = Color(white: 0.21)
    static let axle = Color(white: 0.27)
    static let rule = Color(white: 0.17)
    static let flapFill = LinearGradient(
        colors: [Color(red: 0.158, green: 0.161, blue: 0.173), Color(red: 0.112, green: 0.114, blue: 0.124)],
        startPoint: .top, endPoint: .bottom
    )
    static let boardInk = Color(red: 0.929, green: 0.929, blue: 0.929)
    static let clockInk = Color(red: 1, green: 0.780, blue: 0.173)
    static let title = Color(white: 0.92)
    static let label = Color(white: 0.62)
    static let labelDim = Color(white: 0.40)
}

extension AirportInk {
    var color: Color {
        switch self {
        case .board: return AirportPalette.boardInk
        case .clock: return AirportPalette.clockInk
        }
    }
}

extension FlipAnimationStyle {
    /// The big clock units: heavier flaps that fall a little slower than the small board units,
    /// redrawn at most 60 times a second like them.
    static let airportClock = FlipAnimationStyle(
        stepDuration: 0.12, finalStepDuration: 0.24, curve: .gravity, bounce: 3, perspective: 0.45, shading: 0.5,
        maximumFrameRate: 60
    )
}

/// Glyph sequences of the airport units.
enum AirportDrum: Equatable {
    case board, digits, hourTens24, hourTens12, minuteTens, meridiem

    var glyphs: [String] {
        switch self {
        case .board: return SplitFlapDrum.board
        case .digits: return SplitFlapDrum.digits
        case .hourTens24: return ["0", "1", "2"]
        case .hourTens12: return ["0", "1"]
        case .minuteTens: return ["0", "1", "2", "3", "4", "5"]
        case .meridiem: return ["AM", "PM"]
        }
    }
}

/// A complete card: the dark flap and its glyph (SplitFlapFrame splits it at the hinge).
struct AirportFlapCard: View {
    let glyph: String
    let metrics: AirportFlapMetrics

    var body: some View {
        RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
            .fill(AirportPalette.flapFill)
            .overlay {
                Text(glyph)
                    .font(.system(size: metrics.fontSize, weight: .semibold).width(.condensed))
                    .foregroundStyle(metrics.ink.color)
                    .fixedSize()
            }
            .overlay {
                if metrics.hingeShadow {
                    // The upper flap shades the top of the lower one, glyph included.
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.5),
                            .init(color: .black.opacity(0.3), location: 0.5),
                            .init(color: .clear, location: 0.64),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                }
            }
    }
}

/// One split-flap unit. Equatable so a re-render only touches units whose glyph changed.
struct AirportFlap: View, Equatable {
    let glyph: String
    let metrics: AirportFlapMetrics
    let drum: AirportDrum
    let style: FlipAnimationStyle
    let delay: Double
    /// Whether the unit flips in from blank when the face appears.
    var flipsIn = false

    var body: some View {
        SplitFlapCell(
            glyph, size: metrics.size, drum: drum.glyphs, hingeGap: metrics.hingeGap,
            style: style, delay: delay, appearFrom: flipsIn ? " " : nil
        ) { glyph in
            AirportFlapCard(glyph: glyph, metrics: metrics)
        }
    }
}

/// When the units of the board start flipping after a change: a sweep left to right, across both
/// panels of an ultrawide board, and top to bottom, plus a little fixed jitter, so changes ripple
/// across the board like on a real one. The sweep takes as long on any board, so even a change of
/// the whole board is over in under two seconds whatever the screen.
struct AirportRipple: Equatable {
    /// Rows of a panel.
    let rows: Int
    /// Grid positions of a row.
    let positions: Int
    let panels: Int

    private static let across = 0.9
    private static let down = 0.35
    private static let jitter = 0.05

    /// Seconds before the unit at grid `position` of departure row `index` starts flipping (the
    /// rows of the left panel come first, as in `AirportLayout.rowOrigin`).
    func delay(row index: Int, position: Int) -> Double {
        let rows = max(self.rows, 1)
        let panel = min(index / rows, panels - 1)
        let row = index - panel * rows
        let stride = positions + AirportLayout.panelGap
        let column = panel * stride + position
        let columns = panels * stride - AirportLayout.panelGap
        let jitter = Double((row &* 92_821 ^ column &* 68_917) & 0xFF) / 255
        return Self.across * Double(column) / Double(max(columns - 1, 1))
            + Self.down * Double(row) / Double(max(rows - 1, 1))
            + Self.jitter * jitter
    }
}

/// One departure: a unit per grid position of its fields, plus the status lamp.
struct AirportDepartureRow: View, Equatable {
    let glyphs: [String]
    let lamp: AirportLamp
    let geometry: AirportRowGeometry
    let ripple: AirportRipple
    let index: Int

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(geometry.unitPositions.indices, id: \.self) { slot in
                let position = geometry.unitPositions[slot]
                AirportFlap(
                    glyph: slot < glyphs.count ? glyphs[slot] : " ",
                    metrics: geometry.flap,
                    drum: .board,
                    style: .board,
                    delay: ripple.delay(row: index, position: position)
                )
                .equatable()
                .offset(x: CGFloat(position) * geometry.pitch)
            }
            AirportRowLamp(
                lamp: lamp, diameter: geometry.lampDiameter,
                delay: ripple.delay(row: index, position: geometry.lampPosition)
            )
            .offset(
                x: CGFloat(geometry.lampPosition) * geometry.pitch + (geometry.flap.size.width - geometry.lampDiameter) / 2,
                y: (geometry.flap.size.height - geometry.lampDiameter) / 2
            )
        }
        .frame(width: geometry.width, height: geometry.flap.size.height, alignment: .topLeading)
    }
}

/// The date at the right end of the header ("SAB 19 DIC").
struct AirportDateFlaps: View, Equatable {
    let glyphs: [String]
    let geometry: AirportRowGeometry
    let ripple: AirportRipple

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(glyphs.indices, id: \.self) { index in
                AirportFlap(
                    glyph: glyphs[index], metrics: geometry.flap, drum: .board, style: .board,
                    delay: ripple.delay(row: 0, position: index)
                )
                .equatable()
                .offset(x: CGFloat(index) * geometry.pitch)
            }
        }
    }
}

/// The time on big yellow flaps, with painted colons and, in 12 h mode, a small AM/PM flap. When the
/// face appears the board is there at once and only these few units flip in: hundreds of board
/// units flipping in kept a core busy for a second.
struct AirportClock: View, Equatable {
    let digits: [String]
    let meridiem: String?
    let use24Hour: Bool
    let geometry: AirportClockGeometry

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(digits.indices, id: \.self) { index in
                AirportFlap(
                    glyph: digits[index], metrics: geometry.flap, drum: drum(at: index), style: .airportClock,
                    // Right to left, like a carry: the hour follows the minutes it rolls over from.
                    delay: Double(digits.count - 1 - index) * 0.07,
                    flipsIn: true
                )
                .equatable()
                .overlay {
                    if geometry.showsAxlePins { AirportAxlePins(size: geometry.flap.size) }
                }
                .offset(x: geometry.unitX(index), y: geometry.origin.y)
            }
            ForEach(0..<max(digits.count / 2 - 1, 0), id: \.self) { pair in
                AirportColon(width: geometry.colonWidth, height: geometry.flap.size.height)
                    .offset(x: geometry.colonX(after: pair), y: geometry.origin.y)
            }
            if let meridiem, let metrics = geometry.meridiem {
                AirportFlap(glyph: meridiem, metrics: metrics, drum: .meridiem, style: .board, delay: 0.3, flipsIn: true)
                    .equatable()
                    .offset(x: geometry.meridiemOrigin.x, y: geometry.meridiemOrigin.y)
            }
        }
    }

    private func drum(at index: Int) -> AirportDrum {
        switch index {
        case 0: return use24Hour ? .hourTens24 : .hourTens12
        case 2, 4: return .minuteTens
        default: return .digits
        }
    }
}

/// The ends of a big unit's axle, at both sides of the hinge.
struct AirportAxlePins: View {
    let size: CGSize

    var body: some View {
        let pin = CGSize(width: max(2, (size.height * 0.016).rounded()), height: max(4, (size.height * 0.07).rounded()))
        HStack(spacing: 0) {
            ForEach(0..<2, id: \.self) { side in
                if side == 1 { Spacer(minLength: 0) }
                RoundedRectangle(cornerRadius: pin.width / 2, style: .continuous)
                    .fill(AirportPalette.axle)
                    .frame(width: pin.width, height: pin.height)
            }
        }
        .frame(width: size.width + pin.width, height: size.height)
    }
}

/// Two painted dots between the clock pairs.
struct AirportColon: View {
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let dot = (height * 0.085).rounded()
        VStack(spacing: (height * 0.26).rounded()) {
            ForEach(0..<2, id: \.self) { _ in
                RoundedRectangle(cornerRadius: dot * 0.25, style: .continuous)
                    .fill(AirportPalette.clockInk)
                    .frame(width: dot, height: dot)
            }
        }
        .frame(width: width, height: height)
    }
}

/// A row's status lamp, wired into the ripple like the flaps: after a change it keeps its old state
/// until the ripple reaches it, then switches at once, as a lamp does, while the remark next to it
/// turns.
struct AirportRowLamp: View {
    let lamp: AirportLamp
    let diameter: CGFloat
    let delay: Double

    @Environment(\.ticMacAnimationsEnabled) private var animationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var held: AirportLamp?
    @State private var timer: Task<Void, Never>?

    var body: some View {
        AirportLampView(lamp: held ?? lamp, diameter: diameter)
            .onChange(of: lamp) { oldValue, _ in hold(held ?? oldValue) }
            .onChange(of: animationsEnabled) { _, enabled in
                // Turned off while the ripple runs (the face was paused): show the lamp now.
                if !enabled { release() }
            }
            .onDisappear { release() }
    }

    /// Shows `state` instead of the current lamp until the ripple reaches the lamp. A timer rather
    /// than an animation: the lamp draws nothing while it waits.
    private func hold(_ state: AirportLamp) {
        release()
        guard animationsEnabled, !reduceMotion, state != lamp else { return }
        held = state
        timer = Task {
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { release() }
        }
    }

    /// Shows the current lamp, ending any hold.
    private func release() {
        timer?.cancel()
        timer = nil
        held = nil
    }
}

/// A round status lamp. Lit lamps get a soft halo (a radial gradient, no blur).
struct AirportLampView: View {
    let lamp: AirportLamp
    let diameter: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [color.opacity(lamp == .off ? 0 : 0.3), color.opacity(0)],
                    center: .center, startRadius: diameter * 0.3, endRadius: diameter * 1.3
                ))
                .frame(width: diameter * 2.6, height: diameter * 2.6)
            Circle()
                .fill(RadialGradient(
                    colors: [highlight, color], center: UnitPoint(x: 0.4, y: 0.35),
                    startRadius: 0, endRadius: diameter * 0.6
                ))
                .frame(width: diameter, height: diameter)
        }
        .frame(width: diameter, height: diameter)
    }

    private var color: Color {
        switch lamp {
        case .off: return Color(white: 0.15)
        case .green: return Color(red: 0.20, green: 0.84, blue: 0.42)
        case .amber: return Color(red: 1, green: 0.67, blue: 0.10)
        case .red: return Color(red: 1, green: 0.27, blue: 0.22)
        }
    }

    private var highlight: Color {
        switch lamp {
        case .off: return Color(white: 0.24)
        case .green: return Color(red: 0.72, green: 1, blue: 0.80)
        case .amber: return Color(red: 1, green: 0.90, blue: 0.62)
        case .red: return Color(red: 1, green: 0.72, blue: 0.66)
        }
    }
}
