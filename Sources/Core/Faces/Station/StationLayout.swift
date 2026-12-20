import Foundation

/// Where everything sits on the board for one frame, in points. Every size derives from the
/// frame: the LED pitch of the text from the width the columns need and from the height, the
/// number of train rows from the space left around the clock. LED pitches are rounded to whole
/// device pixels, so every LED is drawn alike and the matrix stays crisp. Cheap enough to
/// rebuild every tick.
struct StationLayout: Equatable {
    enum Variant: Equatable {
        /// Very wide frames: the full board plus the main stops of each train.
        case wide
        /// Full category labels and a delay column.
        case full
        /// Narrow frames: short category labels, no delay column.
        case compact
    }

    /// One column of the board: an LED module per train row, with a heading above.
    struct Column: Equatable {
        enum Kind: Equatable {
            case train, destination, stops, time, delay, platform

            /// For number columns, the widest value: numbers are right-aligned in a box this wide.
            var widestValue: String? {
                switch self {
                case .train, .destination, .stops: return nil
                case .time: return "00:00"
                case .delay: return "30'"
                case .platform: return "20"
                }
            }
        }

        let kind: Kind
        let heading: String
        /// First LED column of the module, counted from the board's left edge.
        let start: Int
        /// Module width in LEDs, padding included.
        let width: Int

        var textStart: Int { start + StationLayout.modulePadding }
        var textWidth: Int { width - 2 * StationLayout.modulePadding }
    }

    /// LED rows of a train row: 7 for the text and one above and below.
    static let rowDots = 9
    static let rowTextTop = 1
    /// LEDs between a module's edge and its text.
    static let modulePadding = 2
    /// Dark housing between two modules, in LEDs.
    static let moduleGap = 2

    let isThumbnail: Bool
    let variant: Variant
    /// Distance between two LEDs of the text modules.
    let pitch: CGFloat
    let boardX: CGFloat
    /// Board width in LEDs.
    let boardDots: Int
    let columns: [Column]
    /// Top of every train row, top to bottom; the first half is above the clock.
    let rowTops: [CGFloat]
    /// The title ("PARTENZE") uses bigger LEDs than the rows.
    let titlePitch: CGFloat
    let titleTop: CGFloat
    let headingsTop: CGFloat?
    /// The information module under the last train.
    let footerTop: CGFloat
    /// The small print under the footer, as far from the bottom edge as the title is from the top
    /// (nil on thumbnails, whose footer alone balances their header).
    let noticeTop: CGFloat?
    let clockPitch: CGFloat
    /// The clock's LED module: as wide as the board, centred on the frame.
    let clockPanel: CGRect

    var boardWidth: CGFloat { CGFloat(boardDots) * pitch }
    var showsDelays: Bool { variant != .compact }
    var rowHeight: CGFloat { CGFloat(Self.rowDots) * pitch }

