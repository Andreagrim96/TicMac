// Compares the JSON lines printed by `TicMac --selftest-wallpaper` with the screens of this Mac:
// one window per screen, covering exactly that screen, at the desktop window level, shown and
// transparent to the mouse, its clock paused exactly when the self-test gives a reason for it.
// Used by smoke-test.sh: prints a summary, exits with 1 on a mismatch.
//
//   wallpaper-check <file with the self-test's output>

import AppKit

struct WallpaperWindow: Decodable {
    let displayID: CGDirectDisplayID
    let frame: [Double]
    let level: Int
    let isVisible: Bool
    let ignoresMouseEvents: Bool
    let occlusionVisible: Bool
    let paused: Bool
    let pauseReasons: [String]
}

/// Why the clock of a window can be paused, as the self-test names it.
let reasonNames = [
    "occluded": "finestra coperta",
    "displayAsleep": "schermo spento",
    "sessionInactive": "sessione non attiva",
    "screenLocked": "schermo bloccato",
    "screenSaver": "salvaschermo",
]

func describe(_ numbers: [Double]) -> String {
    numbers.map { String(format: "%g", $0) }.joined(separator: ",")
}

let arguments = CommandLine.arguments
guard arguments.count == 2, let output = try? String(contentsOfFile: arguments[1], encoding: .utf8) else {
    FileHandle.standardError.write(Data("uso: wallpaper-check <output del self-test>\n".utf8))
    exit(2)
}

var problems: [String] = []
var windows: [WallpaperWindow] = []
for line in output.split(separator: "\n") {
    do {
        windows.append(try JSONDecoder().decode(WallpaperWindow.self, from: Data(line.utf8)))
    } catch {
        problems.append("riga non valida: \(line)")
    }
}

let desktopLevel = Int(CGWindowLevelForKey(.desktopWindow))
let screens = NSScreen.screens
if windows.count != screens.count {
    problems.append("\(windows.count) finestre per \(screens.count) schermi")
}
var summary: [String] = []
for screen in screens {
    guard let display = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    else { continue }
    let name = "\(screen.localizedName) (\(display))"
    guard let window = windows.first(where: { $0.displayID == display }) else {
        problems.append("nessuna finestra su \(name)")
        continue
    }
    let frame = [screen.frame.minX, screen.frame.minY, screen.frame.width, screen.frame.height].map(Double.init)
    if window.frame != frame {
        problems.append("\(name): finestra \(describe(window.frame)), schermo \(describe(frame))")
    }
    if window.level != desktopLevel {
        problems.append("\(name): livello \(window.level), atteso \(desktopLevel)")
    }
    if !window.isVisible || !window.ignoresMouseEvents {
        problems.append("\(name): visibile \(window.isVisible), ignora il mouse \(window.ignoresMouseEvents)")
    }
    let reasons = window.pauseReasons.map { reasonNames[$0] ?? $0 }
    if let unknown = window.pauseReasons.first(where: { reasonNames[$0] == nil }) {
        problems.append("\(name): motivo di pausa sconosciuto \(unknown)")
    }
    if window.paused && reasons.isEmpty {
        problems.append("\(name): orologio in pausa senza motivo")
    } else if !window.paused && !reasons.isEmpty {
        problems.append("\(name): orologio non in pausa nonostante: \(reasons.joined(separator: ", "))")
    }
    if window.occlusionVisible && window.pauseReasons.contains("occluded") {
        problems.append("\(name): orologio in pausa per finestra coperta, ma la finestra è visibile")
    }
    let state = window.paused ? "in pausa: \(reasons.joined(separator: ", "))" : "orologio attivo"
    summary.append("\(name) \(describe(frame)) (\(state))")
}

if problems.isEmpty {
    print("livello \(desktopLevel) su \(summary.joined(separator: "; "))")
} else {
    print(problems.joined(separator: "; "))
    exit(1)
}
