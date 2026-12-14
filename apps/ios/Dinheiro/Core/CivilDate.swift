import Foundation

/// Datas SQL DATE preservam os componentes originais, sem conversão para hora local.
enum CivilDate {
    static var saoPaulo: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return calendar
    }

    static func display(_ raw: String) -> String? {
        guard let day = civilDay(raw) else { return nil }
        return String(format: "%02d/%02d/%04d", day.day, day.month, day.year)
    }

    static func monthKey(_ raw: String) -> String? {
        if raw.wholeMatch(of: /[0-9]{4}-(?:0[1-9]|1[0-2])/) != nil, !raw.hasPrefix("0000") {
            return raw
        }
        guard let day = civilDay(raw) else { return nil }
        return String(format: "%04d-%02d", day.year, day.month)
    }

    fileprivate static func civilDay(_ raw: String) -> (year: Int, month: Int, day: Int)? {
        guard let match = raw.wholeMatch(of: /([0-9]{4})-([0-9]{2})-([0-9]{2})(?:T00:00:00\.000Z)?/),
              let year = Int(match.1), year > 0,
              let month = Int(match.2), (1...12).contains(month),
              let day = Int(match.3) else { return nil }

        let leap = year.isMultiple(of: 400) || (year.isMultiple(of: 4) && !year.isMultiple(of: 100))
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard (1...lengths[month - 1]).contains(day) else { return nil }
        return (year, month, day)
    }
}

/// Chave ordenável do dia civil, sem conversão de fuso para datas do servidor.
struct CivilDay: Sendable, Equatable, Comparable {
    let iso: String

    init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        self.init(serverDate: String(format: "%04d-%02d-%02d", year, month, day))
    }

    init?(serverDate raw: String) {
        guard CivilDate.civilDay(raw) != nil else { return nil }
        iso = String(raw.prefix(10))
    }

    init?(date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        self.init(year: year, month: month, day: day)
    }

    static func < (lhs: CivilDay, rhs: CivilDay) -> Bool { lhs.iso < rhs.iso }
}
