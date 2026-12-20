import AppKit
import TicMacCore

/// Non-interactive modes for the build and for automated tests. They render faces with
/// `ClockSnapshot` and exit without starting the app (no window, no menu bar item).
///
///     TicMac --snapshot <outdir> [--face airport|station|retro|all] [--size WxH]... [--date YYYY-MM-DD]
///            [--time HH:MM[:SS]] [--seconds] [--12h] [--no-date] [--theme dark|light] [--thumbnail]
///            [--scale N]
///     TicMac --saver-thumbnails <dir>
///     TicMac --selftest-wallpaper <seconds>   (runs the app: see WallpaperSelfTest)
@MainActor
enum CommandLineModes {
    /// Runs the mode requested by `arguments` (without the executable path) and returns its exit
    /// status, or nil when TicMac should start as an app.
    static func run(_ arguments: [String]) -> Int32? {
        do {
            if arguments.contains("--snapshot") {
                return try SnapshotRequest(arguments: arguments).render() ? 0 : 1
            }
            if arguments.contains("--saver-thumbnails") {
                try writeSaverThumbnails(arguments: arguments)
                return 0
            }
            // LaunchServices never passes "--" arguments, so an unknown one is a mistyped mode:
            // fail instead of starting the app, which would never exit in a build script.
            if let unknown = arguments.first(where: { $0.hasPrefix("--") && $0 != "--selftest-wallpaper" }) {
                throw CommandLineError("unknown argument: \(unknown)")
            }
            if arguments.contains("--selftest-wallpaper"), WallpaperSelfTest.duration(in: arguments) == nil {
                throw CommandLineError("--selftest-wallpaper needs a number of seconds greater than 0")
            }
            return nil
        } catch {
            printToStandardError("TicMac: \(error)\n\n\(usage)")
            return 1
        }
    }

    static let usage = """
        usage: TicMac --snapshot <outdir> [--face airport|station|retro|all] [--size WxH]...
                      [--date YYYY-MM-DD] [--time HH:MM[:SS]] [--seconds] [--12h] [--no-date]
                      [--theme dark|light] [--thumbnail] [--scale N]
               TicMac --saver-thumbnails <dir>
               TicMac --selftest-wallpaper <seconds>

        --date and --time set the moment drawn, in the local time zone (default: today at 09:41);
        --no-date hides the date on the face.
        """

    /// thumbnail.png (90x58) and thumbnail@2x.png (180x116) of the default face, for the screen
    /// saver bundle (System Settings shows them in the saver list).
    private static func writeSaverThumbnails(arguments: [String]) throws {
        var remaining = arguments[...]
        var directory: URL?
        while let argument = remaining.popFirst() {
            guard argument == "--saver-thumbnails" else {
                throw CommandLineError("unknown argument: \(argument)")
            }
            directory = URL(fileURLWithPath: try value(of: argument, in: &remaining), isDirectory: true)
        }
        guard let directory else { throw CommandLineError("--saver-thumbnails needs a directory") }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let date = try snapshotDate(hour: 9, minute: 41, second: 0)
        for (name, scale) in [("thumbnail.png", 1.0), ("thumbnail@2x.png", 2.0)] {
            guard let png = ClockSnapshot.pngData(
                settings: .default, date: date, size: CGSize(width: 90, height: 58), scale: scale, thumbnail: true
            ) else {
                throw CommandLineError("could not render \(name)")
            }
            let url = directory.appendingPathComponent(name)
            try png.write(to: url, options: .atomic)
            print(url.path)
        }
    }

    /// The value following `flag`, consumed from `remaining`.
    static func value(of flag: String, in remaining: inout ArraySlice<String>) throws -> String {
        guard let value = remaining.popFirst() else { throw CommandLineError("\(flag) needs a value") }
        return value
    }

    /// The given wall-clock time on `day` (today by default), in the current calendar and time zone.
    static func snapshotDate(on day: Date = Date(), hour: Int, minute: Int, second: Int) throws -> Date {
        guard let date = Calendar.current.date(bySettingHour: hour, minute: minute, second: second, of: day) else {
            throw CommandLineError(String(format: "the time %02d:%02d:%02d does not exist on that day", hour, minute, second))
        }
        return date
    }

    static func printToStandardError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}

struct CommandLineError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

/// `--snapshot`: one PNG per requested face and size, named
/// `<face>-<W>x<H>[-12h][-seconds][-nodate][-light][-thumb][@<scale>x].png`, with `-light` only for
/// the retro face (the only one with themes).
@MainActor
private struct SnapshotRequest {
    private var outputDirectory: URL
    private var faces = ClockFaceID.allCases
    private var sizes = [CGSize(width: 2560, height: 1600)]
    /// The start of the requested day, or nil for today.
    private var day: Date?
    private var time = (hour: 9, minute: 41, second: 0)
    private var settings = ClockSettings()
    private var thumbnail = false
    private var scale: CGFloat = 1

