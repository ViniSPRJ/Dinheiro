import Foundation

/// Datas SQL DATE preservam os componentes originais, sem conversão para hora local.
enum CivilDate {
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

    private static func civilDay(_ raw: String) -> (year: Int, month: Int, day: Int)? {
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
