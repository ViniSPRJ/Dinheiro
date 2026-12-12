import Foundation

struct Envelope<Value: Decodable>: Decodable {
    let data: Value
}

// Prisma serializes Decimal columns as strings and analytics aggregates as numbers.
struct Money: Decodable {
    let value: Decimal

    init(from decoder: Decoder) throws {
        let field = try decoder.singleValueContainer()
        if let string = try? field.decode(String.self) {
            guard string.range(of: #"^-?[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil,
                  let amount = Decimal(string: string, locale: Locale(identifier: "en_US_POSIX")) else {
                throw DecodingError.dataCorruptedError(in: field, debugDescription: "Valor inválido")
            }
            value = amount
        } else {
            value = try field.decode(Decimal.self)
        }
    }

    func formatted(_ currency: String = "BRL") -> String {
        value.formatted(.currency(code: currency).locale(Locale(identifier: "pt_BR")))
    }
}

struct Dashboard: Decodable {
    struct Summary: Decodable {
        let netWorth, income, expenses, balance: Money
    }
    let summary: Summary
}

struct CashFlow: Decodable {
    let cashFlow: [FlowPoint]
}

struct FlowPoint: Decodable, Identifiable {
    let month: String
    let income, expenses: Double
    var id: String { month }
}

struct Accounts: Decodable {
    struct Account: Decodable, Identifiable {
        let id, name, currency: String
        let institution: String?
        let currentBalance: Money
    }
    let accounts: [Account]
}

struct Transactions: Decodable {
    struct Entry: Decodable, Identifiable {
        let id, description, date, type: String
        let amount: Money
        var day: String {
            date.prefix(10).split(separator: "-").reversed().joined(separator: "/")
        }
    }
    struct Pagination: Decodable { let page, totalPages: Int }
    let transactions: [Entry]
    let pagination: Pagination
}

struct Portfolio: Decodable {
    struct Position: Decodable, Identifiable {
        let id, name: String
        let ticker: String?
        let totalInvested: Money
    }
    let investments: [Position]
    let totalInvested: Money
}

struct Review: Decodable {
    struct Run: Decodable {
        let state: String
        let report: Report?
    }
    struct Report: Decodable {
        let asOf: String
        let valuation: Valuation
    }
    struct Valuation: Decodable {
        let status, currency: String
        let total, knownSubtotal: Money?
        let missingCount: Int?
    }
    let enabled: Bool
    let result: Run?

    var summary: String {
        guard let run = result else { return "Ainda não há revisão." }
        if run.state == "failed" { return "A revisão falhou." }
        guard let report = run.report else { return "Revisão em andamento." }
        let v = report.valuation
        let day = report.asOf.prefix(10).split(separator: "-").reversed().joined(separator: "/")
        if v.status == "complete", let total = v.total {
            return "\(day) · Total analisado de \(total.formatted(v.currency))"
        }
        if v.status == "incomplete", let subtotal = v.knownSubtotal, let count = v.missingCount {
            return "\(day) · Subtotal conhecido de \(subtotal.formatted(v.currency)). Posições sem cotação válida: \(count)."
        }
        return "Avaliação indisponível."
    }
}
