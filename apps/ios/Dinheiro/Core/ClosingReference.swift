import Foundation

/// A planilha permanece local. Os nomes só identificam contas quando são únicos.
struct ClosingReference: Sendable {
    struct Row: Identifiable, Sendable {
        let id, name, currency: String
        let actual, reference, delta: Decimal
    }
    struct Total: Sendable {
        let currency: String
        let actual, reference: Decimal
        var delta: Decimal { actual - reference }

        // Teste estrito de 0,5% sem arredondar o quociente. A conciliação
        // continua exigindo igualdade em cada conta, inclusive com total zero.
        var withinThreshold: Bool {
            reference == 0 ? delta == 0 : abs(delta) * 200 < abs(reference)
        }
    }
    let rows: [Row]
    let totals: [Total]
    let matches: Bool

    enum Problem: LocalizedError {
        case format, accounts, changed
        var errorDescription: String? {
            switch self {
            case .format: "Confira o cabeçalho, a data, as quatro colunas e os centavos. Limite de 256 KiB."
            case .accounts: "Cada conta ativa precisa aparecer uma vez, com nome único, moeda e saldo na data indicada."
            case .changed: "A versão, a data ou a cobertura mudou. Feche e reabra a conciliação."
            }
        }
    }

    static func compare(text: String, original: WealthLedger, fresh: WealthLedger) throws -> Self {
        guard text.utf8.count <= 262_144 else { throw Problem.format }
        let base = try original.validated()
        let current = try fresh.validated()
        guard let date = base.asOf, date == current.asOf,
              base.version == current.version, base.coverageReady == true,
              current.coverageReady == true, base.accounts.count == current.accounts.count,
              base.accounts.allSatisfy({ $0.difference.value == 0 }) else { throw Problem.changed }

        let previous = Dictionary(uniqueKeysWithValues: base.accounts.map { ($0.id, $0) })
        var byName: [String: WealthLedger.Account] = [:]
        for account in current.accounts {
            guard let old = previous[account.id], old.name == account.name,
                  old.kind == account.kind, old.currency == account.currency,
                  old.opening.value == account.opening.value, old.closing.value == account.closing.value else { throw Problem.changed }
            guard !account.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  byName.updateValue(account, forKey: account.name) == nil else { throw Problem.accounts }
        }

        var lines = text.replacing("\r\n", with: "\n").components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        guard let header = lines.first else { throw Problem.format }
        let separator = header.contains("\t") ? "\t" : ";"
        guard header.components(separatedBy: separator) == ["data", "conta", "moeda", "saldo"]
        else { throw Problem.format }
        guard lines.count == current.accounts.count + 1 else { throw Problem.accounts }
        var amounts: [String: Money] = [:]
        var currencies: [String: String] = [:]
        for line in lines.dropFirst() {
            let fields = line.components(separatedBy: separator)
            guard fields.count == 4, fields[0] == date, let value = LedgerProof.amount(fields[3])
            else { throw Problem.format }
            guard let account = byName.removeValue(forKey: fields[1]), fields[2] == account.currency
            else { throw Problem.accounts }
            amounts[account.id] = Money(value)
            currencies[account.id] = fields[2]
        }

        let differences = try ClosingAudit.compare(current, reference: amounts, currencies: currencies,
                                                   asOf: date, version: base.version)
        let deltas = Dictionary(uniqueKeysWithValues: differences.map { ($0.id, $0.delta) })
        let rows = try current.accounts.map { account in
            guard let amount = amounts[account.id] else { throw Problem.accounts }
            return Row(id: account.id, name: account.name, currency: account.currency,
                       actual: account.closing.value, reference: amount.value, delta: deltas[account.id] ?? 0)
        }
        let totals = Dictionary(grouping: rows, by: \.currency).map { currency, items in
            Total(currency: currency, actual: items.reduce(0) { $0 + $1.actual },
                  reference: items.reduce(0) { $0 + $1.reference })
        }.sorted { $0.currency < $1.currency }
        return Self(rows: rows, totals: totals, matches: differences.isEmpty)
    }
}
