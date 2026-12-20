import AppKit
import SwiftUI

/// Owns the gallery window. It is managed with AppKit rather than a SwiftUI window scene so that it
/// opens only when TicMac decides to (first launch, menu bar, reopening the app).
@MainActor
final class GalleryWindowController: NSObject, NSWindowDelegate {
    static let shared = GalleryWindowController()

    private var window: NSWindow?

    /// The gallery window while it is on screen, to attach alerts to.
    var visibleWindow: NSWindow? {
        guard let window, window.isVisible else { return nil }
        return window
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        AppModel.shared.refreshSystemStatus()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // The user may come back from System Settings after changing the login item or the saver.
        AppModel.shared.refreshSystemStatus()
    }

    func windowWillClose(_ notification: Notification) {
        // Release the window, and with it the live previews, once AppKit has finished closing it,
        // unless it was reopened in the meantime.
        DispatchQueue.main.async { [weak self] in
            if self?.window?.isVisible == false {
                self?.window = nil
            }
        }
    }

    private func makeWindow() -> NSWindow {
        let window = GalleryWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1040, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "TicMac"
        window.isReleasedWhenClosed = false
        // Opened on demand, never by window restoration; the frame autosave keeps its size and place.
        window.isRestorable = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenNone]
        window.delegate = self

        let content = NSHostingView(rootView: GalleryView(model: AppModel.shared))
        // SwiftUI only sets the minimum size; the user picks the rest.
        content.sizingOptions = [.minSize]
        window.contentView = content

        // Restores the last size and position, if any, over the centered default.
        window.center()
        window.setFrameAutosaveName("TicMacGallery")
        return window
    }
}

/// The gallery window. ⌘W is handled here so it closes the gallery whatever the main menu, which
/// SwiftUI builds and a menu bar app never shows, contains.
private final class GalleryWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
