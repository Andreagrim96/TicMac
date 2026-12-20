import SwiftUI

/// "Stazione": a railway departures board drawn as an amber LED dot-matrix display. The time sits
/// on its own LED module across the middle of the frame, with the next trains above and below;
/// every character, the big clock included, is made of round LEDs on a regular grid.
///
/// Rendering is split so that each tick redraws as little as possible: a static backdrop (modules
/// and unlit LEDs), a header redrawn once a day, one view per train row redrawn when its train
/// changes, and one view per clock character. The board (everything but the clock) only changes on
/// minute boundaries, the clock up to every second: `ClockFaceHostView` draws them as separate layers.
struct StationBoardFace: View {
    let date: Date
    let settings: ClockSettings
    var part = ClockFacePart.whole

    @Environment(\.ticMacIsThumbnail) private var isThumbnail
    @Environment(\.ticMacEnergySaving) private var energySaving
    @Environment(\.displayScale) private var displayScale

    /// Every second, for the seconds or the blinking colon. Saving energy without seconds, the
    /// colon stays lit and the clock only changes once a minute.
    static func updateInterval(for settings: ClockSettings, energySaving: Bool) -> TimeInterval {
        settings.showSeconds || !energySaving ? 1 : 60
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = StationLayout(
                size: proxy.size,
                showSeconds: settings.showSeconds,
                use24Hour: settings.use24Hour,
                isThumbnail: isThumbnail,
                displayScale: displayScale
            )
            ZStack(alignment: .topLeading) {
                if part != .clock { board(layout) }
                if part != .board { clock(layout) }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }

    /// Everything but the clock. Trains leave on whole minutes, so it is the same at every second
    /// of a minute.
    @ViewBuilder
    private func board(_ layout: StationLayout) -> some View {
        let trains = StationTimetable.departures(
            after: date, count: layout.rowTops.count, keepsLateTrains: layout.showsDelays
        )
        let rows = Array(zip(layout.rowTops, trains))
        StationLED.housing
        StationBackdrop(layout: layout)
            .equatable()
        StationHeader(layout: layout, day: settings.showDate ? Calendar.current.startOfDay(for: date) : nil)
            .equatable()
        ForEach(rows.indices, id: \.self) { index in
            StationRowView(
                departure: rows[index].1,
                layout: layout,
                use24Hour: settings.use24Hour,
                refreshDelay: Double(index) * 0.06
            )
            .equatable()
            .offset(x: layout.boardX, y: rows[index].0)
        }
        StationFooter(layout: layout)
            .equatable()
    }

    /// The clock module's LEDs, which move with the time's width, and the time.
    @ViewBuilder
    private func clock(_ layout: StationLayout) -> some View {
        let line = StationClockLine(
            reading: ClockReading(date: date, use24Hour: settings.use24Hour),
            showSeconds: settings.showSeconds,
            colonBlinks: !energySaving
        )
        let grid = StationClockGrid(panel: layout.clockPanel, pitch: layout.clockPitch, lineWidth: line.width)
        if !isThumbnail {
            StationClockBackdrop(grid: grid)
                .equatable()
        }
        StationClockView(line: line, grid: grid)
    }
}

private extension View {
    /// Sizes the view to `rect` and moves it there, in the board's top-left coordinate space.
    func placed(in rect: CGRect) -> some View {
        frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
    }
}

/// The dark LED modules of every row, the clock and the footer, with their unlit LEDs.
/// Depends on the frame only, so it is drawn once, off the main thread: tens of thousands of LEDs
/// take a moment to rasterise on a large display.
private struct StationBackdrop: View, Equatable {
    let layout: StationLayout

    var body: some View {
        let pitch = layout.pitch
        let rowHeight = layout.rowHeight
        let top = layout.rowTops.first ?? layout.clockPanel.minY
        let bottom = layout.footerTop + rowHeight
        let bounds = CGRect(x: layout.boardX, y: top, width: layout.boardWidth, height: bottom - top)
        Canvas(rendersAsynchronously: true) { context, _ in
            context.translateBy(x: -bounds.minX, y: -bounds.minY)
            var leds = Path()
            func module(x: CGFloat, y: CGFloat, columns: Int) {
                let origin = CGPoint(x: x, y: y)
                let size = CGSize(width: CGFloat(columns) * pitch, height: rowHeight)
                StationLED.paintPanel(CGRect(origin: origin, size: size), pitch: pitch, in: context)
                StationLED.addGrid(
                    columns: columns, rows: StationLayout.rowDots, origin: origin, pitch: pitch, to: &leds
                )
            }
            for rowTop in layout.rowTops {
                for column in layout.columns {
                    module(x: layout.boardX + CGFloat(column.start) * pitch, y: rowTop, columns: column.width)
                }
            }
            module(x: layout.boardX, y: layout.footerTop, columns: layout.boardDots)
            StationLED.paintPanel(layout.clockPanel, pitch: layout.clockPitch, in: context)
            if !layout.isThumbnail {
                StationLED.paintUnlit(leds, in: context)
            }
        }
        .placed(in: bounds)
    }
}

/// "PARTENZE / DEPARTURES", the date and the column headings. Redrawn when the day changes.
private struct StationHeader: View, Equatable {
    let layout: StationLayout
    /// Midnight of the day to show, or nil to hide the date.
    let day: Date?

    private static let title = "PARTENZE"
    private static let subtitle = "DEPARTURES"

