// Draws TicMac's app icon and writes it as an .iconset folder (16 to 1024 px) for iconutil.
// scripts/build.sh runs it in its temporary build folder, only when Resources/AppIcon.icns is
// missing. To redraw the icon, delete Resources/AppIcon.icns and run scripts/build.sh.
//
// Original artwork: a macOS-style rounded square (824 px body on the 1024 px canvas) in charcoal
// holding two split-flap cards that read "12" in warm yellow. Every size is drawn as vectors, so
// small icons stay sharp.

import AppKit
import CoreText

private func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

private enum Palette {
    static let bodyTop = color(0x46464C)
    static let bodyBottom = color(0x222226)
    static let cardTop = color(0x222225)
    static let cardBottom = color(0x111113)
    static let hingeSlit = color(0x050506)
    static let hingePin = color(0x9C927C)
    static let digit = color(0xFFC72C)
    static let digitLower = color(0xF2B620)
}

private let sRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

/// Draws the icon in a 1024×1024 coordinate space (origin bottom-left) into a context of any size.
private struct IconArtwork {
    /// Device pixels per artwork unit. Shadows ignore the CTM, so they are scaled by hand.
    let scale: CGFloat

    func draw(in context: CGContext) {
        context.scaleBy(x: scale, y: scale)
        drawBody(in: context)

        let cardSize = CGSize(width: 290, height: 420)
        let gap: CGFloat = 34
        let bottom = 512 - cardSize.height / 2
        drawCard("1", in: CGRect(origin: CGPoint(x: 512 - gap / 2 - cardSize.width, y: bottom), size: cardSize), context: context)
        drawCard("2", in: CGRect(origin: CGPoint(x: 512 + gap / 2, y: bottom), size: cardSize), context: context)
    }