    init(arguments: [String]) throws {
        var outputDirectory: URL?
        var requestedSizes: [CGSize] = []
        var remaining = arguments[...]
        while let argument = remaining.popFirst() {
            switch argument {
            case "--snapshot":
                let path = try CommandLineModes.value(of: argument, in: &remaining)
                outputDirectory = URL(fileURLWithPath: path, isDirectory: true)
            case "--face":
                faces = try Self.parseFaces(CommandLineModes.value(of: argument, in: &remaining))
            case "--size":
                requestedSizes.append(try Self.parseSize(CommandLineModes.value(of: argument, in: &remaining)))
            case "--date":
                day = try Self.parseDay(CommandLineModes.value(of: argument, in: &remaining))
            case "--time":
                time = try Self.parseTime(CommandLineModes.value(of: argument, in: &remaining))
            case "--seconds":
                settings.showSeconds = true
            case "--12h":
                settings.use24Hour = false
            case "--no-date":
                settings.showDate = false
            case "--theme":
                let name = try CommandLineModes.value(of: argument, in: &remaining)
                guard let theme = RetroTheme(rawValue: name) else {
                    throw CommandLineError("unknown theme \(name) (expected dark or light)")
                }
                settings.retroTheme = theme
            case "--thumbnail":
                thumbnail = true
            case "--scale":
                let text = try CommandLineModes.value(of: argument, in: &remaining)
                guard let value = Double(text), value > 0 else {
                    throw CommandLineError("invalid --scale \(text) (expected a number greater than 0)")
                }
                scale = value
            default:
                throw CommandLineError("unknown argument: \(argument)")
            }
        }
        guard let outputDirectory else { throw CommandLineError("--snapshot needs an output directory") }
        self.outputDirectory = outputDirectory
        if !requestedSizes.isEmpty { sizes = requestedSizes }
    }

    /// Writes every PNG and prints its path. Returns false if any of them failed.
    func render() -> Bool {
        let date: Date
        do {
            try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
            date = try CommandLineModes.snapshotDate(
                on: day ?? Date(), hour: time.hour, minute: time.minute, second: time.second
            )
        } catch {
            CommandLineModes.printToStandardError("TicMac: \(error)")
            return false
        }

        var succeeded = true
        for face in faces {
            var faceSettings = settings
            faceSettings.face = face
            for size in sizes {
                let url = outputDirectory.appendingPathComponent(fileName(face: face, size: size))
                do {
                    guard let png = ClockSnapshot.pngData(
                        settings: faceSettings, date: date, size: size, scale: scale, thumbnail: thumbnail
                    ) else {
                        throw CommandLineError("rendering failed")
                    }
                    try png.write(to: url, options: .atomic)
                    print(url.path)
                } catch {
                    CommandLineModes.printToStandardError("TicMac: \(url.lastPathComponent): \(error)")
                    succeeded = false
                }
            }
        }
        return succeeded
    }

    private func fileName(face: ClockFaceID, size: CGSize) -> String {
        var parts = [face.rawValue, "\(Int(size.width))x\(Int(size.height))"]
        if !settings.use24Hour { parts.append("12h") }
        if settings.showSeconds { parts.append("seconds") }
        if !settings.showDate { parts.append("nodate") }
        if face == .retro, settings.retroTheme == .light { parts.append("light") }
        if thumbnail { parts.append("thumb") }
        let scaleSuffix = scale == 1 ? "" : String(format: "@%gx", Double(scale))
        return parts.joined(separator: "-") + scaleSuffix + ".png"
    }

    private static func parseFaces(_ text: String) throws -> [ClockFaceID] {
        if text == "all" { return ClockFaceID.allCases }
        guard let face = ClockFaceID(rawValue: text) else {
            let names = ClockFaceID.allCases.map(\.rawValue).joined(separator: ", ")
            throw CommandLineError("unknown face \(text) (expected one of: \(names), all)")
        }
        return [face]
    }

    private static func parseSize(_ text: String) throws -> CGSize {
        let parts = text.lowercased().split(separator: "x", omittingEmptySubsequences: false)
        guard parts.count == 2, let width = Int(parts[0]), let height = Int(parts[1]), width > 0, height > 0 else {
            throw CommandLineError("invalid --size \(text) (expected WxH, e.g. 2560x1600)")
        }
        return CGSize(width: width, height: height)
    }

    /// `YYYY-MM-DD`: the start of that day in the current calendar and time zone.
    private static func parseDay(_ text: String) throws -> Date {
        let invalid = CommandLineError("invalid --date \(text) (expected an existing day as YYYY-MM-DD, e.g. 2026-12-19)")
        let fields = text.split(separator: "-", omittingEmptySubsequences: false)
        let numbers = fields.compactMap { $0.allSatisfy(\.isWholeNumber) ? Int($0) : nil }
        guard fields.map(\.count) == [4, 2, 2], numbers.count == 3 else { throw invalid }
        let calendar = Calendar.current
        let components = DateComponents(year: numbers[0], month: numbers[1], day: numbers[2])
        guard components.isValidDate(in: calendar), let day = calendar.date(from: components) else { throw invalid }
        return day
    }

    private static func parseTime(_ text: String) throws -> (hour: Int, minute: Int, second: Int) {
        let fields = text.split(separator: ":", omittingEmptySubsequences: false)
        let numbers = fields.compactMap { Int($0) }
        guard (2...3).contains(fields.count), numbers.count == fields.count,
              (0...23).contains(numbers[0]), numbers.dropFirst().allSatisfy({ (0...59).contains($0) })
        else {
            throw CommandLineError("invalid --time \(text) (expected HH:MM or HH:MM:SS)")
        }
        return (numbers[0], numbers[1], numbers.count == 3 ? numbers[2] : 0)
    }
}
