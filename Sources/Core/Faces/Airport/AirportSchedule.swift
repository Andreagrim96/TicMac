import Foundation

/// Colour of the status lamp next to a flight's remarks.
enum AirportLamp: Equatable {
    case off, green, amber, red
}

/// One row of the board, already formatted for the flaps.
struct AirportDeparture: Equatable {
    var time = ""
    var destination = ""
    var flight = ""
    var checkIn = ""
    var gate = ""
    var remark = ""
    var lamp = AirportLamp.off

    func text(for field: AirportField) -> String {
        switch field {
        case .time: return time
        case .destination: return destination
        case .flight: return flight
        case .checkIn: return checkIn
        case .gate: return gate
        case .remarks: return remark
        }
    }
}

/// The departures of a fictional airport, one of Milan's (the station board is Milano Centrale).
///
/// Flights come from a fixed grid of five-minute slots keyed by absolute time, and every slot seeds
/// its own random generator, so a flight has the same data on every launch and in every process
/// (wallpaper, screen saver, snapshots). How busy a slot is follows the local hour, as at a real
/// airport: a morning and an evening wave, few flights at night. The board lists flights in
/// scheduled order; a flight keeps its row until it departs, shows PARTITO for two minutes and then
/// leaves the board.
enum AirportSchedule {
    private static let slotLength: TimeInterval = 5 * 60
    private static let departedListing: TimeInterval = 2 * 60
    private static let longestDelay: TimeInterval = 40 * 60
    /// Boarding opens half an hour (six slots) before departure.
    private static let boardingSlots = 6

    /// The `count` flights on the board at `date`, top to bottom.
    static func departures(at date: Date, count: Int, use24Hour: Bool) -> [AirportDeparture] {
        guard count > 0 else { return [] }
        let calendar = Calendar.current
        var rows: [AirportDeparture] = []
        rows.reserveCapacity(count)
        var listed = Set<String>()
        // Start early enough to catch a flight delayed by the longest delay that is still listed.
        var slot = Int(((date.timeIntervalSince1970 - longestDelay - departedListing) / slotLength).rounded(.down))
        let lastSlot = slot + 1_000
        while rows.count < count, slot < lastSlot {
            for flight in flights(inSlot: slot, calendar: calendar) where flight.listedUntil > date {
                // A tall board, or a night one, can reach the next flight to a city already listed:
                // that one waits for its row until the first has left.
                guard listed.insert(flight.destination).inserted else { continue }
                rows.append(row(for: flight, at: date, use24Hour: use24Hour))
            }
            slot += 1
        }
        while rows.count < count { rows.append(AirportDeparture()) }
        return Array(rows.prefix(count))
    }

    // MARK: - Flights

    private struct Flight {
        let scheduled: Date
        let destination: String
        let number: String
        let checkIn: String
        var gate: Gate
        let delay: TimeInterval
        let isCancelled: Bool

        var departure: Date { scheduled.addingTimeInterval(delay) }

        var listedUntil: Date {
            (isCancelled ? scheduled : departure).addingTimeInterval(AirportSchedule.departedListing)
        }
    }

    /// A gate: a pier letter and a number.
    private struct Gate: Hashable {
        let pier: Int
        let number: Int

        var text: String { "\(AirportSchedule.gateLetters[pier])\(number)" }

        /// The next gate of the same pier.
        var next: Gate { Gate(pier: pier, number: number % AirportSchedule.gatesPerPier + 1) }
    }

    /// The flights of one slot. A gate boards one flight at a time: a gate drawn by one of the slots
    /// still boarding, or taken by an earlier flight of this slot, moves on to the next number.
    /// Comparing with the earlier slots' gates as drawn keeps every slot independent of how those
    /// slots moved theirs, at the price of a rare clash with a gate one of them moved to.
    private static func flights(inSlot slot: Int, calendar: Calendar) -> [Flight] {
        var taken = Set(((slot - boardingSlots)..<slot).flatMap {
            drawnFlights(inSlot: $0, calendar: calendar).map(\.gate)
        })
        return drawnFlights(inSlot: slot, calendar: calendar).map { drawn in
            var flight = drawn
            // At most 14 gates are taken, out of 28 on each pier.
            while taken.contains(flight.gate) { flight.gate = flight.gate.next }
            taken.formUnion([drawn.gate, flight.gate])
            return flight
        }
    }