    init(size: CGSize, showSeconds: Bool, use24Hour: Bool, isThumbnail: Bool, displayScale: CGFloat) {
        let width = max(size.width, 1)
        let height = max(size.height, 1)
        let scale = max(displayScale, 1)
        // LED pitches of a few device pixels or more are whole pixels, so that every LED falls alike
        // on the pixel grid; smaller LEDs blur anyway and keep their exact size.
        func wholePixels(_ length: CGFloat, _ rule: FloatingPointRoundingRule = .down) -> CGFloat {
            length * scale < 3 ? length : (length * scale).rounded(rule) / scale
        }
        func onPixel(_ position: CGFloat) -> CGFloat { (position * scale).rounded() / scale }
        let usableWidth = width * 0.91
        // Clear of the menu bar and camera housing; the board ends as far from the bottom edge.
        let margin = height * 0.06
        self.isThumbnail = isThumbnail

        // The clock: digits about a sixth of the height (more on a thumbnail), narrower than the board.
        let clockWidth = CGFloat(StationClockLine.maximumWidth(showSeconds: showSeconds, use24Hour: use24Hour))
        let digitRows = CGFloat(StationDotFont.clock.height)
        let clockPitch = wholePixels(
            min(height * (isThumbnail ? 0.22 : 0.165) / digitRows, usableWidth * 0.86 / clockWidth)
        )
        let clockHeight = CGFloat(StationClockGrid.rows) * clockPitch

        // Vertical rhythm, in text LEDs. The footer (module, then small print) is as tall as the
        // header (title, then headings), so the board is centred on the frame like the clock.
        let showsHeadings = !isThumbnail
        let titleScale: CGFloat = isThumbnail ? 1.3 : 1.5
        let titleGap: CGFloat = showsHeadings ? 4.5 : 3
        let headingsGap: CGFloat = 1.5
        let rowGap: CGFloat = 2
        let clockGap: CGFloat = 3
        let footerGap: CGFloat = 3
        let rowDots = CGFloat(Self.rowDots)
        let headerDots = 7 * titleScale + titleGap + (showsHeadings ? 7 + headingsGap : 0)

        // The pitch at which the header and `rows` train rows exactly fill the space above the clock.
        let space = height / 2 - clockHeight / 2 - margin
        func dotsAboveClock(rows: Int) -> CGFloat {
            headerDots + clockGap + CGFloat(rows) * (rowDots + rowGap) - rowGap
        }
        func fillingPitch(rows: Int) -> CGFloat { space / dotsAboveClock(rows: rows) }

        // Columns: the fullest variant that fits the width with LEDs close to the ideal size,
        // about 200 LED rows over the frame's height (100 on a thumbnail).
        let idealPitch = height / (isThumbnail ? 100 : 200)
        let baseVariant = [Variant.full, .compact].first {
            usableWidth / CGFloat(Self.minimumBoardDots($0)) >= idealPitch * 0.9
        } ?? .compact
        let widthPitch = usableWidth / CGFloat(Self.minimumBoardDots(baseVariant))

        // The text pitch for `rows` rows: the nearest whole pixels if the board still fits (its
        // margins may shrink to 5 % of the height), otherwise the next smaller.
        func snappedPitch(rows: Int) -> CGFloat {
            let natural = min(fillingPitch(rows: rows), widthPitch)
            let smaller = wholePixels(natural)
            let larger = wholePixels(natural, .up)
            let largerFits = larger <= widthPitch && larger * dotsAboveClock(rows: rows) <= space + height * 0.01
            return largerFits && larger - natural < natural - smaller ? larger : smaller
        }

        // Rows: the count whose text is closest to the ideal size; when the width keeps the text
        // smaller than that (portrait), as many more as the height holds.
        let rowRange = isThumbnail ? 2...2 : 3...9
        func distance(_ rows: Int) -> CGFloat { abs(log(snappedPitch(rows: rows) / idealPitch)) }
        var rows = rowRange.min { distance($0) < distance($1) } ?? rowRange.lowerBound
        while rows < rowRange.upperBound, fillingPitch(rows: rows + 1) >= snappedPitch(rows: rows) {
            rows += 1
        }
        let pitch = snappedPitch(rows: rows)

        // Very wide frames list each train's main stops rather than leave the destinations half empty.
        let availableDots = Int(usableWidth / pitch)
        let variant = baseVariant == .full && availableDots >= Self.minimumBoardDots(.wide) ? .wide : baseVariant
        let boardDots = min(availableDots, Self.maximumBoardDots(variant))
        self.variant = variant
        self.pitch = pitch
        self.boardDots = boardDots
        let boardWidth = CGFloat(boardDots) * pitch
        boardX = onPixel((width - boardWidth) / 2)
        columns = Self.columns(variant: variant, boardDots: boardDots)

        // The clock module stays exactly centred, even half a pixel off the rows' grid.
        self.clockPitch = clockPitch
        clockPanel = CGRect(
            x: (width - boardWidth) / 2, y: (height - clockHeight) / 2, width: boardWidth, height: clockHeight
        )

        let rowStride = (rowDots + rowGap) * pitch
        let firstAbove = onPixel(clockPanel.minY - clockGap * pitch - CGFloat(rows) * rowStride + rowGap * pitch)
        let firstBelow = onPixel(clockPanel.maxY + clockGap * pitch)
        rowTops = (0..<rows).map { firstAbove + CGFloat($0) * rowStride }
            + (0..<rows).map { firstBelow + CGFloat($0) * rowStride }

        let titlePitch = wholePixels(titleScale * pitch, .toNearestOrAwayFromZero)
        self.titlePitch = titlePitch
        let headingsTop = showsHeadings ? onPixel(firstAbove - (headingsGap + 7) * pitch) : nil
        self.headingsTop = headingsTop
        let titleTop = onPixel((headingsTop ?? firstAbove) - titleGap * pitch - 7 * titlePitch)
        self.titleTop = titleTop

        footerTop = firstBelow + CGFloat(rows) * rowStride - rowGap * pitch + footerGap * pitch
        noticeTop = isThumbnail ? nil : onPixel(height - titleTop - 7 * pitch)
    }

    /// LED column where the train number starts in the TRENO column, after the widest label.
    var trainNumberOffset: Int {
        Self.trainNumberOffset(variant)
    }

    /// Category label as shown by this layout.
    func label(for category: StationTrainCategory) -> String {
        variant == .compact ? category.shortLabel : category.label
    }

    /// As many of `stops` as fit in `width` LEDs, whole names only, separated by dashes.
    static func stopsText(_ stops: [String], fitting width: Int) -> String {
        var text = ""
        for stop in stops {
            let longer = text.isEmpty ? stop : text + " - " + stop
            guard font.width(of: longer) <= width else { break }
            text = longer
        }
        return text
    }

