import SwiftUI

/// One train row: the lit LEDs of its modules (the modules themselves are in the backdrop).
///
/// Equatable on its train, so it is redrawn only when the train changes. When a train leaves,
/// the next one scrolls up into the row one LED at a time, like an LED board refreshing a line.
struct StationRowView: View, Equatable {
    let departure: StationDeparture
    let layout: StationLayout
    let use24Hour: Bool
    /// Seconds to wait before scrolling, so the rows refresh one after another.
    let refreshDelay: Double

    @Environment(\.ticMacAnimationsEnabled) private var animationsEnabled
    @Environment(\.ticMacEnergySaving) private var energySaving
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var refresh: Refresh?

    private struct Refresh: Equatable {
        let outgoing: [StationDot]
        let start: Date
    }

    private static let stepDuration = 0.045

    nonisolated static func == (lhs: StationRowView, rhs: StationRowView) -> Bool {
        lhs.departure == rhs.departure && lhs.layout == rhs.layout
            && lhs.use24Hour == rhs.use24Hour && lhs.refreshDelay == rhs.refreshDelay
    }

    var body: some View {
        let dots = Self.dots(for: departure, layout: layout, use24Hour: use24Hour)
        Group {
            if let refresh {
                TimelineView(.animation(minimumInterval: Self.stepDuration)) { timeline in
                    leds(Self.scrolled(from: refresh.outgoing, to: dots, step: step(at: timeline.date, of: refresh)))
                }
            } else {
                leds(dots)
            }
        }
        .frame(width: layout.boardWidth, height: layout.rowHeight)
        .onChange(of: departure) { old, new in
            guard old.id != new.id, scrolls else { return }
            refresh = Refresh(outgoing: Self.dots(for: old, layout: layout, use24Hour: use24Hour), start: Date())
        }
        .onChange(of: scrolls) { _, scrolls in
            // Turned off mid-scroll (the face was paused, say): the row shows its train at once.
            if !scrolls { refresh = nil }
        }
        .task(id: refresh?.start) {
            guard refresh != nil else { return }
            let duration = refreshDelay + Double(StationLayout.rowDots + 1) * Self.stepDuration
            do {
                try await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
                refresh = nil
            } catch {
                // Cancelled by a newer refresh, which owns the state now.
            }
        }
    }

    /// Whether a new train scrolls in: not in snapshots, while paused, with Reduce Motion or while
    /// saving energy, when it just replaces the old one.
    private var scrolls: Bool {
        animationsEnabled && !reduceMotion && !energySaving
    }

    private func leds(_ dots: [StationDot]) -> some View {
        let pitch = layout.pitch
        return Canvas { context, _ in
            StationLED.paintLit(dots, origin: .zero, pitch: pitch, tone: .bright, in: context)
        }
    }

    private func step(at date: Date, of refresh: Refresh) -> Int {
        let elapsed = date.timeIntervalSince(refresh.start) - refreshDelay
        return min(max(Int(elapsed / Self.stepDuration), 0), StationLayout.rowDots)
    }

    /// The outgoing train moved up by `step` LEDs and the incoming one following it from below,
    /// both cut to the row's modules.
    private static func scrolled(from outgoing: [StationDot], to incoming: [StationDot], step: Int) -> [StationDot] {
        let rows = StationLayout.rowDots
        let up = outgoing.map { StationDot(x: $0.x, y: $0.y - step) }
        let below = incoming.map { StationDot(x: $0.x, y: $0.y + rows - step) }
        return (up + below).filter { (0..<rows).contains($0.y) }
    }

    // MARK: - Text

    /// The row's lit LEDs, in board LEDs (x) and row LEDs (y).
    private static func dots(for departure: StationDeparture, layout: StationLayout, use24Hour: Bool) -> [StationDot] {
        let font = StationDotFont.text
        var dots: [StationDot] = []

        func add(_ text: String, at x: Int, maxWidth: Int) {
            dots += font.dots(of: text, maxWidth: maxWidth).map {
                StationDot(x: $0.x + x, y: $0.y + StationLayout.rowTextTop)
            }
        }
        // Numbers are right-aligned in a box as wide as the column's widest value, centred in the module.
        func addNumber(_ text: String, in column: StationLayout.Column) {
            let box = font.width(of: column.kind.widestValue ?? text)
            let boxStart = column.start + (column.width - box) / 2
            add(text, at: boxStart + box - font.width(of: text), maxWidth: column.textWidth)
        }

        for column in layout.columns {
            switch column.kind {
            case .train:
                let numberX = layout.trainNumberOffset
                add(layout.label(for: departure.category), at: column.textStart, maxWidth: numberX)
                add(String(departure.number), at: column.textStart + numberX, maxWidth: column.textWidth - numberX)
            case .destination:
                let name = departure.destination.name
                let fits = font.width(of: name) <= column.textWidth
                add(fits ? name : departure.destination.shortName, at: column.textStart, maxWidth: column.textWidth)
            case .stops:
                let stops = StationLayout.stopsText(departure.destination.stops, fitting: column.textWidth)
                add(stops, at: column.textStart, maxWidth: column.textWidth)
            case .time:
                let reading = ClockReading(date: departure.scheduled, use24Hour: use24Hour)
                let hour = reading.hourText.trimmingCharacters(in: .whitespaces)
                addNumber("\(hour):\(reading.minuteText)", in: column)
            case .delay:
                if departure.delay > 0 {
                    addNumber("\(departure.delay)'", in: column)
                }
            case .platform:
                addNumber(String(departure.platform), in: column)
            }
        }
        return dots
    }
}
