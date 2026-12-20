import AppKit

/// A failure explained to the user in Italian: `title` is the alert's message, `message` its details.
struct AppError: LocalizedError {
    let title: String
    let message: String

    var errorDescription: String? { title }
    var recoverySuggestion: String? { message }
}

/// Alerts that can come from anywhere (menu bar, gallery, background saves). They appear as a
/// sheet on the gallery when it is open, otherwise as a standalone alert: being a menu bar app,
/// TicMac often has no window at all.
@MainActor
enum Alerts {
    static func show(_ error: Error) {
        present(NSAlert(error: error))
    }

    /// Asks before doing something; `action` runs only if the user picks `confirmButton`.
    static func confirm(_ title: String, message: String, confirmButton: String, action: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: confirmButton)
        alert.addButton(withTitle: "Annulla").keyEquivalent = "\u{1b}"
        present(alert) { response in
            if response == .alertFirstButtonReturn { action() }
        }
    }

    private static func present(
        _ alert: NSAlert,
        completion: @escaping (NSApplication.ModalResponse) -> Void = { _ in }
    ) {
        NSApp.activate()
        if let window = GalleryWindowController.shared.visibleWindow {
            window.makeKeyAndOrderFront(nil)
            alert.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion(alert.runModal())
        }
    }
}