    /// The flights of one slot as drawn: none, one or two, all leaving at the slot's time. The
    /// traffic follows the slot's own local hour, so a slot keeps its flights when the clocks change.
    private static func drawnFlights(inSlot slot: Int, calendar: Calendar) -> [Flight] {
        var random = SeededRandom(seed: slot &* 0x5851_F42D &+ 0x4149_5250)
        let scheduled = Date(timeIntervalSince1970: Double(slot) * slotLength)
        let hour = calendar.component(.hour, from: scheduled)
        let count = random.chance(traffic[hour]) ? (random.chance(0.04) ? 2 : 1) : 0
        return (0..<count).map { order in
            let number = random.chance(0.35) ? 100 + random.int(900) : 1000 + random.int(9000)
            let firstDesk = 101 + 2 * random.int(60)
            let status = random.int(100)
            return Flight(
                scheduled: scheduled,
                destination: destination(sequence: 2 * slot + order),
                number: "\(random.pick(airlinePrefixes)) \(number)",
                checkIn: String(format: "%03d-%03d", firstDesk, firstDesk + 3 + 2 * random.int(4)),
                gate: Gate(pier: random.int(gateLetters.count), number: 1 + random.int(gatesPerPier)),
                delay: (1..<6).contains(status) ? Double(10 + 5 * random.int(7)) * 60 : 0,
                isCancelled: status < 1
            )
        }
    }

    /// Chance that a slot has a flight, by local hour.
    private static let traffic: [Double] = [
        0.20, 0.06, 0.02, 0.02, 0.06, 0.35, 0.65, 0.70, 0.65, 0.55, 0.50, 0.50,
        0.50, 0.50, 0.45, 0.50, 0.55, 0.60, 0.60, 0.55, 0.50, 0.45, 0.40, 0.30,
    ]

    /// Destinations walk a shuffle of half the city list per cycle, alternating halves, so two
    /// flights to the same city are always more than a whole cycle (about three hours) apart.
    private static func destination(sequence: Int) -> String {
        let length = destinations.count / 2
        let cycle = Int((Double(sequence) / Double(length)).rounded(.down))
        let position = sequence - cycle * length
        let half = cycle & 1
        var random = SeededRandom(seed: cycle &* 0x2545_F491 &+ 0x4445_5354)
        // Hand-written Fisher–Yates: the standard library's shuffle algorithm may change between OS
        // releases, and the board must stay the same everywhere.
        var order = Array(0..<length)
        for index in stride(from: length - 1, to: 0, by: -1) {
            order.swapAt(index, random.int(index + 1))
        }
        return destinations[2 * order[position] + half]
    }

    // MARK: - Formatting

    private static func row(for flight: Flight, at date: Date, use24Hour: Bool) -> AirportDeparture {
        let status = status(of: flight, at: date, use24Hour: use24Hour)
        return AirportDeparture(
            time: timeText(flight.scheduled, use24Hour: use24Hour),
            destination: flight.destination,
            flight: flight.number,
            checkIn: flight.checkIn,
            gate: flight.gate.text,
            remark: status.remark,
            lamp: status.lamp
        )
    }

    private static func status(of flight: Flight, at date: Date, use24Hour: Bool) -> (remark: String, lamp: AirportLamp) {
        if flight.isCancelled { return ("CANCELLATO", .red) }
        let minutesLeft = flight.departure.timeIntervalSince(date) / 60
        // A delayed flight's row keeps its scheduled time, so its remark carries the real one: the
        // new time while it waits, then the time it actually left.
        let actual = timeText(flight.departure, use24Hour: use24Hour)
        if minutesLeft <= 0 { return (flight.delay > 0 ? "PART " + actual : "PARTITO", .off) }
        if flight.delay > 0 { return ("RIT " + actual, .red) }
        if minutesLeft <= 10 { return ("CHIUSO", .red) }
        if minutesLeft <= 30 { return ("IMBARCO", .amber) }
        return ("IN ORARIO", .green)
    }

