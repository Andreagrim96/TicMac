import SwiftUI

/// Fields of a departure row, left to right.
enum AirportField: Hashable {
    case time, destination, flight, checkIn, gate, remarks

    /// Units the field takes. The destination field grows on wide frames.
    var minimumUnits: Int {
        switch self {
        case .time: return 5
        case .destination: return 11
        case .flight, .checkIn: return 7
        case .gate: return 3
        case .remarks: return 10
        }
    }

    /// Painted column heading, Italian over English.
    var heading: (italian: String, english: String) {
        switch self {
        case .time: return ("ORA", "TIME")
        case .destination: return ("DESTINAZIONE", "DESTINATION")
        case .flight: return ("VOLO", "FLIGHT")
        case .checkIn: return ("BANCHI", "CHECK-IN")
        case .gate: return ("USCITA", "GATE")
        case .remarks: return ("NOTE", "REMARKS")
        }
    }
}

/// A field placed on the unit grid.
struct AirportColumn: Equatable {
    let field: AirportField
    /// First grid position.
    let start: Int
    /// Number of units.
    let count: Int
}

/// Glyph colour of a flap.
enum AirportInk: Equatable {
    case board, clock
}

/// Size and drawing measures of one kind of split-flap unit.
struct AirportFlapMetrics: Equatable {
    let size: CGSize
    let fontSize: CGFloat
    let cornerRadius: CGFloat
    let hingeGap: CGFloat
    let ink: AirportInk
    /// Big units get a soft shadow under the hinge; small ones stay as cheap as possible.
    var hingeShadow = false
}

/// Geometry of a departure row (also used by the date flaps, which sit on the same grid).
struct AirportRowGeometry: Equatable {
    let flap: AirportFlapMetrics
    /// Horizontal distance between neighbouring grid positions.
    let pitch: CGFloat
    let columns: [AirportColumn]
    /// Grid position of the status lamp, just before the remarks.
    let lampPosition: Int
    let gridCount: Int
    /// Grid positions that hold a unit, in the order of `glyphs(for:)`.
    let unitPositions: [Int]

    init(unit: CGFloat, fields: [AirportField], destinationUnits: Int) {
        flap = AirportFlapMetrics(
            size: CGSize(width: (unit * AirportLayout.unitAspect).rounded(), height: unit),
            fontSize: unit * 0.8,
            cornerRadius: unit * 0.08,
            hingeGap: max(1, (unit * 0.035).rounded()),
            ink: .board
        )
        pitch = flap.size.width + max(1, (unit * AirportLayout.unitGap).rounded())
        var columns: [AirportColumn] = []
        var position = 0
        var lampPosition = 0
        for field in fields {
            if field == .remarks {
                lampPosition = position
                position += 1
            }
            let count = field == .destination ? destinationUnits : field.minimumUnits
            columns.append(AirportColumn(field: field, start: position, count: count))
            position += count + 1
        }
        self.columns = columns
        self.lampPosition = lampPosition
        gridCount = position - 1
        unitPositions = columns.flatMap { $0.start ..< $0.start + $0.count }
    }

    /// Grid positions a row with these fields needs (one blank position between fields, plus the lamp).
    static func positions(for fields: [AirportField], destinationUnits: Int) -> Int {
        let units = fields.reduce(0) { $0 + ($1 == .destination ? destinationUnits : $1.minimumUnits) }
        return units + fields.count - 1 + (fields.contains(.remarks) ? 1 : 0)
    }

    var width: CGFloat { CGFloat(gridCount - 1) * pitch + flap.size.width }

    var lampDiameter: CGFloat { (flap.size.height * 0.32).rounded() }

    /// Left edge of a column's heading (the remarks heading also covers the lamp).
    func headingX(for column: AirportColumn) -> CGFloat {
        CGFloat(column.field == .remarks ? lampPosition : column.start) * pitch
    }

    /// One glyph per unit position.
    func glyphs(for departure: AirportDeparture) -> [String] {
        columns.flatMap { AirportGlyphs.split(departure.text(for: $0.field), count: $0.count) }
    }
}

/// Geometry of the big clock units in the middle of the board.
struct AirportClockGeometry: Equatable {
    private static let aspect: CGFloat = 0.70
    private static let pairGapRatio: CGFloat = 0.04
    private static let colonRatio: CGFloat = 0.34
    private static let meridiemHeight: CGFloat = 0.28
    private static let meridiemAspect: CGFloat = 1.3
    private static let meridiemGap: CGFloat = 0.12

    let flap: AirportFlapMetrics
    let digitCount: Int
    let pairGap: CGFloat
    let colonWidth: CGFloat
    /// Top-left corner of the first unit.
    let origin: CGPoint
    /// The small AM/PM flap (12 h mode only).
    let meridiem: AirportFlapMetrics?
    let meridiemOrigin: CGPoint
    /// Thumbnails leave out the axle ends: at that size they would be blobs, not detail.
    let showsAxlePins: Bool

