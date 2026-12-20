import SwiftUI

/// What is printed on one card: its number and, on the 12 h hour card, the AM/PM mark.
/// `SplitFlapCell` animates strings, so the print travels encoded ("7 PM") and the card face
/// decodes it: a flip from 11 AM to 12 PM then shows the right mark on each side of the flap.
struct RetroCardPrint: Equatable {
    var number: String
    var meridiem: String?

    init(number: String, meridiem: String? = nil) {
        self.number = number
        self.meridiem = meridiem
    }

    init(encoded: String) {
        let parts = encoded.split(separator: " ", maxSplits: 1).map(String.init)
        number = parts.first ?? ""
        meridiem = parts.count > 1 ? parts[1] : nil
    }

    var encoded: String {
        meridiem.map { "\(number) \($0)" } ?? number
    }
}

/// Proportions of one card, all derived from its size.
struct RetroCardMetrics {
    let size: CGSize
    let cornerRadius: CGFloat
    /// Height of the slit between the halves, chosen so both halves are whole points tall.
    let hingeGap: CGFloat
    let digitFontSize: CGFloat
    let meridiemFontSize: CGFloat
    /// From the card's top-left corner to the top-left of the AM/PM capitals.
    let meridiemInset: CGSize
    /// The axle the halves turn on: wider than the card, so its ends stick out of both sides.
    let axleSize: CGSize
    /// Thickness of the lit edges: below the slit, and along the top of the card.
    let highlightHeight: CGFloat

    init(size: CGSize, isThumbnail: Bool) {
        self.size = size
        let height = size.height
        cornerRadius = height * 0.07
        var gap = max(1, (height * 0.009).rounded())
        if (height - gap).truncatingRemainder(dividingBy: 2) != 0 { gap += 1 }
        hingeGap = gap
        digitFontSize = height * 0.66 / RetroTypeface.metrics.figureHeight
        // Larger on thumbnails, where it would otherwise shrink to a speck.
        meridiemFontSize = height * (isThumbnail ? 0.09 : 0.064)
        meridiemInset = CGSize(width: size.width * 0.085, height: height * 0.066)
        axleSize = CGSize(width: size.width * 1.036, height: max(2, height * 0.04))
        highlightHeight = max(1, (height * 0.004).rounded())
    }
}

/// One card of the clock: a dark card split by a hinge, turning on an axle and standing on the
/// surface. Equatable, so SwiftUI skips it on the ticks that don't change what it shows.
struct RetroCard: View, Equatable {
    let print: RetroCardPrint
    let size: CGSize
    let palette: RetroPalette
    let isThumbnail: Bool
    /// Seconds between the change of value and the start of the flip.
    var flipDelay: Double = 0

    var body: some View {
        let metrics = RetroCardMetrics(size: size, isThumbnail: isThumbnail)
        SplitFlapCell(
            print.encoded, size: size, hingeGap: metrics.hingeGap, style: .card, delay: flipDelay
        ) { encoded in
            RetroCardFace(
                print: RetroCardPrint(encoded: encoded), metrics: metrics,
                palette: palette, isThumbnail: isThumbnail
            )
        }
        .background {
            RetroCardMount(metrics: metrics, palette: palette, isThumbnail: isThumbnail)
        }
    }
}

/// What stands behind a card: its contact shadow, the axle and the dark slit between the halves.
private struct RetroCardMount: View {
    let metrics: RetroCardMetrics
    let palette: RetroPalette
    let isThumbnail: Bool

    var body: some View {
        let size = metrics.size
        ZStack {
            Rectangle()
                .fill(EllipticalGradient(
                    colors: [palette.shadow, palette.shadow.opacity(0)],
                    center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5
                ))
                .frame(width: size.width * 1.1, height: size.height * 0.22)
                .offset(y: size.height / 2)
            if !isThumbnail {
                RoundedRectangle(cornerRadius: metrics.axleSize.height * 0.3)
                    .fill(LinearGradient(
                        colors: [palette.axleShade, palette.axleShine, palette.axleShade],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .frame(width: metrics.axleSize.width, height: metrics.axleSize.height)
            }
            Rectangle()
                .fill(palette.slit)
                .frame(width: size.width, height: metrics.hingeGap)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// Everything printed on a card, drawn at full card size: `SplitFlapFrame` cuts it at the hinge.
private struct RetroCardFace: View {
    let print: RetroCardPrint
    let metrics: RetroCardMetrics
    let palette: RetroPalette
    let isThumbnail: Bool

    var body: some View {
        let typeface = RetroTypeface.metrics
        let card = RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .circular)
        // Overlays, not a ZStack: the digits' line box is taller than the card, and a ZStack would
        // grow around it and re-centre, undoing the alignment on the figures' midline.
        card
            .fill(LinearGradient(colors: [palette.cardTop, palette.cardBottom], startPoint: .top, endPoint: .bottom))
            .overlay {
                if !isThumbnail {
                    // Light catching the top edge: part of the print, so it falls with the flap.
                    card.strokeBorder(
                        LinearGradient(
                            colors: [palette.rimLight, palette.rimLight.opacity(0)],
                            startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.1)
                        ),
                        lineWidth: metrics.highlightHeight
                    )
                }
            }
            .overlay {
                Text(print.number)
                    .font(RetroTypeface.digits(size: metrics.digitFontSize))
                    .foregroundStyle(palette.digits)
                    .alignmentGuide(HorizontalAlignment.center) { d in
                        RetroTypeface.inkCentre(of: print.number).map { $0 * metrics.digitFontSize } ?? d.width / 2
                    }
                    .alignmentGuide(VerticalAlignment.center) { d in
                        d[.firstTextBaseline] - metrics.digitFontSize * typeface.figureMidline
                    }
            }
            .overlay {
                if !isThumbnail {
                    Rectangle()
                        .fill(palette.hingeHighlight)
                        .frame(height: metrics.highlightHeight)
                        .offset(y: (metrics.hingeGap + metrics.highlightHeight) / 2)
                }
            }
            .overlay {
                if let meridiem = print.meridiem {
                    // Alignment guides don't cross the conditional, so a card-sized frame applies them.
                    Text(meridiem)
                        .font(RetroTypeface.digits(size: metrics.meridiemFontSize))
                        .tracking(metrics.meridiemFontSize * 0.06)
                        .foregroundStyle(palette.meridiem)
                        .alignmentGuide(.top) { d in
                            let capTop = d[.firstTextBaseline] - metrics.meridiemFontSize * typeface.capHeight
                            return capTop - metrics.meridiemInset.height
                        }
                        .alignmentGuide(.leading) { d in d[.leading] - metrics.meridiemInset.width }
                        .frame(width: metrics.size.width, height: metrics.size.height, alignment: .topLeading)
                }
            }
            .frame(width: metrics.size.width, height: metrics.size.height)
    }
}
