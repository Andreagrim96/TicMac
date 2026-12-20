import Foundation

/// The time split into the pieces clock faces display. Faces should build their strings from this
/// instead of formatting dates themselves, so 12/24 h and seconds behave the same everywhere.
public struct ClockReading: Equatable, Sendable {
    public let hour24: Int   // 0…23
    public let minute: Int   // 0…59
    public let second: Int   // 0…59
    public let use24Hour: Bool

    public init(date: Date, use24Hour: Bool, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        hour24 = c.hour ?? 0
        minute = c.minute ?? 0
        second = c.second ?? 0
        self.use24Hour = use24Hour
    }

    /// Hour as shown: 0…23 in 24 h mode, 1…12 in 12 h mode.
    public var displayHour: Int {
        if use24Hour { return hour24 }
        let h = hour24 % 12
        return h == 0 ? 12 : h
    }

    public var isPM: Bool { hour24 >= 12 }

    /// Two characters. 24 h: zero padded ("09"). 12 h: space padded (" 9"), like real boards.
    public var hourText: String {
        let h = displayHour
        if use24Hour { return String(format: "%02d", h) }
        return h < 10 ? " \(h)" : "\(h)"
    }

    /// Two characters, zero padded.
    public var minuteText: String { String(format: "%02d", minute) }

    /// Two characters, zero padded.
    public var secondText: String { String(format: "%02d", second) }

    /// "AM"/"PM" in 12 h mode, nil in 24 h mode.
    public var meridiem: String? { use24Hour ? nil : (isPM ? "PM" : "AM") }
}

/// Italian date strings and text helpers shared by the faces.
public enum ClockText {
    public static let italian = Locale(identifier: "it_IT")

    /// "SABATO 19 DICEMBRE" (uppercase, Italian, accents kept: "VENERDÌ").
    public static func longDate(_ date: Date) -> String {
        format(date, "EEEE d MMMM").uppercased(with: italian)
    }

    /// "SAB 19 DIC" (uppercase, Italian).
    public static func shortDate(_ date: Date) -> String {
        format(date, "EEE d MMM").replacingOccurrences(of: ".", with: "").uppercased(with: italian)
    }

    /// "19/12/2026"
    public static func numericDate(_ date: Date) -> String {
        format(date, "dd/MM/yyyy")
    }

    /// Uppercases and removes accents ("VENERDÌ" → "VENERDI") for character sets without them
    /// (split-flap drums, dot-matrix fonts).
    public static func folded(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: italian)
            .uppercased(with: italian)
    }

    private static let formatters = DateFormatterCache(locale: italian)

    private static func format(_ date: Date, _ template: String) -> String {
        formatters.string(from: date, format: template)
    }
}

/// Date formatters are costly to make (about 90 µs each), so one per format is kept. Every call
/// compares the current time zone with theirs and makes them again when the system's zone (or the
/// process's default) has changed, so they need no notification; their locale, and with it their
/// calendar, is fixed. The lock lets any thread call.
private final class DateFormatterCache: @unchecked Sendable {
    private let locale: Locale
    private let lock = NSLock()
    private var timeZone = TimeZone.current
    private var formatters: [String: DateFormatter] = [:]

    init(locale: Locale) {
        self.locale = locale
    }

    func string(from date: Date, format: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        let zone = TimeZone.current
        if zone != timeZone {
            timeZone = zone
            formatters.removeAll()
        }
        if let formatter = formatters[format] {
            return formatter.string(from: date)
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = zone
        formatter.dateFormat = format
        formatters[format] = formatter
        return formatter.string(from: date)
    }
}

/// Small deterministic PRNG (SplitMix64) so decorative content (flights, trains) is stable:
/// the same seed always gives the same sequence, on every launch and in every process.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

    public init(seed: Int) { self.init(seed: UInt64(bitPattern: Int64(seed))) }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform integer in 0..<upperBound (upperBound > 0).
    public mutating func int(_ upperBound: Int) -> Int {
        Int(next() % UInt64(max(upperBound, 1)))
    }

    /// Picks an element (array must not be empty).
    public mutating func pick<T>(_ items: [T]) -> T { items[int(items.count)] }

    /// True with the given probability (0…1).
    public mutating func chance(_ probability: Double) -> Bool {
        Double(next() % 1_000_000) / 1_000_000 < probability
    }
}