    /// "09:40", also in 12 h mode ("07:40"): every unit of a time field shows a digit, as on the clock.
    private static func timeText(_ date: Date, use24Hour: Bool) -> String {
        let reading = ClockReading(date: date, use24Hour: use24Hour)
        return String(format: "%02d:%@", reading.displayHour, reading.minuteText)
    }

    // MARK: - Data

    /// Fictional airline prefixes (kept clear of well-known carriers).
    private static let airlinePrefixes = ["ZQ", "XV", "JZ", "QO", "YZ", "VQ", "TZ", "XN", "ZV", "XO", "YQ", "TQ", "QJ", "ZX"]

    private static let gateLetters = ["A", "B", "C", "D", "E"]
    private static let gatesPerPier = 28

    /// Italian city names, uppercase and without accents (the drum has none), at most 11 letters.
    /// Even and odd positions form the two halves that `destination(sequence:)` alternates.
    /// The airport is one of Milan's: Milan and Bergamo are not listed, nor the Italian cities no
    /// Milan airport flies to.
    private static let destinations = [
        "PARIGI", "LONDRA", "NEW YORK", "BARCELLONA", "TOKYO", "DUBAI", "LISBONA", "ATENE",
        "REYKJAVIK", "CATANIA", "OLBIA", "MADRID", "BERLINO", "VIENNA", "ZURIGO", "GINEVRA",
        "BRUXELLES", "AMSTERDAM", "COPENAGHEN", "STOCCOLMA", "OSLO", "HELSINKI", "DUBLINO", "EDIMBURGO",
        "MONACO", "FRANCOFORTE", "PRAGA", "VARSAVIA", "BUDAPEST", "ISTANBUL", "IL CAIRO", "TEL AVIV",
        "MARRAKECH", "TUNISI", "MALTA", "NAPOLI", "PALERMO", "BARI", "CAGLIARI", "BRINDISI",
        "LAMEZIA", "TRIESTE", "TOLOSA", "BORDEAUX", "NANTES", "MINORCA", "KOS", "MARSA ALAM",
        "TBILISI", "ROMA", "NIZZA", "LIONE", "MARSIGLIA", "SIVIGLIA", "VALENCIA", "PALMA",
        "IBIZA", "MALAGA", "PORTO", "SPALATO", "DUBROVNIK", "MYKONOS", "SANTORINI", "CORFU",
        "TENERIFE", "LANZAROTE", "BOSTON", "CHICAGO", "MIAMI", "TORONTO", "MONTREAL", "LOS ANGELES",
        "SAN PAOLO", "PECHINO", "SHANGHAI", "HONG KONG", "SINGAPORE", "BANGKOK", "SEUL", "NUOVA DELHI",
        "DOHA", "ABU DHABI", "SOFIA", "BUCAREST", "BELGRADO", "TIRANA", "LUSSEMBURGO", "BASILEA",
        "MANCHESTER", "LAMPEDUSA", "PANTELLERIA", "SALONICCO", "CRACOVIA", "ALGHERO", "BERGEN", "SALISBURGO",
        "RODI", "AMBURGO", "TRAPANI", "PESCARA", "BIRMINGHAM", "LIVERPOOL", "GLASGOW", "ROTTERDAM",
        "DUSSELDORF", "COLONIA", "STOCCARDA", "NORIMBERGA", "LIPSIA", "HANNOVER", "INNSBRUCK", "GRAZ",
        "LUBIANA", "ZAGABRIA", "SARAJEVO", "SKOPJE", "BRATISLAVA", "VILNIUS", "RIGA", "TALLINN",
        "LARNACA", "HERAKLION", "CEFALONIA", "ZANTE", "BODRUM", "ANTALYA", "SMIRNE", "HURGHADA",
        "CASABLANCA", "AGADIR", "DJERBA", "AMMAN", "MASCATE", "COLOMBO", "ZANZIBAR", "NAIROBI",
        "OSAKA", "TAIPEI", "SYDNEY", "VANCOUVER", "WASHINGTON", "ATLANTA", "HOUSTON", "L'AVANA",
        "CANCUN", "BOGOTA", "LIMA", "PUNTA CANA",
    ]
}
