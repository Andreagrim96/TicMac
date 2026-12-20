import Foundation

/// Generic Italian train categories (no operator brands).
enum StationTrainCategory: CaseIterable, Sendable {
    case regionale, regionaleVeloce, interCity, interCityNotte, altaVelocita, euroCity, euroNight

    var label: String {
        switch self {
        case .regionale: return "REG"
        case .regionaleVeloce: return "RV"
        case .interCity: return "IC"
        case .interCityNotte: return "ICN"
        case .altaVelocita: return "AV"
        case .euroCity: return "EC"
        case .euroNight: return "EN"
        }
    }

    /// Label for narrow boards: two letters at most, so the train column stays as narrow.
    var shortLabel: String {
        switch self {
        case .regionale: return "R"
        case .interCityNotte: return "IC"
        default: return label
        }
    }

    var isNightTrain: Bool { self == .interCityNotte || self == .euroNight }
}

/// A destination as printed on the board, plus a shorter form for narrow columns and the main
/// stops on the way, in travel order, for boards wide enough to list them.
struct StationDestination: Equatable, Sendable {
    let name: String
    let shortName: String
    let stops: [String]

    init(_ name: String, short shortName: String? = nil, via stops: [String]) {
        self.name = name
        self.shortName = shortName ?? name
        self.stops = stops
    }
}

struct StationDeparture: Equatable, Identifiable, Sendable {
    /// Unique per run of a train: the same train on the same day always has the same id.
    let id: Int
    let scheduled: Date
    let category: StationTrainCategory
    let number: Int
    let destination: StationDestination
    /// Minutes late; 0 = on time.
    let delay: Int
    let platform: Int

    /// When the train actually leaves, and so leaves the board.
    var departure: Date { scheduled.addingTimeInterval(TimeInterval(delay * 60)) }
}

/// A made-up but plausible timetable of the departures from Milano Centrale, the same in every
/// process and on every launch. The board never names the station, so every destination, stop
/// list, category and hour has to make sense for a train leaving Milano Centrale.
///
/// Like a real timetable it repeats every day: the day's trains are drawn once, each 15-minute slot
/// from a generator seeded by the slot, so the 09:45 to Firenze is the same train every morning.
/// Only the delays change from day to day: they are seeded by the date as well.
enum StationTimetable {
    private static let minutesPerDay = 24 * 60
    private static let slotMinutes = 15
    private static let slotsPerDay = minutesPerDay / slotMinutes
    private static let maxDelay = 30
    private static let timetableSeed = 0x7EA1_0000
    /// The station is closed at night: no train leaves from 00:30 to 04:30.
    private static let closedMinutes = 30..<(4 * 60 + 30)
    /// A destination doesn't come back within this many minutes, whatever the train.
    private static let repeatMinutes = 15

