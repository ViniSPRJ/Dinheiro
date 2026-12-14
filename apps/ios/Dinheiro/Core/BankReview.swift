import Foundation

/// Os saldos do extrato incluem até movimentos que já constam na referência.
struct BankReview {
    let statement: StatementCSV.Report
    let additions: StatementCSV.Report
    let currency: String?
    let comparing: Bool

    enum Problem: LocalizedError {
        case reference
        var errorDescription: String? {
            "Confirme a mesma origem e use uma referência válida da mesma conta."
        }
    }

    init(_ text: String, accounts: [String: String], reference: String? = nil, sameSourceConfirmed: Bool = false) throws {
        let full = try StatementCSV.preview(text, accounts: accounts)
        statement = full
        currency = Self.currency(of: full)
        comparing = reference != nil
        if let reference {
            guard sameSourceConfirmed else { throw Problem.reference }
            let prior = try StatementCSV.preview(reference, accounts: accounts)
            guard let currency, Self.currency(of: prior) == currency,
                  let first = prior.rows.first, let current = full.rows.first,
                  first.original.components(separatedBy: ";")[1] == current.original.components(separatedBy: ";")[1]
            else { throw Problem.reference }
            additions = try StatementCSV.preview(text, accounts: accounts, existing: reference)
        } else {
            additions = full
        }
    }

    private static func currency(of report: StatementCSV.Report) -> String? {
        guard report.rows.allSatisfy({ $0.status == .accepted }),
              Set(report.rows.map { $0.original.components(separatedBy: ";")[1] }).count == 1 else { return nil }
        let currencies = Set(report.credits.keys).union(report.debits.keys)
        return currencies.count == 1 ? currencies.first : nil
    }

    func balance(opening: String, closing: String) -> BankBalance? {
        guard let currency else { return nil }
        return BankBalance.check(opening: opening, closing: closing, report: statement, currency: currency)
    }
}
