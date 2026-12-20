import SwiftUI

/// Shown after installing the screen saver: what to choose in System Settings so that the clock
/// appears when the Mac locks.
struct ScreenSaverInstructionsView: View {
    let openSystemSettings: () -> Void
    /// Which System Settings layout the steps describe. Settable so both can be previewed.
    var screenSaverIsInWallpaperPane = ScreenSaverInstaller.screenSaverIsInWallpaperPane

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "lock.display")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text("L’orologio sul blocco schermo")
                        .font(.title3.weight(.semibold))
                    Text("Il salvaschermo TicMac è installato. Completa la configurazione in Impostazioni di Sistema:")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                if screenSaverIsInWallpaperPane {
                    step(1, "In “Sfondo” fai clic su “Salvaschermo…”, scegli “TicMac” e, in “Avvia salvaschermo”, scegli dopo quanto tempo.")
                    step(2, "In “Schermata di blocco” imposta “Richiedi una password dopo l’avvio del salvaschermo o lo spegnimento dello schermo” su “Immediatamente”.")
                } else {
                    // macOS 14 and 15 label the lock screen options differently, so step 2 describes
                    // them instead of quoting them.
                    step(1, "In “Salvaschermo” scegli “TicMac”.")
                    step(2, "In “Schermata di blocco” scegli dopo quanto tempo si avvia il salvaschermo e imposta la richiesta della password su “Immediatamente”.")
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                note("lightbulb", "Suggerimento: “Avvia salvaschermo” nel menu di TicMac mostra subito l’orologio.")
                // System Settings' preview process keeps running the saver code it loaded first.
                note("arrow.clockwise", "Dopo un aggiornamento di TicMac, chiudi e riapri Impostazioni di Sistema se mostra ancora la versione precedente del salvaschermo.")
            }
            .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Apri Impostazioni di Sistema", action: openSystemSettings)
                Button("Fine") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 500)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        row(Image(systemName: "\(number).circle.fill").foregroundStyle(Color.accentColor), text)
    }

    private func note(_ systemImage: String, _ text: String) -> some View {
        row(Image(systemName: systemImage), text)
    }

    /// The symbols have different widths: a fixed column lines up the texts of steps and notes.
    private func row(_ icon: some View, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            icon.frame(width: 20)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
