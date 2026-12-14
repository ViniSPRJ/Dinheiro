import Foundation

/// Uma taxa de referência por tela, inclusive para o histórico. Arredondar só ao exibir.
struct DisplayFX: Sendable {
    let code: String
    let rate: Decimal?

    func convert(_ amount: Decimal, from source: String) -> Decimal? {
        guard amount.isFinite, ["BRL", "USD"].contains(code), ["BRL", "USD"].contains(source) else { return nil }
        if source == code { return amount }
        guard let rate, rate.isFinite, rate > 0 else { return nil }
        let result = code == "BRL" ? amount * rate : amount / rate
        return result.isFinite ? result : nil
    }

    func formatted(_ amount: Decimal, from source: String) -> String {
        guard let value = convert(amount, from: source) else { return Money(amount).formatted(source) }
        return Money(value).formatted(code)
    }
}

struct PTAX: Decodable, Sendable {
    let date: String
    let rate: Money

    func usable(at now: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard date.count == 10, CivilDate.display(date) != nil, parts.count == 3,
              rate.value > 0, rate.value.isFinite,
              let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let age = calendar.dateComponents([.day], from: day, to: calendar.startOfDay(for: now)).day
        else { return false }
        return (0...7).contains(age)
    }
}

struct CurrencyPair: Decodable, Sendable {
    let BRL: Money
    let USD: Money

    func value(in fx: DisplayFX) -> Decimal? {
        let (local, other, source) = fx.code == "BRL" ? (BRL, USD, "USD") : (USD, BRL, "BRL")
        if other.value == 0 { return local.value }
        guard let converted = fx.convert(other.value, from: source) else { return nil }
        return local.value + converted
    }
}

struct CurrencyDashboard: Decodable, Sendable {
    let today: String
    let netWorth: CurrencyPair?
    let income: CurrencyPair?
    let expenses: CurrencyPair?
}

struct CurrencyFlow: Decodable, Sendable {
    struct Month: Decodable, Sendable {
        let month: String
        let income: CurrencyPair?
        let expenses: CurrencyPair?
    }
    let months: [Month]

    func points(in fx: DisplayFX) -> [CashFlowDTO.Point]? {
        var points = [CashFlowDTO.Point]()
        var seen = Set<String>()
        for row in months {
            guard row.month.count == 7, CivilDate.monthKey(row.month) == row.month,
                  seen.insert(row.month).inserted,
                  let income = row.income?.value(in: fx), let expenses = row.expenses?.value(in: fx)
            else { return nil }
            points.append(.init(month: row.month, income: Money(income), expenses: Money(expenses)))
        }
        return Array(points.sorted { $0.month < $1.month }.suffix(6))
    }
}

/// A previous observation is informational only. It never becomes an exact close.
struct PTAXHistory: Decodable, Sendable {
    let start: String
    let end: String
    let observations: [PTAX]
    let previous: PTAX?

    static func key(for date: Date) -> String {
        CivilDay(date: date, calendar: CivilDate.saoPaulo)?.iso ?? ""
    }

    func observation(for date: Date) throws -> PTAX? {
        let day = Self.key(for: date)
        guard start == day, end == day, day >= "1994-07-01", observations.count <= 1,
              observations.allSatisfy({ $0.date == day && $0.usable(at: date) }) else {
            throw APIError.invalidResponse
        }
        if let previous {
            guard previous.date >= "1994-07-01", previous.date < day,
                  previous.usable(at: date) else { throw APIError.invalidResponse }
        }
        return observations.first ?? previous
    }
}