    /// Units centred on `center`, together with the AM/PM flap that follows them in 12 h mode, so the
    /// time reads centred as a whole ("07:05 PM").
    init(digitHeight: CGFloat, digitCount: Int, showsMeridiem: Bool, showsAxlePins: Bool, center: CGPoint) {
        let height = digitHeight
        flap = AirportFlapMetrics(
            size: CGSize(width: (height * Self.aspect).rounded(), height: height),
            fontSize: height * 0.95,
            cornerRadius: height * 0.05,
            hingeGap: max(1, (height * 0.012).rounded()),
            ink: .clock,
            hingeShadow: true
        )
        self.digitCount = digitCount
        self.showsAxlePins = showsAxlePins
        pairGap = max(2, (height * Self.pairGapRatio).rounded())
        colonWidth = (height * Self.colonRatio).rounded()
        let pairs = CGFloat(digitCount / 2)
        let width = pairs * (2 * flap.size.width + pairGap) + (pairs - 1) * colonWidth
        let top = (center.y - height / 2).rounded()
        if showsMeridiem {
            let small = (height * Self.meridiemHeight).rounded()
            let metrics = AirportFlapMetrics(
                size: CGSize(width: (small * Self.meridiemAspect).rounded(), height: small),
                fontSize: small * 0.6,
                cornerRadius: small * 0.1,
                hingeGap: max(1, (small * 0.03).rounded()),
                ink: .clock
            )
            let gap = (height * Self.meridiemGap).rounded()
            origin = CGPoint(x: (center.x - (width + gap + metrics.size.width) / 2).rounded(), y: top)
            meridiem = metrics
            meridiemOrigin = CGPoint(x: origin.x + width + gap, y: top + height - small)
        } else {
            origin = CGPoint(x: (center.x - width / 2).rounded(), y: top)
            meridiem = nil
            meridiemOrigin = .zero
        }
    }

    /// Largest unit height that keeps the clock (and the AM/PM flap) within `halfWidth` of the centre.
    static func maxHeight(halfWidth: CGFloat, pairs: Int, showsMeridiem: Bool) -> CGFloat {
        let n = CGFloat(pairs)
        let group = n * (2 * aspect + pairGapRatio) + (n - 1) * colonRatio
        let meridiem = showsMeridiem ? meridiemGap + meridiemHeight * meridiemAspect : 0
        return 2 * halfWidth / (group + meridiem)
    }

    func unitX(_ index: Int) -> CGFloat {
        let pair = CGFloat(index / 2)
        return origin.x + pair * (2 * flap.size.width + pairGap + colonWidth)
            + CGFloat(index % 2) * (flap.size.width + pairGap)
    }

    /// Left edge of the colon between pair `pair` and the next one.
    func colonX(after pair: Int) -> CGFloat {
        unitX(2 * pair + 1) + flap.size.width
    }
}

/// Where everything goes for one frame size. Computed once per render from the size and settings;
/// every measure derives from the frame, so the board looks the same on any screen.
struct AirportLayout: Equatable {
    static let unitAspect: CGFloat = 0.70
    static let unitGap: CGFloat = 0.10
    /// Empty grid positions between the two panels of an ultrawide board.
    static let panelGap = 3

    let size: CGSize
    let isThumbnail: Bool
    /// Height of a small unit: the board's base measure.
    let unit: CGFloat
    let row: AirportRowGeometry
    /// Left edge of grid position 0 of each panel: one, or two side by side on ultrawide frames.
    let panelX: [CGFloat]
    /// Tops of a panel's rows, as many above the clock band as below it.
    let rowTops: [CGFloat]
    /// Left edge and width of the whole board, every panel included.
    let boardX: CGFloat
    let boardWidth: CGFloat
    let headerTop: CGFloat
    let headerHeight: CGFloat
    let headingsTop: CGFloat
    let headerRuleY: CGFloat
    let footerRuleY: CGFloat
    let footerTop: CGFloat
    let band: CGRect
    let clockLabelCenterY: CGFloat
    let clock: AirportClockGeometry

    /// Departures on the board: each panel lists its rows top to bottom, the left panel first.
    var rowCount: Int { rowTops.count * panelX.count }

    /// When each unit of the board starts flipping after a change.
    var ripple: AirportRipple {
        AirportRipple(rows: rowTops.count, positions: row.gridCount, panels: panelX.count)
    }

    /// Top-left corner of departure row `index`.
    func rowOrigin(_ index: Int) -> CGPoint {
        let perPanel = max(rowTops.count, 1)
        return CGPoint(x: panelX[min(index / perPanel, panelX.count - 1)], y: rowTops[index % perPanel])
    }

