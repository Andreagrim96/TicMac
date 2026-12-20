import SwiftUI

/// Everything painted on the board housing: it only changes with the frame size or the settings,
/// so it is Equatable and skipped on clock ticks.
struct AirportBackdrop: View, Equatable {
    let layout: AirportLayout

    private var unit: CGFloat { layout.unit }

    var body: some View {
        ZStack(alignment: .topLeading) {
            AirportPalette.housing
            if !layout.isThumbnail { vignette }
            band
            header
            rule(at: layout.headerRuleY)
            ForEach(layout.panelX.indices, id: \.self) { panel in
                ForEach(layout.row.columns, id: \.field) { column in
                    AirportHeading(field: column.field, unit: unit, showsEnglish: !layout.isThumbnail)
                        .offset(x: layout.panelX[panel] + layout.row.headingX(for: column), y: layout.headingsTop)
                }
            }
            if !layout.isThumbnail {
                rule(at: layout.footerRuleY)
                legend
                clockCaption
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
    }

    private var vignette: some View {
        let size = layout.size
        return RadialGradient(
            colors: [.clear, Color.black.opacity(0.45)], center: .center,
            startRadius: min(size.width, size.height) * 0.3, endRadius: hypot(size.width, size.height) * 0.6
        )
    }

    private var band: some View {
        let edge = max(1, (unit * 0.04).rounded())
        return AirportPalette.bandFill
            .frame(width: layout.band.width, height: layout.band.height)
            .overlay(alignment: .top) { AirportPalette.bandEdge.frame(height: edge) }
            .overlay(alignment: .bottom) { AirportPalette.bandEdge.frame(height: edge) }
            .offset(x: layout.band.minX, y: layout.band.minY)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: unit * 0.3) {
            Image(systemName: "airplane.departure")
                .font(.system(size: unit * 0.74, weight: .semibold))
            Text("PARTENZE")
                .font(.system(size: unit * 0.96, weight: .bold).width(.condensed))
                .tracking(unit * 0.04)
            Text("DEPARTURES")
                .font(.system(size: unit * 0.44, weight: .semibold))
                .tracking(unit * 0.08)
                .foregroundStyle(AirportPalette.labelDim)
        }
        .foregroundStyle(AirportPalette.title)
        .fixedSize()
        .frame(height: layout.headerHeight)
        .offset(x: layout.boardX, y: layout.headerTop)
    }

    private func rule(at y: CGFloat) -> some View {
        AirportPalette.rule
            .frame(width: layout.boardWidth, height: max(1, (unit * 0.03).rounded()))
            .offset(x: layout.boardX, y: y)
    }

    private var legend: some View {
        HStack(spacing: unit * 0.9) {
            AirportLegendItem(lamp: .green, italian: "IN ORARIO", english: "ON TIME", unit: unit)
            AirportLegendItem(lamp: .amber, italian: "IMBARCO", english: "BOARDING", unit: unit)
            AirportLegendItem(lamp: .red, italian: "CHIUSO · RITARDO", english: "CLOSED · DELAYED", unit: unit)
        }
        .fixedSize()
        .frame(height: layout.headerHeight)
        .offset(x: layout.boardX, y: layout.footerTop)
    }

    private var clockCaption: some View {
        HStack(spacing: unit * 0.35) {
            Text("ORA LOCALE").foregroundStyle(AirportPalette.label)
            Text("·").foregroundStyle(AirportPalette.labelDim)
            Text("LOCAL TIME").foregroundStyle(AirportPalette.labelDim)
        }
        .font(.system(size: unit * 0.34, weight: .semibold))
        .tracking(unit * 0.12)
        .fixedSize()
        .frame(width: layout.size.width, height: unit)
        .offset(y: layout.clockLabelCenterY - unit / 2)
    }
}

/// A column heading: Italian over English, small, tracked and dim.
struct AirportHeading: View {
    let field: AirportField
    let unit: CGFloat
    let showsEnglish: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: unit * 0.05) {
            Text(field.heading.italian)
                .font(.system(size: unit * 0.34, weight: .semibold))
                .foregroundStyle(AirportPalette.label)
            if showsEnglish {
                Text(field.heading.english)
                    .font(.system(size: unit * 0.27, weight: .medium))
                    .foregroundStyle(AirportPalette.labelDim)
            }
        }
        .tracking(unit * 0.06)
        .fixedSize()
    }
}

/// A lamp colour explained in the footer.
struct AirportLegendItem: View {
    let lamp: AirportLamp
    let italian: String
    let english: String
    let unit: CGFloat

    var body: some View {
        HStack(alignment: .center, spacing: unit * 0.28) {
            AirportLampView(lamp: lamp, diameter: (unit * 0.28).rounded())
            HStack(alignment: .firstTextBaseline, spacing: unit * 0.22) {
                Text(italian)
                    .font(.system(size: unit * 0.32, weight: .semibold))
                    .foregroundStyle(AirportPalette.label)
                Text(english)
                    .font(.system(size: unit * 0.26, weight: .medium))
                    .foregroundStyle(AirportPalette.labelDim)
            }
            .tracking(unit * 0.06)
        }
    }
}
