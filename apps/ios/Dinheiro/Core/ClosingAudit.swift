import Foundation

struct ClosingAudit {
    struct Difference: Equatable {
        let id, currency: String
        let delta: Decimal
    }

    static func compare(_ actual: WealthLedger, reference: [String: Money], currencies: [String: String],
                        asOf: String, version: String) throws -> [Difference] {
        let ledger = try actual.validated()
        // Informational warnings about holdings or liabilities do not invalidate account balances.
        guard ledger.coverageReady == true, !ledger.accounts.isEmpty,
              ledger.accounts.allSatisfy({ $0.difference.value == 0 }),
              let ledgerDate = ledger.asOf, validDate(ledgerDate), validDate(asOf), ledgerDate == asOf,
              !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, ledger.version == version else {
            throw APIError.invalidResponse
        }

        let accountIDs = ledger.accounts.map(\.id)
        let expectedIDs = Set(accountIDs)
        guard accountIDs.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              reference.count == accountIDs.count, currencies.count == accountIDs.count,
              Set(reference.keys) == expectedIDs, Set(currencies.keys) == expectedIDs else {
            throw APIError.invalidResponse
        }

        var differences: [Difference] = []
        for account in ledger.accounts.sorted(by: { $0.id < $1.id }) {
            guard currencies[account.id] == account.currency,
                  let expected = reference[account.id]?.value,
                  validBalance(account.closing.value), validBalance(expected) else {
                throw APIError.invalidResponse
            }
            let delta = account.closing.value - expected
            guard delta.isFinite else { throw APIError.invalidResponse }
            if delta != 0 {
                differences.append(Difference(id: account.id, currency: account.currency, delta: delta))
            }
        }
        return differences
    }

    private static func validDate(_ value: String) -> Bool {
        CivilDay(serverDate: value)?.iso == value
    }

    private static func validBalance(_ value: Decimal) -> Bool {
        let limit = Decimal(1 << 46)
        guard value.isFinite, value > -limit, value < limit else { return false }
        var input = value
        var rounded = Decimal.zero
        NSDecimalRound(&rounded, &input, 2, .plain)
        return rounded == value
    }
}
