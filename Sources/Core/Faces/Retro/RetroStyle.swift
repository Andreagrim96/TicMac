import AppKit
import SwiftUI

/// Colours of the retro flip clock. The cards stay dark in both themes: only the surface they
/// stand on, and the text printed on that surface, change.
struct RetroPalette: Equatable {
    var backgroundCentre: Color
    var backgroundEdge: Color
    var cardTop: Color
    var cardBottom: Color
    /// The dark interior seen through the hinge slit.
    var slit: Color
    /// The lit edge of the lower card, just below the slit.
    var hingeHighlight: Color
    /// The lit top edge of the card.
    var rimLight: Color
    var digits: Color
    /// AM/PM printed on the hour card.
    var meridiem: Color
    var date: Color
    /// Core of the contact shadow under each card.
    var shadow: Color
    var axleShine: Color
    var axleShade: Color

    static let dark = RetroPalette(
        backgroundCentre: Color(retroHex: 0x1B1A18),
        backgroundEdge: Color(retroHex: 0x0F0E0D),
        cardTop: Color(retroHex: 0x2D2B28),
        cardBottom: Color(retroHex: 0x1E1D1B),
        slit: Color(retroHex: 0x070606),
        hingeHighlight: Color.white.opacity(0.08),
        rimLight: Color.white.opacity(0.1),
        digits: Color(retroHex: 0xEFE8DA),
        meridiem: Color(retroHex: 0xEFE8DA).opacity(0.72),
        date: Color(retroHex: 0x8A8378),
        shadow: Color.black.opacity(0.6),
        axleShine: Color(retroHex: 0x5A5650),
        axleShade: Color(retroHex: 0x100F0E)
    )

    static let light = RetroPalette(
        backgroundCentre: Color(retroHex: 0xEDE8DE),
        backgroundEdge: Color(retroHex: 0xDDD6C8),
        cardTop: Color(retroHex: 0x2F2D2A),
        cardBottom: Color(retroHex: 0x201F1D),
        slit: Color(retroHex: 0x0A0909),
        hingeHighlight: Color.white.opacity(0.09),
        rimLight: Color.white.opacity(0.12),
        digits: Color(retroHex: 0xEFE8DA),
        meridiem: Color(retroHex: 0xEFE8DA).opacity(0.72),
        date: Color(retroHex: 0x6E675B),
        shadow: Color(retroHex: 0x2A2017).opacity(0.42),
        axleShine: Color(retroHex: 0x77726A),
        axleShade: Color(retroHex: 0x1A1918)
    )
}

extension RetroPalette {
    init(theme: RetroTheme) {
        switch theme {
        case .dark: self = .dark
        case .light: self = .light
        }
    }
}

/// Typefaces of the retro face: a classic condensed grotesque, as printed on mid-century flip
/// clock cards, with the system font as fallback.
enum RetroTypeface {
    private static let digitsFontName = "HelveticaNeue-CondensedBold"
    private static let labelFontName = "HelveticaNeue-Medium"
    private static let hasDigitsFont = NSFont(name: digitsFontName, size: 12) != nil
    private static let hasLabelFont = NSFont(name: labelFontName, size: 12) != nil

    static func digits(size: CGFloat) -> Font {
        let font: Font = hasDigitsFont
            ? .custom(digitsFontName, fixedSize: size)
            : .system(size: size, weight: .bold).width(.condensed)
        return font.monospacedDigit()
    }

    static func label(size: CGFloat) -> Font {
        hasLabelFont ? .custom(labelFontName, fixedSize: size) : .system(size: size, weight: .medium)
    }

    /// Metrics of the digits typeface, per point of font size.
    struct Metrics {
        /// Height of the figures' visual centre above the baseline. The hinge must cut the digits
        /// exactly through the middle whatever the font's line box, so cards centre on this.
        var figureMidline: CGFloat
        /// Height of the figures' ink, overshoot included.
        var figureHeight: CGFloat
        var capHeight: CGFloat
        /// Advance and horizontal ink extent of each figure.
        var figures: [Character: Figure]
    }

    struct Figure {
        var advance: CGFloat
        var inkMinX: CGFloat
        var inkMaxX: CGFloat
    }

    static let metrics: Metrics = {
        let size: CGFloat = 100
        let base = NSFont(name: digitsFontName, size: size) ?? .systemFont(ofSize: size, weight: .bold, width: .condensed)
        // The same tabular figures as `digits(size:)` draws.
        let tabular = base.fontDescriptor.addingAttributes([.featureSettings: [[
            NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
            NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
        ]]])
        let font = NSFont(descriptor: tabular, size: size) ?? base
        var figures: [Character: Figure] = [:]
        var zero = CGRect(x: 0, y: -1, width: 48, height: 72)   // a typical figure, as fallback
        for figure in "0123456789" {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(figure), attributes: [.font: font]))
            let ink = CTLineGetImageBounds(line, nil)
            guard !ink.isEmpty else { continue }
            let advance = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            figures[figure] = Figure(advance: advance / size, inkMinX: ink.minX / size, inkMaxX: ink.maxX / size)
            if figure == "0" { zero = ink }
        }
        return Metrics(
            figureMidline: zero.midY / size,
            figureHeight: zero.height / size,
            capHeight: CTFontGetCapHeight(font) / size,
            figures: figures
        )
    }()

    /// Distance from the start of `number` to the horizontal centre of its ink, per point of font
    /// size, or nil if `number` holds anything but figures. The figures are tabular and a "1" is
    /// mostly empty space on its right, so a card centred on the advance shows "41" well left of
    /// centre: cards centre their number on this instead.
    static func inkCentre(of number: String) -> CGFloat? {
        var pen: CGFloat = 0
        var minX = CGFloat.infinity
        var maxX = -CGFloat.infinity
        for character in number {
            guard let figure = metrics.figures[character] else { return nil }
            minX = min(minX, pen + figure.inkMinX)
            maxX = max(maxX, pen + figure.inkMaxX)
            pen += figure.advance
        }
        return minX <= maxX ? (minX + maxX) / 2 : nil
    }
}

private extension Color {
    init(retroHex hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
