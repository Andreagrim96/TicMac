// Loads a TicMac.saver the way the system's screen saver host does and runs it for a while, in
// windows outside every screen, then checks that each instance drew something and stops it. Used
// by smoke-test.sh: exits with 1 on a problem (a crash ends it with a signal).
//
//   saver-host <TicMac.saver> <seconds>

import AppKit
import ScreenSaver

struct HostError: LocalizedError {
    let errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }
}

let expectedClassName = "TicMacSaverView"

/// Below this share of lit pixels a render counts as black. Every face lights several percent of
/// its pixels, at every size.
let minimumLitShare = 0.001

@MainActor
func runSaver(at path: String, seconds: TimeInterval) throws {
    guard let bundle = Bundle(path: path) else { throw HostError("bundle non trovato: \(path)") }
    // NSBundle falls back to the first class in the binary when NSPrincipalClass is missing or
    // names no class: check the declaration itself.
    let declaredClass = bundle.object(forInfoDictionaryKey: "NSPrincipalClass") as? String
    guard declaredClass == expectedClassName else {
        throw HostError("NSPrincipalClass nell'Info.plist è \(declaredClass ?? "assente"), atteso \(expectedClassName)")
    }
    try bundle.loadAndReturnError()
    guard let principalClass = bundle.principalClass else {
        throw HostError("il bundle non ha una classe principale")
    }
    let name = NSStringFromClass(principalClass)
    guard name == expectedClassName, let saverClass = principalClass as? ScreenSaverView.Type else {
        throw HostError("classe principale inattesa: \(name)")
    }

    var running: [(view: ScreenSaverView, window: NSWindow)] = []
    for isPreview in [false, true] {
        // System Settings' preview is small; the screen saver itself fills the screen.
        let size = isPreview ? NSSize(width: 480, height: 300) : NSSize(width: 1440, height: 900)
        guard let view = saverClass.init(frame: NSRect(origin: .zero, size: size), isPreview: isPreview) else {
            throw HostError("init(frame:isPreview: \(isPreview)) ha restituito nil")
        }
        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -30_000, y: -30_000), size: size),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderFrontRegardless()
        view.startAnimation()
        guard view.isAnimating else { throw HostError("startAnimation non avvia il salvaschermo") }
        running.append((view, window))
    }

    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))

    for (view, window) in running {
        let mode = view.isPreview ? "anteprima" : "schermo intero"
        guard drawsSomething(view) else {
            throw HostError("non disegna nulla (\(mode)): l'immagine è tutta nera o vuota")
        }
        view.stopAnimation()
        guard !view.isAnimating else { throw HostError("stopAnimation non ferma il salvaschermo") }
        window.close()
    }
}

/// Whether a fresh render of the view lights at least `minimumLitShare` of its pixels, i.e. is
/// neither transparent nor black. The render ignores 3D transforms, which only changes flaps
/// caught mid-flip.
@MainActor
func drawsSomething(_ view: NSView) -> Bool {
    view.layoutSubtreeIfNeeded()
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
    view.cacheDisplay(in: view.bounds, to: rep)
    guard let image = rep.cgImage else { return false }

    // Redrawn as 8-bit premultiplied RGBA, so a transparent pixel reads as black.
    let width = image.width, height = image.height
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
        guard let context = CGContext(
            data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return true
    }
    guard drawn else { return false }

    let needed = max(1, Int(Double(width * height) * minimumLitShare))
    var lit = 0
    for index in stride(from: 0, to: pixels.count, by: 4)
    where max(pixels[index], pixels[index + 1], pixels[index + 2]) > 48 {
        lit += 1
        if lit == needed { return true }
    }
    return false
}

let arguments = CommandLine.arguments
guard arguments.count == 3, let seconds = TimeInterval(arguments[2]), seconds > 0 else {
    FileHandle.standardError.write(Data("uso: saver-host <TicMac.saver> <secondi>\n".utf8))
    exit(2)
}
MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.prohibited)
    do {
        try runSaver(at: arguments[1], seconds: seconds)
    } catch {
        print(error.localizedDescription)
        exit(1)
    }
}