    /// The date flaps end where the board ends.
    static let dateUnits = 10
    var dateX: CGFloat { boardX + boardWidth - CGFloat(Self.dateUnits - 1) * row.pitch - row.flap.size.width }

    init(size: CGSize, settings: ClockSettings, isThumbnail: Bool) {
        let p = isThumbnail ? Proportions.thumbnail : Proportions.full
        let width = max(size.width, 1)
        let height = max(size.height, 1)
        let margin = max(width * 0.04, height * 0.035).rounded()
        let available = width - 2 * margin
        let budget = height * (1 - 2 * p.safeInset)

        // Small units near the target size, with the richest set of fields that fits the width:
        // narrower frames drop CHECK-IN, then GATE, then FLIGHT instead of shrinking the text. When
        // one panel would leave a fifth of the width empty (ultrawide), two panels share the rows.
        let target = isThumbnail ? min(height / 15, width / 22) : min(height / 27, width / 27)
        var panels = 1
        var fields = Self.richestFields(panels: 1, width: available, unit: target * 0.92) ?? Self.fieldSets[Self.fieldSets.count - 1]
        let longest = AirportField.destination.minimumUnits + p.extraDestination
        if !isThumbnail, Self.width(of: fields, panels: 1, destinationUnits: longest, unit: target) < available * 0.8,
           let wide = Self.richestFields(panels: 2, width: available, unit: target * 0.85) {
            panels = 2
            fields = wide
        }
        var unit = min(target, Self.unitFitting(fields, panels: panels, in: available))

        let pairs = settings.showSeconds ? 3 : 2
        var digit = min(
            height * p.clockHeight,
            AirportClockGeometry.maxHeight(halfWidth: width / 2 - margin, pairs: pairs, showsMeridiem: !settings.use24Hour)
        )

        // The row count nearest to what fits, then the whole board scaled down if that is too many.
        let fitting = (budget - p.fixedHeight(unit: unit, digit: digit)) / (2 * p.rowPitch * unit)
        let rowsPerSide = min(max(Int(fitting.rounded()), p.rows.lowerBound), p.rows.upperBound)
        let needed = p.fixedHeight(unit: unit, digit: digit) + 2 * CGFloat(rowsPerSide) * p.rowPitch * unit
        if needed > budget {
            unit *= budget / needed
            digit *= budget / needed
        }
        unit = unit >= 24 ? unit.rounded(.down) : (unit * 2).rounded(.down) / 2
        digit = digit.rounded(.down)
        self.size = size
        self.isThumbnail = isThumbnail
        self.unit = unit

        // Columns: extra width lengthens the destination field, up to a limit; the rest is margin.
        let minimal = AirportRowGeometry(unit: unit, fields: fields, destinationUnits: AirportField.destination.minimumUnits)
        let gap = minimal.pitch - minimal.flap.size.width
        let positions = Int(((available + gap) / minimal.pitch).rounded(.down))
        let perPanel = (positions - (panels - 1) * Self.panelGap) / panels
        let extra = min(max(perPanel - minimal.gridCount, 0), p.extraDestination)
        row = AirportRowGeometry(unit: unit, fields: fields, destinationUnits: AirportField.destination.minimumUnits + extra)
        let panelStride = CGFloat(row.gridCount + Self.panelGap) * row.pitch
        let boardWidth = CGFloat(panels - 1) * panelStride + row.width
        let boardX = ((width - boardWidth) / 2).rounded()
        self.boardWidth = boardWidth
        self.boardX = boardX
        panelX = (0..<panels).map { boardX + CGFloat($0) * panelStride }

        // Vertically everything is symmetric around the centre, where the clock is.
        let center = CGPoint(x: width / 2, y: height / 2)
        clock = AirportClockGeometry(
            digitHeight: digit, digitCount: 2 * pairs, showsMeridiem: !settings.use24Hour,
            showsAxlePins: !isThumbnail, center: center
        )
        let bandHeight = p.bandHeight(digit: digit, unit: unit).rounded()
        let bandTop = (center.y - bandHeight / 2).rounded()
        band = CGRect(x: 0, y: bandTop, width: width, height: bandHeight)
        clockLabelCenterY = ((bandTop + clock.origin.y) / 2).rounded()

        let pitchY = (unit * p.rowPitch).rounded()
        let separation = (unit * p.bandSeparation).rounded()
        let lastAbove = bandTop - separation - unit
        let firstBelow = bandTop + bandHeight + separation
        rowTops = (0..<rowsPerSide).map { lastAbove - CGFloat(rowsPerSide - 1 - $0) * pitchY }
            + (0..<rowsPerSide).map { firstBelow + CGFloat($0) * pitchY }

        let firstTop = rowTops.first ?? lastAbove
        let rowsBottom = (rowTops.last ?? firstBelow) + unit
        headerHeight = unit * p.header
        headingsTop = (firstTop - (p.headingsGap + p.headings) * unit).rounded()
        headerTop = (headingsTop - p.headerGap * unit - headerHeight).rounded()
        headerRuleY = (headingsTop - p.headerGap * unit / 2).rounded()
        footerRuleY = (rowsBottom + (p.headingsGap + p.headings + p.headerGap / 2) * unit).rounded()
        footerTop = (rowsBottom + (p.headingsGap + p.headings + p.headerGap) * unit).rounded()
    }

