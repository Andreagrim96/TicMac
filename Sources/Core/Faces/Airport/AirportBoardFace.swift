import SwiftUI

/// "Aeroporto": an airport departures board made of split-flap units. The local time sits on big
/// yellow flaps in a band across the middle of the frame, with the next departures above and below.
struct AirportBoardFace: View {
    let date: Date
    let settings: ClockSettings
    /// The board (housing, departures, date) only changes on minute boundaries, the clock up to
    /// every second: `ClockFaceHostView` draws them as separate layers.
    var part = ClockFacePart.whole

    @Environment(\.ticMacIsThumbnail) private var isThumbnail

    static func updateInterval(for settings: ClockSettings) -> TimeInterval {
        settings.showSeconds ? 1 : 60
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = AirportLayout(size: proxy.size, settings: settings, isThumbnail: isThumbnail)
            ZStack(alignment: .topLeading) {
                if part != .clock { board(layout) }
                if part != .board { clock(layout) }
            }
            .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func board(_ layout: AirportLayout) -> some View {
        let departures = AirportSchedule.departures(at: date, count: layout.rowCount, use24Hour: settings.use24Hour)
        AirportBackdrop(layout: layout)
            .equatable()
        ForEach(departures.indices, id: \.self) { index in
            let origin = layout.rowOrigin(index)
            AirportDepartureRow(
                glyphs: layout.row.glyphs(for: departures[index]),
                lamp: departures[index].lamp,
                geometry: layout.row,
                ripple: layout.ripple,
                index: index
            )
            .equatable()
            .offset(x: origin.x, y: origin.y)
        }
        if settings.showDate {
            AirportDateFlaps(
                glyphs: AirportGlyphs.split(ClockText.shortDate(date), count: AirportLayout.dateUnits, alignRight: true),
                geometry: layout.row,
                ripple: layout.ripple
            )
            .equatable()
            .offset(x: layout.dateX, y: layout.headerTop + (layout.headerHeight - layout.unit) / 2)
        }
    }

    private func clock(_ layout: AirportLayout) -> some View {
        let reading = ClockReading(date: date, use24Hour: settings.use24Hour)
        // Two digits for the hour in 12 h mode too ("07:05 PM"): no unit stands blank, so the time
        // reads centred and fills the same units as in 24 h mode.
        let hour = String(format: "%02d", reading.displayHour)
        let time = hour + reading.minuteText + (settings.showSeconds ? reading.secondText : "")
        return AirportClock(
            digits: time.map { String($0) },
            meridiem: reading.meridiem,
            use24Hour: settings.use24Hour,
            geometry: layout.clock
        )
        .equatable()
    }
}
