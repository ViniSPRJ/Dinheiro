import Foundation

/// Reviewed schedule only. A gap in the time series is never proof of a holiday.
/// Keep in sync with services/ptaxCalendar.ts and the publication record.
enum PTAXCalendar {
    static let version = "BR-2026-v1"
    private static let holidays: Set<String> = [
        "01-01", "02-16", "02-17", "04-03", "04-21", "05-01", "06-04",
        "09-07", "10-12", "11-02", "11-15", "11-20", "12-25"
    ]

    static func expected(_ date: String) -> String {
        guard date.hasPrefix("2026-"), CivilDay(serverDate: date)?.iso == date else { return date }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard var day = calendar.date(from: DateComponents(year: 2026, month: parts[1], day: parts[2]))
        else { return date }
        var iso = date
        while [1, 7].contains(calendar.component(.weekday, from: day)) || holidays.contains(String(iso.suffix(5))) {
            guard let prior = calendar.date(byAdding: .day, value: -1, to: day),
                  let civil = CivilDay(date: prior, calendar: calendar) else { return date }
            day = prior
            iso = civil.iso
        }
        return iso
    }
}