    private static let fieldSets: [[AirportField]] = [
        [.time, .destination, .flight, .checkIn, .gate, .remarks],
        [.time, .destination, .flight, .gate, .remarks],
        [.time, .destination, .flight, .remarks],
        [.time, .destination, .remarks],
    ]

    /// The richest field set whose panels still fit `width` with units of at least `unit`.
    private static func richestFields(panels: Int, width: CGFloat, unit: CGFloat) -> [AirportField]? {
        fieldSets.first { unitFitting($0, panels: panels, in: width) >= unit }
    }

    /// Grid positions of `panels` panels of rows with these fields, side by side.
    private static func positions(of fields: [AirportField], panels: Int, destinationUnits: Int) -> Int {
        panels * AirportRowGeometry.positions(for: fields, destinationUnits: destinationUnits) + (panels - 1) * panelGap
    }

    private static func width(of fields: [AirportField], panels: Int, destinationUnits: Int, unit: CGFloat) -> CGFloat {
        let count = positions(of: fields, panels: panels, destinationUnits: destinationUnits)
        return (CGFloat(count) * (unitAspect + unitGap) - unitGap) * unit
    }

    /// Unit height at which the panels exactly fill `width` (destination fields at their minimum).
    private static func unitFitting(_ fields: [AirportField], panels: Int, in width: CGFloat) -> CGFloat {
        width / Self.width(of: fields, panels: panels, destinationUnits: AirportField.destination.minimumUnits, unit: 1)
    }

    /// Vertical proportions, in small-unit heights unless noted.
    private struct Proportions {
        /// Fraction of the frame height kept clear at the top (menu bar, notch) and, for symmetry, at the bottom.
        var safeInset: CGFloat
        /// Target height of the clock units, as a fraction of the frame height.
        var clockHeight: CGFloat
        var header: CGFloat
        var headerGap: CGFloat
        var headings: CGFloat
        var headingsGap: CGFloat
        var rowPitch: CGFloat
        var bandSeparation: CGFloat
        /// Band padding around the clock units, as a fraction of their height.
        var bandPadding: CGFloat
        /// Extra band padding that leaves room for the "local time" caption.
        var bandCaption: CGFloat
        var rows: ClosedRange<Int>
        var extraDestination: Int

        static let full = Proportions(
            safeInset: 0.06, clockHeight: 0.2, header: 1, headerGap: 0.6, headings: 0.8, headingsGap: 0.25,
            rowPitch: 1.3, bandSeparation: 0.6, bandPadding: 0.14, bandCaption: 0.75, rows: 2...12, extraDestination: 5
        )

        static let thumbnail = Proportions(
            safeInset: 0.06, clockHeight: 0.3, header: 1, headerGap: 0.4, headings: 0.45, headingsGap: 0.2,
            rowPitch: 1.3, bandSeparation: 0.4, bandPadding: 0.12, bandCaption: 0, rows: 2...2, extraDestination: 3
        )

        private var block: CGFloat { header + headerGap + headings + headingsGap }

        func bandHeight(digit: CGFloat, unit: CGFloat) -> CGFloat {
            digit + 2 * (digit * bandPadding + unit * bandCaption)
        }

        /// Height of everything except the rows.
        func fixedHeight(unit: CGFloat, digit: CGFloat) -> CGFloat {
            2 * (block + bandSeparation - (rowPitch - 1)) * unit + bandHeight(digit: digit, unit: unit)
        }
    }
}

/// Text to flap glyphs.
enum AirportGlyphs {
    private static let drum = Set(SplitFlapDrum.board)

    /// `text` as exactly `count` glyphs: folded to the drum's characters (anything else becomes a
    /// blank), padded with blanks (on the left when `alignRight`), cut when too long.
    static func split(_ text: String, count: Int, alignRight: Bool = false) -> [String] {
        let glyphs = ClockText.folded(text).prefix(count).map { drum.contains(String($0)) ? String($0) : " " }
        let padding = Array(repeating: " ", count: count - glyphs.count)
        return alignRight ? padding + glyphs : glyphs + padding
    }
}