    private func drawBody(in context: CGContext) {
        let body = continuousRoundedRect(CGRect(x: 100, y: 100, width: 824, height: 824), radius: 185)

        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 28 * scale, color: color(0x000000, alpha: 0.35))
        context.addPath(body)
        context.setFillColor(Palette.bodyBottom)
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(body)
        context.clip()
        fillVerticalGradient([Palette.bodyTop, Palette.bodyBottom], top: 924, bottom: 100, in: context)
        // A soft rim of light along the edge.
        context.addPath(body)
        context.setStrokeColor(color(0xFFFFFF, alpha: 0.10))
        context.setLineWidth(6)
        context.strokePath()
        context.restoreGState()
    }

    private func drawCard(_ glyph: String, in rect: CGRect, context: CGContext) {
        let radius = rect.width * 0.12
        let card = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let slitHeight: CGFloat = 12
        let lowerHalf = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height / 2)

        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 22 * scale, color: color(0x000000, alpha: 0.55))
        context.addPath(card)
        context.setFillColor(Palette.cardBottom)
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(card)
        context.clip()
        fillVerticalGradient([Palette.cardTop, Palette.cardBottom], top: rect.maxY, bottom: rect.minY, in: context)

        // The digit: lit from above, so its lower flap is a touch deeper.
        if let digit = glyphPath(glyph, fontSize: 440, centeredIn: rect) {
            context.saveGState()
            context.addPath(digit)
            context.clip()
            context.setFillColor(Palette.digit)
            context.fill(rect)
            context.setFillColor(Palette.digitLower)
            context.fill(lowerHalf)
            context.restoreGState()
        }

        // The lower flap sits in the shade of the upper one, darkest right under the hinge.
        context.setFillColor(color(0x000000, alpha: 0.10))
        context.fill(lowerHalf)
        context.saveGState()
        context.clip(to: lowerHalf)
        fillVerticalGradient(
            [color(0x000000, alpha: 0.35), color(0x000000, alpha: 0)],
            top: rect.midY, bottom: rect.midY - 70, in: context
        )
        context.restoreGState()

        // Hinge slit, with the lit top edge of the lower flap under it.
        context.setFillColor(Palette.hingeSlit)
        context.fill(CGRect(x: rect.minX, y: rect.midY - slitHeight / 2, width: rect.width, height: slitHeight))
        context.setFillColor(color(0xFFFFFF, alpha: 0.07))
        context.fill(CGRect(x: rect.minX, y: rect.midY - slitHeight / 2 - 3, width: rect.width, height: 3))

        // A faint edge so the card stands out from the body.
        context.addPath(card)
        context.setStrokeColor(color(0xFFFFFF, alpha: 0.06))
        context.setLineWidth(4)
        context.strokePath()
        context.restoreGState()

        // Hinge pins sticking out on both sides.
        let pin = CGSize(width: 11, height: 46)
        for x in [rect.minX - pin.width * 0.6, rect.maxX - pin.width * 0.4] {
            let pinRect = CGRect(x: x, y: rect.midY - pin.height / 2, width: pin.width, height: pin.height)
            context.addPath(CGPath(roundedRect: pinRect, cornerWidth: pin.width / 2, cornerHeight: pin.width / 2, transform: nil))
            context.setFillColor(Palette.hingePin)
            context.fillPath()
        }
    }

    private func fillVerticalGradient(_ colors: [CGColor], top: CGFloat, bottom: CGFloat, in context: CGContext) {
        guard let gradient = CGGradient(colorsSpace: sRGB, colors: colors as CFArray, locations: nil) else { return }
        context.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    /// Outline of one digit in the system font (heavy, condensed), centred on its ink bounds.
    private func glyphPath(_ character: String, fontSize: CGFloat, centeredIn rect: CGRect) -> CGPath? {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .heavy, width: .condensed) as CTFont
        var characters = Array(character.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        guard CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count),
              let outline = CTFontCreatePathForGlyph(font, glyphs[0], nil)
        else { return nil }
        let bounds = outline.boundingBoxOfPath
        var move = CGAffineTransform(translationX: rect.midX - bounds.midX, y: rect.midY - bounds.midY)
        return outline.copy(using: &move)
    }

    /// Rounded rectangle with continuous ("squircle") corners, like macOS app icons.
    private func continuousRoundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
        let r = min(radius, min(rect.width, rect.height) / 2 / 1.52866483)
        // Each corner: its point, the direction back along the incoming edge, and along the outgoing one.
        let corners: [(CGPoint, CGVector, CGVector)] = [
            (CGPoint(x: rect.maxX, y: rect.maxY), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: -1)),
            (CGPoint(x: rect.maxX, y: rect.minY), CGVector(dx: 0, dy: 1), CGVector(dx: -1, dy: 0)),
            (CGPoint(x: rect.minX, y: rect.minY), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1)),
            (CGPoint(x: rect.minX, y: rect.maxY), CGVector(dx: 0, dy: -1), CGVector(dx: 1, dy: 0)),
        ]
        let path = CGMutablePath()
        for (index, (corner, back, forward)) in corners.enumerated() {
            func point(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
                CGPoint(x: corner.x + (u * back.dx + v * forward.dx) * r, y: corner.y + (u * back.dy + v * forward.dy) * r)
            }
            if index == 0 {
                path.move(to: point(1.52866483, 0))
            } else {
                path.addLine(to: point(1.52866483, 0))
            }
            path.addCurve(to: point(0.66993427, 0.06549600), control1: point(1.08849323, 0), control2: point(0.86840689, 0))
            path.addLine(to: point(0.63149399, 0.07491100))
            path.addCurve(to: point(0.07491100, 0.63149399), control1: point(0.37282392, 0.16905899), control2: point(0.16905899, 0.37282392))
            path.addCurve(to: point(0, 1.52866483), control1: point(0, 0.86840689), control2: point(0, 1.08849323))
        }
        path.closeSubpath()
        return path
    }
}

private func pngData(pixels: Int) -> Data? {
    guard let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    IconArtwork(scale: CGFloat(pixels) / 1024).draw(in: context)
    guard let image = context.makeImage() else { return nil }
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
}

// MARK: - Main

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("uso: make-icon <cartella>.iconset\n".utf8))
    exit(2)
}
let iconset = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

do {
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        for factor in [1, 2] {
            let name = factor == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
            guard let data = pngData(pixels: points * factor) else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: name])
            }
            try data.write(to: iconset.appendingPathComponent(name))
        }
    }
} catch {
    FileHandle.standardError.write(Data("make-icon: \(error.localizedDescription)\n".utf8))
    exit(1)
}
