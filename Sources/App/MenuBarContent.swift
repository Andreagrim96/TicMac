import SwiftUI
import TicMacCore

/// The TicMac menu in the menu bar.
struct MenuBarContent: View {
    @ObservedObject var model: AppModel

    var body: some View {
        // One checkable item per face. An inline Picker would wrap the faces in separators of its
        // own: one at the very top of the menu and a second one next to the Divider below.
        ForEach(ClockFaceID.allCases) { face in
            Toggle(isOn: isSelected(face)) {
                Label(face.displayName, systemImage: face.symbolName)
            }
        }

        Divider()

        Toggle("Sfondo scrivania", isOn: $model.wallpaperEnabled)
        Button("Avvia salvaschermo") {
            model.startScreenSaver()
        }

        Divider()

        Button("Apri TicMac…") {
            GalleryWindowController.shared.show()
        }
        Button("Esci da TicMac") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    /// Checked for the selected face. Choosing a face selects it; choosing it again changes nothing.
    private func isSelected(_ face: ClockFaceID) -> Binding<Bool> {
        Binding(
            get: { model.settings.face == face },
            set: { if $0 { model.settings.face = face } }
        )
    }
}
