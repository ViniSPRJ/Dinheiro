import Foundation

/// Reviewed schedule only. A gap in the time series is never proof of a holiday.
/// Keep in sync with services/ptaxCalendar.ts and the publication record.
enum PTAXCalendar {
    static func version(for date: String) -> String? {
        guard date >= "1994-07-01", date <= "2027-12-31", CivilDay(serverDate: date)?.iso == date else { return nil }
        if date.hasPrefix("2027-") { return "BR-2027-v1" }
        return date.hasPrefix("2026-") ? "BR-2026-v1" : "BR-1994-2025-v1"
    }

    // Reviewed archive of weekdays without publication. See registros/fechamentos.md.
    private static let archive: Set<String> = {
        let lines = """
        1994 09-07 10-03 10-12 11-02 11-15
        1995 02-27 02-28 04-13 04-14 04-21 05-01 06-15 09-07 10-12 11-02 11-15 12-25
        1996 01-01 02-19 02-20 04-04 04-05 05-01 06-06 10-03 11-15 12-25
        1997 01-01 02-10 02-11 03-27 03-28 04-21 05-01 05-29 12-25
        1998 01-01 02-23 02-24 04-09 04-10 04-21 05-01 06-11 09-07 10-12 11-02 12-25
        1999 01-01 02-15 02-16 04-01 04-02 04-21 06-03 09-07 10-12 11-02 11-15
        2000 03-06 03-07 04-21 05-01 06-22 09-07 10-12 11-02 11-15 12-25
        2001 01-01 02-26 02-27 04-13 05-01 06-14 09-07 10-12 11-02 11-15 12-25
        2002 01-01 02-11 02-12 03-29 05-01 05-30 11-15 12-25
        2003 01-01 03-03 03-04 04-18 04-21 05-01 06-19 12-25
        2004 01-01 02-23 02-24 04-09 04-21 06-10 09-07 10-12 11-02 11-15
        2005 02-07 02-08 03-25 04-21 05-26 09-07 10-12 11-02 11-15
        2006 02-27 02-28 04-14 04-21 05-01 06-15 09-07 10-12 11-02 11-15 12-25
        2007 01-01 02-19 02-20 04-06 05-01 06-07 09-07 10-12 11-02 11-15 12-25
        2008 01-01 02-04 02-05 03-21 04-21 05-01 05-22 12-25
        2009 01-01 02-23 02-24 04-10 04-21 05-01 06-11 09-07 10-12 11-02 12-25
        2010 01-01 02-15 02-16 04-02 04-21 06-03 09-07 10-12 11-02 11-15
        2011 03-07 03-08 04-21 04-22 06-23 09-07 10-12 11-02 11-15
        2012 02-20 02-21 04-06 05-01 06-07 09-07 10-12 11-02 11-15 12-25
        2013 01-01 02-11 02-12 03-29 05-01 05-30 11-15 12-25
        2014 01-01 03-03 03-04 04-18 04-21 05-01 06-19 12-25
        2015 01-01 02-16 02-17 04-03 04-21 05-01 06-04 09-07 10-12 11-02 12-25
        2016 01-01 02-08 02-09 03-25 04-21 05-26 09-07 10-12 11-02 11-15
        2017 02-27 02-28 04-14 04-21 05-01 06-15 09-07 10-12 11-02 11-15 12-25
        2018 01-01 02-12 02-13 03-30 05-01 05-31 09-07 10-12 11-02 11-15 12-25
        2019 01-01 03-04 03-05 04-19 05-01 06-20 11-15 12-25
        2020 01-01 02-24 02-25 04-10 04-21 05-01 06-11 09-07 10-12 11-02 12-25
        2021 01-01 02-15 02-16 04-02 04-21 06-03 09-07 10-12 11-02 11-15
        2022 02-28 03-01 04-15 04-21 06-16 09-07 10-12 11-02 11-15
        2023 02-20 02-21 04-07 04-21 05-01 06-08 09-07 10-12 11-02 11-15 12-25
        2024 01-01 02-12 02-13 03-29 05-01 05-30 11-15 11-20 12-25
        2025 01-01 03-03 03-04 04-18 04-21 05-01 06-19 11-20 12-25
        """
        var days = Set<String>()
        for line in lines.split(separator: "\n") {
            let fields = line.split(separator: " ")
            for day in fields.dropFirst() { days.insert("\(fields[0])-\(day)") }
        }
        return days
    }()

    private static let holidays2026: Set<String> = [
        "01-01", "02-16", "02-17", "04-03", "04-21", "05-01", "06-04",
        "09-07", "10-12", "11-02", "11-15", "11-20", "12-25"
    ]

    private static let holidays2027: Set<String> = [
        "01-01", "02-08", "02-09", "03-26", "04-21", "05-01", "05-27",
        "09-07", "10-12", "11-02", "11-15", "11-20", "12-25"
    ]

    private static func closed(_ iso: String) -> Bool {
        if iso.hasPrefix("2027-") { return holidays2027.contains(String(iso.suffix(5))) }
        if iso.hasPrefix("2026-") { return holidays2026.contains(String(iso.suffix(5))) }
        return archive.contains(iso)
    }

    static func expected(_ date: String) -> String {
        guard version(for: date) != nil else { return date }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard var day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return date }
        var iso = date
        while [1, 7].contains(calendar.component(.weekday, from: day)) || closed(iso) {
            guard let prior = calendar.date(byAdding: .day, value: -1, to: day),
                  let civil = CivilDay(date: prior, calendar: calendar) else { return date }
            day = prior
            iso = civil.iso
        }
        return iso
    }
}
