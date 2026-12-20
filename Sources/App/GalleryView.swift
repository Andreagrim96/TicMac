import SwiftUI
import TicMacCore

/// The TicMac window: a live preview of the selected face, the catalog of faces, the face options
/// and what to do with the clock (wallpaper, screen saver and lock screen).
struct GalleryView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                header
                LivePreview(settings: model.settings)
                FaceCatalog(model: model)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()

            SettingsPanel(model: model)
                .frame(width: 340)
        }
        // Wide enough for three face cards (3 × 186 + 2 × 12, plus padding) beside the settings.
        .frame(minWidth: 975, minHeight: 620)
        .sheet(isPresented: $model.showsScreenSaverInstructions) {
            ScreenSaverInstructionsView(openSystemSettings: ScreenSaverInstaller.openSystemSettings)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.settings.face.displayName)
                    .font(.title2.weight(.semibold))
                Spacer(minLength: 12)
                EnergySavingNote()
            }
            Text(model.settings.face.subtitle)
                .foregroundStyle(.secondary)
        }
    }
}

/// While macOS saves energy (Low Power Mode, a hot Mac) the faces animate less: says so, on the
/// line of the face's name, without moving anything else.
private struct EnergySavingNote: View {
    @ObservedObject private var energySaving = EnergySaving.shared

    var body: some View {
        if energySaving.isActive {
            Label("Risparmio energetico attivo: animazioni ridotte", systemImage: "leaf.fill")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

/// The selected face, live, at the size of the screen the window is on, scaled down: what the
/// wallpaper shows. It is centred on a stage as wide as the column, so that whatever the window's
/// proportions the edges line up with the header and the catalog.
private struct LivePreview: View {
    let settings: ClockSettings

    var body: some View {
        FacePreview(settings: settings, referenceSize: NSScreen.main?.frame.size ?? CGSize(width: 1440, height: 900))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.quaternary)
            }
            .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The fill of the settings' grouped sections, in light and dark appearance alike.
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Every face as a card with a still miniature. Scrolls sideways once there are more faces than fit.
private struct FaceCatalog: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quadranti")
                .font(.headline)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(ClockFaceID.allCases) { face in
                        FaceCard(face: face, settings: model.settings, isSelected: face == model.settings.face) {
                            model.settings.face = face
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A face in the catalog, drawn with the current options; clicking it selects the face.
private struct FaceCard: View {
    let face: ClockFaceID
    let settings: ClockSettings
    let isSelected: Bool
    let select: () -> Void

    @State private var isHovered = false

    private static let previewSize = CGSize(width: 176, height: 110)
    /// The size the miniature is laid out at before scaling, small enough to use the thumbnail rendering.
    private static let referenceSize = CGSize(width: 480, height: 300)
    /// Room around the miniature for the ring, which stays 2 points away from it when selected.
    private static let ringInset: CGFloat = 5

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 8) {
                FaceThumbnail(settings: faceSettings, referenceSize: Self.referenceSize, size: Self.previewSize)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(Self.ringInset)
                    .overlay {
                        RoundedRectangle(cornerRadius: 8 + Self.ringInset, style: .continuous)
                            .strokeBorder(ringColor, lineWidth: isSelected ? 3 : 1)
                    }

                VStack(alignment: .leading, spacing: 2) {
                    // The selection mark goes beside the name: on the miniature it would hide part of the face.
                    HStack(spacing: 4) {
                        Text(face.displayName)
                        Spacer(minLength: 0)
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .font(.headline)
                    Text(face.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2, reservesSpace: true)
                }
                .padding(.horizontal, Self.ringInset)
            }
            .frame(width: Self.previewSize.width + 2 * Self.ringInset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(face.displayName)
        .accessibilityHint(face.subtitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The options as this face shows them. The theme only applies to Retrò: changing it leaves the
    /// other cards' images alone.
    private var faceSettings: ClockSettings {
        var settings = settings
        settings.face = face
        if face != .retro { settings.retroTheme = ClockSettings.default.retroTheme }
        return settings
    }

    private var ringColor: Color {
        if isSelected { return .accentColor }
        return .primary.opacity(isHovered ? 0.3 : 0.1)
    }
}

/// The options of the selected face, then what TicMac does with it.
private struct SettingsPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section("Opzioni") {
                Toggle("Formato 24 ore", isOn: $model.settings.use24Hour)
                Toggle("Mostra i secondi", isOn: $model.settings.showSeconds)
                Toggle("Mostra la data", isOn: $model.settings.showDate)
                if model.settings.face == .retro {
                    Picker("Tema", selection: $model.settings.retroTheme) {
                        ForEach(RetroTheme.allCases) { theme in
                            Text(theme.displayName).tag(theme)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }

            Section {
                Toggle("Usa come sfondo della scrivania", isOn: $model.wallpaperEnabled)
                LabeledContent {
                    Button(model.screenSaverInstalled ? "Apri impostazioni…" : "Installa…") {
                        model.setUpScreenSaver()
                    }
                } label: {
                    Text("Usa come salvaschermo e blocco schermo")
                    Text(model.screenSaverInstalled ? "Salvaschermo installato" : "Salvaschermo non installato")
                }
                LabeledContent {
                    Button("Avvia") {
                        model.startScreenSaver()
                    }
                } label: {
                    Text("Mostra subito l’orologio")
                    Text("Avvia il salvaschermo e, se la password è richiesta subito, blocca il Mac")
                }
            } header: {
                Text("Sfondo e blocco schermo")
            } footer: {
                Text("macOS non permette alle app di disegnare sulla schermata di blocco: TicMac usa il salvaschermo, che mostra l’orologio anche a Mac bloccato se la password è richiesta subito dopo il suo avvio.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                )) {
                    Text("Apri al login")
                    Text("Mantiene l’orologio sulla scrivania dopo ogni riavvio")
                }
            } footer: {
                Text(Self.versionText)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
    }

    private static var versionText: String {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            return "TicMac"
        }
        return "TicMac \(version)"
    }
}
