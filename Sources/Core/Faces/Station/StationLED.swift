import SwiftUI

/// Brightness of lit LEDs: data in full, labels dimmer.
enum StationLEDTone: Equatable, Sendable {
    case bright
    case dim
}

/// Colours and drawing of the amber LED matrix.
///
/// A lit LED is an amber disc over a soft glow made of two larger translucent discs. All discs of
/// one kind go in a single path filled once (overlaps merge instead of adding up), and there is no
/// blur: the board stays cheap to draw at any size.
enum StationLED {
    static let housing = Color(red: 0.024, green: 0.021, blue: 0.018)
    private static let panel = Color(red: 0.064, green: 0.053, blue: 0.043)
    private static let unlit = Color(red: 1.0, green: 0.72, blue: 0.34).opacity(0.065)

    private struct Shades {
        let core: Color
        let halo: Color
        let glow: Color
        let hotSpot: Color?
    }

    private static func shades(_ tone: StationLEDTone) -> Shades {
        switch tone {
        case .bright:
            return Shades(
                core: Color(red: 1.0, green: 0.71, blue: 0.18),
                halo: Color(red: 1.0, green: 0.60, blue: 0.10).opacity(0.24),
                glow: Color(red: 1.0, green: 0.55, blue: 0.08).opacity(0.09),
                hotSpot: Color(red: 1.0, green: 0.91, blue: 0.68).opacity(0.75)
            )
        case .dim:
            return Shades(
                core: Color(red: 0.62, green: 0.42, blue: 0.11),
                halo: Color(red: 1.0, green: 0.60, blue: 0.10).opacity(0.10),
                glow: Color(red: 1.0, green: 0.55, blue: 0.08).opacity(0.04),
                hotSpot: nil
            )
        }
    }

    /// Draws `dots` as lit LEDs on a grid of `pitch` whose top-left corner is `origin`.
    static func paintLit(
        _ dots: [StationDot],
        origin: CGPoint,
        pitch: CGFloat,
        tone: StationLEDTone,
        in context: GraphicsContext
    ) {
        guard !dots.isEmpty else { return }
        let shades = shades(tone)
        // The bright centre needs a few pixels to read; thumbnails skip it like other fine detail.
        let environment = context.environment
        let showsHotSpot = !environment.ticMacIsThumbnail && pitch * environment.displayScale >= 7
        let hotSpot = showsHotSpot ? shades.hotSpot : nil
        var glow = Path()
        var halo = Path()
        var core = Path()
        var hot = Path()
        for dot in dots {
            let center = CGPoint(
                x: origin.x + (CGFloat(dot.x) + 0.5) * pitch,
                y: origin.y + (CGFloat(dot.y) + 0.5) * pitch
            )
            glow.addEllipse(in: disc(center, diameter: 1.9 * pitch))
            halo.addEllipse(in: disc(center, diameter: 1.3 * pitch))
            core.addEllipse(in: disc(center, diameter: 0.8 * pitch))
            if hotSpot != nil { hot.addEllipse(in: disc(center, diameter: 0.34 * pitch)) }
        }
        context.fill(glow, with: .color(shades.glow))
        context.fill(halo, with: .color(shades.halo))
        context.fill(core, with: .color(shades.core))
        if let hotSpot { context.fill(hot, with: .color(hotSpot)) }
    }

    /// The dark face of an LED module.
    static func paintPanel(_ rect: CGRect, pitch: CGFloat, in context: GraphicsContext) {
        context.fill(Path(roundedRect: rect, cornerRadius: pitch * 0.6), with: .color(panel))
    }

    /// Adds every LED of a `columns` × `rows` grid to `path`; fill it with `paintUnlit`.
    static func addGrid(columns: Int, rows: Int, origin: CGPoint, pitch: CGFloat, to path: inout Path) {
        for row in 0..<max(rows, 0) {
            for column in 0..<max(columns, 0) {
                let center = CGPoint(
                    x: origin.x + (CGFloat(column) + 0.5) * pitch,
                    y: origin.y + (CGFloat(row) + 0.5) * pitch
                )
                path.addEllipse(in: disc(center, diameter: 0.72 * pitch))
            }
        }
    }

    /// Switched-off LEDs, barely visible on their module.
    static func paintUnlit(_ grid: Path, in context: GraphicsContext) {
        context.fill(grid, with: .color(unlit))
    }

    private static func disc(_ center: CGPoint, diameter: CGFloat) -> CGRect {
        CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
    }
}
