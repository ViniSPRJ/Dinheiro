import Foundation

enum GoalSchedule {
    static func dates(asOf: String, deadline: String, day: Int, paid: Set<String>) -> [String]? {
        guard (1...31).contains(day),
              let start = components(asOf), let end = components(deadline),
              paid.allSatisfy({ components($0) != nil })
        else { return nil }

        guard deadline > asOf else { return [] }
        let monthDistance = (end.year - start.year) * 12 + end.month - start.month
        guard monthDistance <= 600 else { return nil }

        var result: [String] = []
        for offset in 0...monthDistance {
            let absoluteMonth = start.year * 12 + (start.month - 1) + offset
            let year = absoluteMonth / 12
            let month = absoluteMonth % 12 + 1
            let due = min(day, daysInMonth(year: year, month: month))
            guard let scheduled = CivilDay(year: year, month: month, day: due)?.iso else { return nil }
            if scheduled > asOf && scheduled <= deadline && !paid.contains(scheduled) {
                result.append(scheduled)
            }
        }
        return result
    }

    private static func components(_ value: String) -> (year: Int, month: Int, day: Int)? {
        guard value.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil,
              let civil = CivilDay(serverDate: value), civil.iso == value else { return nil }
        let fields = value.split(separator: "-").compactMap { Int($0) }
        guard fields.count == 3 else { return nil }
        return (fields[0], fields[1], fields[2])
    }

    private static func daysInMonth(year: Int, month: Int) -> Int {
        if month == 2 {
            return year.isMultiple(of: 400) || (year.isMultiple(of: 4) && !year.isMultiple(of: 100)) ? 29 : 28
        }
        return [4, 6, 9, 11].contains(month) ? 30 : 31
    }
}
