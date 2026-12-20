import SwiftUI

/// The big clock's characters and where they sit, in clock LEDs from the time's top-left corner.
struct StationClockLine: Equatable {
    struct Glyph: Equatable {
        let character: Character
        /// Set in the small font (AM/PM) on the digits' baseline, instead of the clock font.
        let isSmall: Bool
        let x: Int
        let y: Int
        /// False for a colon during its dark second.
        let isLit: Bool
    }

    let glyphs: [Glyph]
    let width: Int

    /// Blank LEDs on each side of a colon, and before AM/PM.
    private static let colonSpacing = 2
    private static let meridiemSpacing = 4

    init(hour: String, minute: String, second: String?, meridiem: String?, colonLit: Bool) {
        let digits = StationDotFont.clock
        var glyphs: [Glyph] = []
        var x = 0

        /// Appends `text`, `gapBefore` LEDs after the previous glyph.
        func place(_ text: String, gapBefore: Int, isSmall: Bool = false, isLit: Bool = true) {
            let font = isSmall ? StationDotFont.clockSmall : digits
            for (index, character) in text.enumerated() {
                if !glyphs.isEmpty { x += index == 0 ? gapBefore : font.spacing }
                let y = isSmall ? digits.height - font.height : 0
                glyphs.append(Glyph(character: character, isSmall: isSmall, x: x, y: y, isLit: isLit))
                x += font.glyph(for: character).width
            }
        }

        place(hour, gapBefore: 0)
        place(":", gapBefore: Self.colonSpacing, isLit: colonLit)
        place(minute, gapBefore: Self.colonSpacing)
        if let second {
            place(":", gapBefore: Self.colonSpacing, isLit: colonLit)
            place(second, gapBefore: Self.colonSpacing)
        }
        if let meridiem {
            place(meridiem, gapBefore: Self.meridiemSpacing, isSmall: true)
        }
        self.glyphs = glyphs
        width = x
    }

    /// The time as the board shows it. Without seconds the colon blinks, lit on even seconds,
    /// unless `colonBlinks` is false: then it stays lit.
    init(reading: ClockReading, showSeconds: Bool, colonBlinks: Bool) {
        self.init(
            hour: reading.hourText.trimmingCharacters(in: .whitespaces),
            minute: reading.minuteText,
            second: showSeconds ? reading.secondText : nil,
            meridiem: reading.meridiem,
            colonLit: showSeconds || !colonBlinks || reading.second % 2 == 0
        )
    }

    /// Width of the widest time these settings can show, in clock LEDs.
    static func maximumWidth(showSeconds: Bool, use24Hour: Bool) -> Int {
        StationClockLine(
            hour: "00", minute: "00", second: showSeconds ? "00" : nil,
            meridiem: use24Hour ? nil : "PM", colonLit: true
        ).width
    }
}

/// The big clock: one small view per character, so a tick redraws only what changed (the
/// blinking colon, the seconds), never the whole clock module.
struct StationClockView: View {
    let line: StationClockLine
    let grid: StationClockGrid

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(line.glyphs.enumerated()), id: \.offset) { _, glyph in
                StationClockGlyphView(glyph: glyph, pitch: grid.pitch)
                    .equatable()
                    // One LED of margin around each glyph keeps its glow inside the view.
                    .offset(
                        x: grid.origin.x + CGFloat(grid.lineStart + glyph.x - 1) * grid.pitch,
                        y: grid.origin.y + CGFloat(StationClockGrid.padding + glyph.y - 1) * grid.pitch
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct StationClockGlyphView: View, Equatable {
    let glyph: StationClockLine.Glyph
    let pitch: CGFloat

    var body: some View {
        let font = glyph.isSmall ? StationDotFont.clockSmall : StationDotFont.clock
        let bitmap = font.glyph(for: glyph.character)
        Canvas { context, _ in
            guard glyph.isLit else {
                // A canvas that draws nothing gives back its backing store, and the next lit second
                // allocates it again (tens of MB every second on a large display): an invisible dot
                // keeps it.
                context.fill(Path(CGRect(x: 0, y: 0, width: 1, height: 1)), with: .color(.black.opacity(0.004)))
                return
            }
            let origin = CGPoint(x: pitch, y: pitch)
            StationLED.paintLit(bitmap.dots, origin: origin, pitch: pitch, tone: .bright, in: context)
        }
        .frame(width: CGFloat(bitmap.width + 2) * pitch, height: CGFloat(font.height + 2) * pitch)
    }
}

/// The clock module's switched-off LEDs. Its grid only moves when the time's width changes
/// parity (settings, or 12 h hours going from one digit to two), so it is almost never redrawn.
struct StationClockBackdrop: View, Equatable {
    let grid: StationClockGrid

    var body: some View {
        Canvas(rendersAsynchronously: true) { context, _ in
            var leds = Path()
            StationLED.addGrid(
                columns: grid.columns, rows: StationClockGrid.rows, origin: .zero, pitch: grid.pitch, to: &leds
            )
            StationLED.paintUnlit(leds, in: context)
        }
        .frame(width: CGFloat(grid.columns) * grid.pitch, height: CGFloat(StationClockGrid.rows) * grid.pitch)
        .offset(x: grid.origin.x, y: grid.origin.y)
    }
}
