import SwiftUI

/// "Retrò": a minimalist flip clock inspired by mid-century mechanical flip clocks ("orologi a
/// palette"). Two big dark cards (hours and minutes) exactly centred on the frame, side by side or,
/// on portrait frames, stacked; an optional smaller seconds card; and the date in small spaced
/// capitals below. A card flips once when its number changes, or, saving energy, changes at once.
struct RetroFlipFace: View {
    let date: Date
    let settings: ClockSettings

    @Environment(\.ticMacIsThumbnail) private var isThumbnail
    @Environment(\.ticMacEnergySaving) private var energySaving

    static func updateInterval(for settings: ClockSettings) -> TimeInterval {
        settings.showSeconds ? 1 : 60
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = RetroLayout(frame: proxy.size, showSeconds: settings.showSeconds, isThumbnail: isThumbnail)
            let palette = RetroPalette(theme: settings.retroTheme)
            ZStack {
                RetroBackdrop(palette: palette).equatable()
                cards(layout: layout, palette: palette)
                    // A big card's flip redraws a good part of the screen for half a second.
                    .transformEnvironment(\.ticMacAnimationsEnabled) { enabled in
                        if energySaving { enabled = false }
                    }
                if settings.showDate {
                    Text(ClockText.longDate(date))
                        .font(RetroTypeface.label(size: layout.dateFontSize))
                        .tracking(layout.dateTracking)
                        .foregroundStyle(palette.date)
                        .fixedSize()
                        // Tracking also follows the last letter: shift back so the ink is centred.
                        .offset(x: layout.dateTracking / 2)
                        .position(layout.dateCentre)
                }
            }
        }
    }

    @ViewBuilder
    private func cards(layout: RetroLayout, palette: RetroPalette) -> some View {
        let reading = ClockReading(date: date, use24Hour: settings.use24Hour)
        // 12 h hours have no leading zero; ClockReading pads them with a space for boards.
        let hour = RetroCardPrint(
            number: reading.hourText.trimmingCharacters(in: .whitespaces),
            meridiem: reading.meridiem
        )
        // As in a mechanical movement, a change ripples from the seconds up to the hours.
        card(hour, size: layout.cardSize, palette: palette, flipDelay: 0.2)
            .position(layout.hoursCentre)
        card(RetroCardPrint(number: reading.minuteText), size: layout.cardSize, palette: palette, flipDelay: 0.1)
            .position(layout.minutesCentre)
        if settings.showSeconds {
            card(RetroCardPrint(number: reading.secondText), size: layout.secondsCardSize, palette: palette)
                .position(layout.secondsCentre)
        }
    }

    private func card(
        _ print: RetroCardPrint, size: CGSize, palette: RetroPalette, flipDelay: Double = 0
    ) -> some View {
        RetroCard(print: print, size: size, palette: palette, isThumbnail: isThumbnail, flipDelay: flipDelay)
            .equatable()
    }
}

/// The surface the cards stand on: a flat warm colour with a very soft vignette.
private struct RetroBackdrop: View, Equatable {
    let palette: RetroPalette

    var body: some View {
        EllipticalGradient(
            colors: [palette.backgroundCentre, palette.backgroundEdge],
            center: .center, startRadiusFraction: 0, endRadiusFraction: 0.75
        )
    }
}