    var body: some View {
        let pitch = layout.pitch
        let titlePitch = layout.titlePitch
        let left = layout.boardX + CGFloat(layout.columns.first?.textStart ?? 0) * pitch
        let right = layout.boardX + CGFloat(layout.boardDots - StationLayout.modulePadding) * pitch
        let subtitleX = left + width(Self.title, pitch: titlePitch) + gap
        // The subtitle and the date stand on the title's baseline.
        let smallTop = layout.titleTop + 7 * (titlePitch - pitch)
        let line = titleLine(space: right - subtitleX)
        let bottom = (layout.headingsTop ?? smallTop) + 7 * pitch
        let bounds = CGRect(
            x: layout.boardX, y: layout.titleTop, width: layout.boardWidth, height: bottom - layout.titleTop
        ).insetBy(dx: -titlePitch, dy: -titlePitch)

        Canvas { context, _ in
            context.translateBy(x: -bounds.minX, y: -bounds.minY)
            func paint(_ text: String, at origin: CGPoint, pitch: CGFloat, tone: StationLEDTone) {
                let dots = StationDotFont.text.dots(of: text)
                StationLED.paintLit(dots, origin: origin, pitch: pitch, tone: tone, in: context)
            }
            paint(Self.title, at: CGPoint(x: left, y: layout.titleTop), pitch: titlePitch, tone: .bright)
            if line.showsSubtitle {
                paint(Self.subtitle, at: CGPoint(x: subtitleX, y: smallTop), pitch: pitch, tone: .dim)
            }
            if let date = line.date {
                paint(date, at: CGPoint(x: right - width(date, pitch: pitch), y: smallTop), pitch: pitch, tone: .bright)
            }
            if let headingsTop = layout.headingsTop {
                for column in layout.columns {
                    paint(column.heading, at: CGPoint(x: headingX(column), y: headingsTop), pitch: pitch, tone: .dim)
                }
            }
        }
        .placed(in: bounds)
    }

    /// Space between the title, the subtitle and the date.
    private var gap: CGFloat { 3 * layout.titlePitch }

    private func width(_ text: String, pitch: CGFloat) -> CGFloat {
        CGFloat(StationDotFont.text.width(of: text)) * pitch
    }

    /// Headings of text columns start with the text; those of number columns are centred over them.
    private func headingX(_ column: StationLayout.Column) -> CGFloat {
        let start = column.kind.widestValue == nil
            ? column.textStart
            : column.start + (column.width - StationDotFont.text.width(of: column.heading)) / 2
        return layout.boardX + CGFloat(start) * layout.pitch
    }

    /// What follows the title, as much as fits in `space` points: the subtitle and the long date,
    /// then shorter forms. Thumbnails only get the short date.
    private func titleLine(space: CGFloat) -> (showsSubtitle: Bool, date: String?) {
        let dates: [String?] = day.map { day in
            let short = Self.boardText(ClockText.shortDate(day))
            return layout.isThumbnail ? [short] : [Self.boardText(ClockText.longDate(day)), short]
        } ?? [nil]
        for showsSubtitle in layout.isThumbnail ? [false] : [true, false] {
            for date in dates {
                let parts = (showsSubtitle ? [Self.subtitle] : []) + (date.map { [$0] } ?? [])
                let needed = parts.map { width($0, pitch: layout.pitch) }.reduce(0, +)
                    + gap * CGFloat(max(parts.count - 1, 0))
                if needed <= space { return (showsSubtitle, date) }
            }
        }
        return (false, nil)
    }

    /// `text` in the dot font's letters: uppercase without accents, except that a word-final
    /// accented vowel keeps an apostrophe, as in the stop names ("LUNEDÌ" → "LUNEDI'").
    private static func boardText(_ text: String) -> String {
        let marked = text.decomposedStringWithCanonicalMapping.replacingOccurrences(
            of: "(\\p{L})\\p{Mn}+(?!\\p{L})", with: "$1'", options: .regularExpression
        )
        return ClockText.folded(marked)
    }
}

/// Static information under the board: a message on its own module and, below it, small print.
private struct StationFooter: View, Equatable {
    let layout: StationLayout

    private static let message = "BUON VIAGGIO"
    private static let notice = "ORARI SOGGETTI A VARIAZIONI"

    var body: some View {
        let font = StationDotFont.text
        let pitch = layout.pitch
        let top = layout.footerTop
        let fits = font.width(of: Self.notice) <= layout.boardDots - 2 * StationLayout.modulePadding
        let noticeTop = fits ? layout.noticeTop : nil
        let bottom = noticeTop.map { $0 + 7 * pitch } ?? top + layout.rowHeight
        // A pitch of margin all around keeps the glow of the outer LEDs inside the canvas.
        let bounds = CGRect(x: layout.boardX, y: top, width: layout.boardWidth, height: bottom - top)
            .insetBy(dx: -pitch, dy: -pitch)

        Canvas { context, _ in
            context.translateBy(x: -bounds.minX, y: -bounds.minY)
            func paintCentred(_ text: String, top: CGFloat, tone: StationLEDTone) {
                let x = layout.boardX + CGFloat((layout.boardDots - font.width(of: text)) / 2) * pitch
                let origin = CGPoint(x: x, y: top)
                StationLED.paintLit(font.dots(of: text), origin: origin, pitch: pitch, tone: tone, in: context)
            }
            paintCentred(Self.message, top: top + CGFloat(StationLayout.rowTextTop) * pitch, tone: .bright)
            if let noticeTop {
                paintCentred(Self.notice, top: noticeTop, tone: .dim)
            }
        }
        .placed(in: bounds)
    }
}