    /// The first `count` trains that have not left yet at `date`, in timetable order.
    /// - Parameter keepsLateTrains: a late train stays on the board until it actually departs.
    ///   Boards without a delay column pass false, so they never show a time that has passed.
    static func departures(
        after date: Date,
        count: Int,
        keepsLateTrains: Bool,
        calendar: Calendar = .current
    ) -> [StationDeparture] {
        guard count > 0 else { return [] }
        // Start early enough to catch trains that are still waiting because they are late.
        let start = date.addingTimeInterval(-TimeInterval(maxDelay * 60))
        var day = calendar.startOfDay(for: start)
        let parts = calendar.dateComponents([.hour, .minute], from: start)
        var slot = ((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) / slotMinutes

        var result: [StationDeparture] = []
        // Two days of slots always hold enough trains; the bound only guarantees termination.
        var remainingSlots = 2 * slotsPerDay
        while result.count < count, remainingSlots > 0 {
            result += trains(day: day, slot: slot, calendar: calendar).filter {
                (keepsLateTrains ? $0.departure : $0.scheduled) > date
            }
            remainingSlots -= 1
            slot += 1
            if slot == slotsPerDay {
                slot = 0
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return Array(result.prefix(count))
    }

    /// The trains scheduled in one slot of one day, sorted by time.
    private static func trains(day: Date, slot: Int, calendar: Calendar) -> [StationDeparture] {
        let date = calendar.dateComponents([.year, .month, .day], from: day)
        let dayKey = (date.year ?? 0) * 10_000 + (date.month ?? 0) * 100 + (date.day ?? 0)

        return dailyTrains[slot].enumerated().compactMap { ordinal, train in
            let hour = train.minute / 60
            let minute = train.minute % 60
            guard let scheduled = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  calendar.isDate(scheduled, inSameDayAs: day) else {
                return nil
            }
            // A time that doesn't exist that day (a daylight-saving gap) comes back moved to a
            // later one, even on the next day: that day the train doesn't run.
            let actual = calendar.dateComponents([.hour, .minute], from: scheduled)
            guard actual.hour == hour, actual.minute == minute else { return nil }
            let id = dayKey * 1000 + slot * 8 + ordinal
            var today = SeededRandom(seed: id)
            return StationDeparture(
                id: id, scheduled: scheduled, category: train.category, number: train.number,
                destination: train.destination, delay: delay(random: &today), platform: train.platform
            )
        }
    }

    // MARK: - The day's timetable

    /// A train of the daily timetable, before it is placed on a date.
    private struct Train: Sendable {
        /// Minutes after midnight.
        let minute: Int
        let category: StationTrainCategory
        let number: Int
        let destination: StationDestination
        let platform: Int
    }

    /// The day's trains, slot by slot. The timetable is the same every day, so it is drawn once.
    private static let dailyTrains: [[Train]] = drawDay()

    /// Draws the day's trains slot by slot, each slot from its own seeded generator, in time order:
    /// a destination that would come back too soon (or a second night train to the same place)
    /// moves on to the next one of its list, and a number already in use (in any category) to the
    /// next free one.
    private static func drawDay() -> [[Train]] {
        var day = [[Train]](repeating: [], count: slotsPerDay)
        var timeline: [Train] = []
        var usedNumbers = Set<Int>()
        var nightDestinations = Set<String>()
        // From the morning opening on, so the trains just after midnight follow those before it.
        let firstSlot = closedMinutes.upperBound / slotMinutes
        for offset in 0..<slotsPerDay {
            let slot = (firstSlot + offset) % slotsPerDay
            let hour = slot * slotMinutes / 60
            var random = SeededRandom(seed: timetableSeed + slot)
            var minutes: [Int] = []
            let count = trainCount(slot: slot, random: &random)
            while minutes.count < count {
                let minute = random.int(slotMinutes)
                if !minutes.contains(minute) { minutes.append(minute) }
            }

            for minute in minutes.sorted() {
                let category = self.category(hour: hour, random: &random)
                var number = self.number(for: category, random: &random)
                let lines = destinations(for: category)
                let drawn = random.int(lines.count)
                let platform = self.platform(for: category, random: &random)

                let minuteOfDay = slot * slotMinutes + minute
                var taken = Set(timeline.reversed()
                    .prefix(while: { (minuteOfDay - $0.minute + minutesPerDay) % minutesPerDay < repeatMinutes })
                    .map(\.destination.name))
                if category.isNightTrain { taken.formUnion(nightDestinations) }
                let destination = (0..<lines.count).lazy.map { lines[(drawn + $0) % lines.count] }
                    .first(where: { !taken.contains($0.name) }) ?? lines[drawn]
                if category.isNightTrain { nightDestinations.insert(destination.name) }
                while !usedNumbers.insert(number).inserted { number += 1 }

                let train = Train(
                    minute: minuteOfDay, category: category, number: number,
                    destination: destination, platform: platform
                )
                day[slot].append(train)
                timeline.append(train)
            }
        }
        return day
    }

    /// Departures per slot: busy at rush hours, few late at night, none while the station is closed.
    private static func trainCount(slot: Int, random: inout SeededRandom) -> Int {
        let minute = slot * slotMinutes
        guard !closedMinutes.contains(minute) else { return 0 }
        switch minute / 60 {
        case 0..<5: return random.chance(0.45) ? 1 : 0
        case 5, 21..<24: return 1 + random.int(2)
        case 6..<10, 17..<20: return 2 + random.int(3)
        default: return 2 + random.int(2)
        }
    }

    private static func category(hour: Int, random: inout SeededRandom) -> StationTrainCategory {
        let roll = random.int(100)
        // The night trains leave in the evening. Later at night, and before 5 am, only regional
        // trains run; EuroCity trains run in the daytime.
        if (20..<23).contains(hour), roll < 30 { return roll < 10 ? .euroNight : .interCityNotte }
        if hour < 5 || hour >= 22 { return roll < 60 ? .regionale : .regionaleVeloce }
        switch roll {
        case 0..<34: return .regionale
        case 34..<54: return .regionaleVeloce
        case 54..<80: return .altaVelocita
        case 80..<92: return .interCity
        default: return (6..<21).contains(hour) ? .euroCity : .interCity
        }
    }

    private static func number(for category: StationTrainCategory, random: inout SeededRandom) -> Int {
        switch category {
        case .regionale: return 2001 + random.int(5000)
        case .regionaleVeloce: return 2001 + random.int(2000)
        case .interCity: return 501 + random.int(300)
        case .interCityNotte: return 1951 + random.int(30)
        case .altaVelocita: return random.chance(0.6) ? 9501 + random.int(200) : 8501 + random.int(100)
        case .euroCity: return 11 + random.int(50)
        case .euroNight: return 201 + random.int(100)
        }
    }

    private static func platform(for category: StationTrainCategory, random: inout SeededRandom) -> Int {
        switch category {
        case .regionale, .regionaleVeloce: return 1 + random.int(20)
        default: return 4 + random.int(13)
        }
    }

    /// Mostly on time; sometimes a few minutes late, rarely a lot. (Late trains stay on the board
    /// longer, so they show up more often than these odds suggest.)
    private static func delay(random: inout SeededRandom) -> Int {
        switch random.int(100) {
        case 0..<72: return 0
        case 72..<90: return 2 + random.int(7)
        case 90..<97: return 10 + random.int(6)
        default: return 20 + random.int(maxDelay - 19)
        }
    }

    // MARK: - Destinations

    private static func destinations(for category: StationTrainCategory) -> [StationDestination] {
        switch category {
        case .regionale, .regionaleVeloce: return regional
        case .altaVelocita, .interCity: return national
        case .euroCity: return euroCity
        case .euroNight: return euroNight
        case .interCityNotte: return interCityNotte
        }
    }

    /// Every destination of the timetable.
    static let allDestinations = national + regional + euroCity + euroNight + interCityNotte

    private static let national: [StationDestination] = [
        StationDestination("VENTIMIGLIA", via: ["GENOVA P.P.", "SAVONA", "SANREMO"]),
        StationDestination("ROMA TERMINI", via: ["BOLOGNA C.LE", "FIRENZE S.M.N."]),
        StationDestination("NAPOLI CENTRALE", short: "NAPOLI C.LE", via: ["FIRENZE S.M.N.", "ROMA TERMINI"]),
        StationDestination("TORINO PORTA NUOVA", short: "TORINO P.N.", via: ["TORINO P. SUSA"]),
        StationDestination("VENEZIA S. LUCIA", short: "VENEZIA S.L.", via: ["PADOVA", "VENEZIA MESTRE"]),
        StationDestination("BOLOGNA CENTRALE", short: "BOLOGNA C.LE", via: ["PARMA", "REGGIO EMILIA", "MODENA"]),
        StationDestination("FIRENZE S.M.N.", short: "FIRENZE SMN", via: ["BOLOGNA C.LE", "PRATO C.LE"]),
        StationDestination("VERONA PORTA NUOVA", short: "VERONA P.N.", via: ["BRESCIA", "DESENZANO", "PESCHIERA"]),
        StationDestination("GENOVA P. PRINCIPE", short: "GENOVA P.P.", via: ["PAVIA", "VOGHERA", "TORTONA"]),
        StationDestination("BARI CENTRALE", short: "BARI C.LE", via: ["ANCONA", "PESCARA C.LE", "FOGGIA"]),
        StationDestination("TRIESTE CENTRALE", short: "TRIESTE C.LE", via: ["PADOVA", "VENEZIA MESTRE", "MONFALCONE"]),
        StationDestination("SALERNO", via: ["ROMA TERMINI", "NAPOLI C.LE"]),
        StationDestination("REGGIO CALABRIA C.LE", short: "REGGIO CAL.", via: ["SALERNO", "PAOLA", "LAMEZIA TERME"]),
        StationDestination("LECCE", via: ["FOGGIA", "BARI C.LE", "BRINDISI"]),
        StationDestination("ANCONA", via: ["BOLOGNA C.LE", "RIMINI", "PESARO"]),
        StationDestination("PESCARA CENTRALE", short: "PESCARA C.LE", via: ["BOLOGNA C.LE", "RIMINI", "ANCONA"]),
        StationDestination("PADOVA", via: ["BRESCIA", "VERONA P.N.", "VICENZA"]),
        StationDestination("LIVORNO CENTRALE", short: "LIVORNO C.LE", via: ["GENOVA P.P.", "LA SPEZIA C.LE", "PISA C.LE"]),
        StationDestination("TRENTO", via: ["VERONA P.N.", "ROVERETO"]),
        StationDestination("BOLZANO", via: ["VERONA P.N.", "ROVERETO", "TRENTO"]),
        StationDestination("UDINE", via: ["VENEZIA MESTRE", "TREVISO C.LE", "CONEGLIANO"]),
        StationDestination("TARANTO", via: ["BARI C.LE", "GIOIA DEL COLLE"]),
        StationDestination("PISA CENTRALE", short: "PISA C.LE", via: ["GENOVA P.P.", "LA SPEZIA C.LE", "VIAREGGIO"]),
        StationDestination("LA SPEZIA C.LE", short: "LA SPEZIA", via: ["GENOVA P.P.", "RAPALLO", "SESTRI LEVANTE"]),
        StationDestination("RIMINI", via: ["BOLOGNA C.LE", "FORLI'", "CESENA"]),
        StationDestination("PERUGIA", via: ["FIRENZE S.M.N.", "AREZZO", "TERONTOLA"]),
    ]

    private static let regional: [StationDestination] = [
        StationDestination("BERGAMO", via: ["PIOLTELLO", "TREVIGLIO"]),
        StationDestination("COMO S. GIOVANNI", short: "COMO S.G.", via: ["MONZA", "SEREGNO", "CANTU'"]),
        StationDestination("LECCO", via: ["MONZA", "ARCORE", "CARNATE"]),
        StationDestination("PAVIA", via: ["MILANO ROGOREDO", "LOCATE TRIULZI"]),
        StationDestination("PIACENZA", via: ["MILANO ROGOREDO", "LODI", "CODOGNO"]),
        StationDestination("CREMONA", via: ["TREVIGLIO", "CREMA"]),
        StationDestination("VARESE", via: ["RHO", "GALLARATE"]),
        StationDestination("NOVARA", via: ["RHO", "MAGENTA", "TRECATE"]),
        StationDestination("ALESSANDRIA", via: ["PAVIA", "VOGHERA", "TORTONA"]),
        StationDestination("VERONA PORTA NUOVA", short: "VERONA P.N.", via: ["TREVIGLIO", "BRESCIA", "DESENZANO"]),
        StationDestination("BRESCIA", via: ["TREVIGLIO", "CHIARI", "ROVATO"]),
        StationDestination("MANTOVA", via: ["CODOGNO", "CREMONA", "PIADENA"]),
        StationDestination("MODENA", via: ["PIACENZA", "PARMA", "REGGIO EMILIA"]),
        StationDestination("PARMA", via: ["PIACENZA", "FIDENZA"]),
        StationDestination("REGGIO EMILIA", short: "REGGIO E.", via: ["PIACENZA", "FIDENZA", "PARMA"]),
        StationDestination("TIRANO", via: ["MONZA", "LECCO", "SONDRIO"]),
        StationDestination("LOCARNO", via: ["COMO S.G.", "CHIASSO", "LUGANO"]),
        StationDestination("MALPENSA AEROPORTO", short: "MALPENSA", via: ["MILANO BOVISA", "SARONNO", "BUSTO ARSIZIO FN"]),
        StationDestination("GENOVA BRIGNOLE", short: "GENOVA BR.", via: ["PAVIA", "VOGHERA", "GENOVA P.P."]),
        StationDestination("TORINO PORTA NUOVA", short: "TORINO P.N.", via: ["NOVARA", "VERCELLI", "CHIVASSO"]),
        StationDestination("VOGHERA", via: ["MILANO ROGOREDO", "PAVIA"]),
        StationDestination("SONDRIO", via: ["MONZA", "LECCO", "COLICO"]),
        StationDestination("SAVONA", via: ["GENOVA P.P.", "ARENZANO", "VARAZZE"]),
        StationDestination("TREVIGLIO", via: ["MILANO LAMBRATE", "PIOLTELLO"]),
        StationDestination("DOMODOSSOLA", via: ["GALLARATE", "ARONA", "STRESA"]),
        StationDestination("GALLARATE", via: ["RHO", "PARABIAGO", "LEGNANO"]),
        StationDestination("ASTI", via: ["PAVIA", "VOGHERA", "ALESSANDRIA"]),
        StationDestination("CHIASSO", via: ["MONZA", "SEREGNO", "COMO S.G."]),
        StationDestination("LODI", via: ["MILANO ROGOREDO", "MELEGNANO"]),
    ]

    /// Switzerland, Frankfurt by way of Zürich, and Venice for the ECs that come from Switzerland.
    /// Zürich, which has the most EuroCity trains, is listed twice.
    private static let euroCity: [StationDestination] = {
        let zurich = StationDestination("ZURIGO", via: ["COMO S.G.", "LUGANO", "BELLINZONA"])
        return [
            zurich,
            StationDestination("GINEVRA", via: ["DOMODOSSOLA", "BRIGA", "LOSANNA"]),
            StationDestination("BASILEA", via: ["DOMODOSSOLA", "BRIGA", "BERNA"]),
            zurich,
            StationDestination("FRANCOFORTE", via: ["LUGANO", "ZURIGO", "BASILEA"]),
            StationDestination("VENEZIA S. LUCIA", short: "VENEZIA S.L.", via: ["BRESCIA", "VERONA P.N.", "PADOVA"]),
        ]
    }()

    /// Night trains, north across the Alps.
    private static let euroNight: [StationDestination] = [
        StationDestination("MONACO DI BAVIERA", short: "MONACO BAV.", via: ["VERONA P.N.", "BOLZANO", "INNSBRUCK"]),
        StationDestination("VIENNA", via: ["VENEZIA MESTRE", "UDINE", "VILLACO"]),
    ]

    /// Night trains to Sicily and Apulia.
    private static let interCityNotte: [StationDestination] = [
        StationDestination("SIRACUSA", via: ["BOLOGNA C.LE", "SALERNO", "CATANIA C.LE"]),
        StationDestination("CATANIA CENTRALE", short: "CATANIA C.LE", via: ["BOLOGNA C.LE", "SALERNO", "MESSINA C.LE"]),
        StationDestination("LECCE", via: ["BOLOGNA C.LE", "ANCONA", "BARI C.LE"]),
    ]
}