    // MARK: - Columns

    private static let font = StationDotFont.text
    /// Train numbers have up to four digits.
    private static let widestTrainNumber = "0000"
    /// Below this width a stops column would show too little to be worth a column.
    private static let minimumStopsWidth = 100

    private static let widestDestination = StationTimetable.allDestinations.map { font.width(of: $0.name) }.max() ?? 0
    private static let widestStops = StationTimetable.allDestinations
        .map { font.width(of: stopsText($0.stops, fitting: .max)) }
        .max() ?? 0

    private static func trainNumberOffset(_ variant: Variant) -> Int {
        let labels = StationTrainCategory.allCases.map { variant == .compact ? $0.shortLabel : $0.label }
        return (labels.map { font.width(of: $0 + " ") }.max() ?? 0) + font.spacing
    }

    private static func heading(_ kind: Column.Kind, variant: Variant) -> String {
        switch kind {
        case .train: return "TRENO"
        case .destination: return "DESTINAZIONE"
        case .stops: return "FERMATE PRINCIPALI"
        case .time: return variant == .compact ? "ORA" : "ORARIO"
        case .delay: return "RIT."
        case .platform: return "BIN."
        }
    }

    private static func kinds(_ variant: Variant) -> [Column.Kind] {
        switch variant {
        case .wide: return [.train, .destination, .stops, .time, .delay, .platform]
        case .full: return [.train, .destination, .time, .delay, .platform]
        case .compact: return [.train, .destination, .time, .platform]
        }
    }

    /// The column that takes the board's spare width: the stops if listed, else the destination.
    private static func flexibleKind(_ variant: Variant) -> Column.Kind {
        variant == .wide ? .stops : .destination
    }

    /// Text width of a column, in LEDs (the flexible column's is its minimum).
    private static func textWidth(_ kind: Column.Kind, variant: Variant) -> Int {
        let content: Int
        switch kind {
        case .train: content = trainNumberOffset(variant) + font.width(of: widestTrainNumber)
        case .destination:
            switch variant {
            case .wide: content = widestDestination
            case .full: content = 90
            case .compact: content = 62
            }
        case .stops: content = minimumStopsWidth
        case .time, .delay, .platform: content = font.width(of: kind.widestValue ?? "")
        }
        return max(content, font.width(of: heading(kind, variant: variant)))
    }

    private static func minimumBoardDots(_ variant: Variant) -> Int {
        let modules = kinds(variant).map { textWidth($0, variant: variant) + 2 * modulePadding }
        return modules.reduce(0, +) + moduleGap * (modules.count - 1)
    }

    /// Wider than this, the flexible column would only gain empty LEDs: the board stays centred.
    private static func maximumBoardDots(_ variant: Variant) -> Int {
        variant == .wide ? minimumBoardDots(.wide) + widestStops - textWidth(.stops, variant: .wide) : .max
    }

    /// Fixed columns at their natural width; the flexible one takes the rest of the board.
    private static func columns(variant: Variant, boardDots: Int) -> [Column] {
        let kinds = kinds(variant)
        let flexible = flexibleKind(variant)
        let fixed = kinds.filter { $0 != flexible }
            .map { textWidth($0, variant: variant) + 2 * modulePadding }
            .reduce(0, +)
        let rest = boardDots - fixed - moduleGap * (kinds.count - 1)
        var start = 0
        return kinds.map { kind in
            let width = kind == flexible ? rest : textWidth(kind, variant: variant) + 2 * modulePadding
            defer { start += width + moduleGap }
            return Column(kind: kind, heading: heading(kind, variant: variant), start: start, width: width)
        }
    }
}

/// The clock module's LED grid for a time `lineWidth` LEDs wide. The grid is centred in the
/// panel and has as many columns as fit with the same parity as the time, so the time's centre
/// falls exactly on the panel's centre, which is the centre of the frame.
struct StationClockGrid: Equatable {
    /// Unlit LED rows above and below the digits.
    static let padding = 2
    static let rows = StationDotFont.clock.height + 2 * padding

    let origin: CGPoint
    let columns: Int
    let pitch: CGFloat
    /// First LED column of the time.
    let lineStart: Int

    init(panel: CGRect, pitch: CGFloat, lineWidth: Int) {
        var columns = max(Int(panel.width / pitch), lineWidth)
        if (columns - lineWidth) % 2 != 0 { columns -= 1 }
        self.columns = columns
        self.pitch = pitch
        origin = CGPoint(
            x: panel.midX - CGFloat(columns) * pitch / 2,
            y: panel.midY - CGFloat(Self.rows) * pitch / 2
        )
        lineStart = (columns - lineWidth) / 2
    }
}
