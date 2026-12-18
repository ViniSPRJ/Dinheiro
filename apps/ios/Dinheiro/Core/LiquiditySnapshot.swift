import Foundation

extension Money: Equatable {
    static func == (lhs: Money, rhs: Money) -> Bool { lhs.value == rhs.value }
}

extension ReserveCoverage: Equatable {
    static func == (lhs: ReserveCoverage, rhs: ReserveCoverage) -> Bool {
        lhs.months == rhs.months && lhs.target == rhs.target && lhs.gap == rhs.gap && lhs.progress == rhs.progress
    }
}

/// Espelho somente leitura de `GET /api/analytics/liquidity-test-preview`.
struct LiquiditySnapshot: Decodable, Equatable, Sendable {
    enum EntryKind: String, Codable, CaseIterable, Hashable, Sendable {
        case essential = "essential"
        case nonEssential = "non_essential"
        case internalTransfer = "internal_transfer"

        var label: String {
            switch self {
            case .essential: return "Essencial"
            case .nonEssential: return "Não essencial"
            case .internalTransfer: return "Transferência interna"
            }
        }
    }

    struct LiquidAccount: Decodable, Identifiable, Equatable, Sendable {
        let id, name, kind, currency: String
        let balance: Money
    }

    struct Commitment: Decodable, Identifiable, Equatable, Sendable {
        let id, name, accountId, currency: String
        let amount: Money
    }

    struct ExpenseEntry: Decodable, Identifiable, Equatable, Sendable {
        let id, date, description, currency: String
        let amount: Money
        let kind: EntryKind
    }

    struct MonthBucket: Decodable, Identifiable, Equatable, Sendable {
        let month: String
        let complete: Bool
        let entries: [ExpenseEntry]
        var id: String { month }
    }

    struct PTAXObservation: Decodable, Equatable, Sendable {
        let date, version: String
        let rate: Money
    }

    let version, asOf, currency: String
    let coverageReady: Bool
    let issues: [String]
    let liquidAccounts: [LiquidAccount]
    let commitments: [Commitment]
    let months: [MonthBucket]
    let ptax: PTAXObservation?

    /// Centavos exatos (no máximo duas casas) ou `nil` se não couber em Int64.
    static func exactCents(_ value: Decimal) -> Int64? {
        guard value.isFinite, value > -10_000_000_000_000, value < 10_000_000_000_000 else { return nil }
        var input = value * 100, rounded = Decimal.zero
        NSDecimalRound(&rounded, &input, 0, .plain)
        guard rounded == input else { return nil }
        let number = NSDecimalNumber(decimal: rounded)
        guard number.compare(NSDecimalNumber(value: Int64.max)) == .orderedAscending,
              number.compare(NSDecimalNumber(value: Int64.min)) == .orderedDescending else { return nil }
        return number.int64Value
    }

    private static func opaque(_ key: String) -> Bool {
        key.wholeMatch(of: /[A-Za-z0-9_@.:\-]{1,128}/) != nil
    }

    private static func filled(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func isMonthEnded(_ month: String, on asOf: String) -> Bool {
        let asOfMonth = String(asOf.prefix(7))
        if month < asOfMonth { return true }
        guard month == asOfMonth,
              let year = Int(month.prefix(4)),
              let mon = Int(month.suffix(2)), (1...12).contains(mon) else { return false }
        let leap = year.isMultiple(of: 400) || (year.isMultiple(of: 4) && !year.isMultiple(of: 100))
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return asOf == String(format: "%@-%02d", month, lengths[mon - 1])
    }

    func validated() throws -> Self {
        let invalid = APIError.invalidResponse
        guard version.wholeMatch(of: /[0-9a-f]{64}/) != nil,
              CivilDay(serverDate: asOf)?.iso == asOf, asOf >= "1994-07-01",
              ["BRL", "USD"].contains(currency),
              issues.count <= 50, issues.allSatisfy(Self.filled) else { throw invalid }

        // Contas líquidas.
        guard (1...100).contains(liquidAccounts.count),
              Set(liquidAccounts.map(\.id)).count == liquidAccounts.count else { throw invalid }
        var balances: [String: Int64] = [:]
        for account in liquidAccounts {
            guard Self.opaque(account.id), Self.filled(account.name),
                  ["CHECKING", "SAVINGS", "CASH"].contains(account.kind),
                  account.currency == currency,
                  account.balance.value >= 0,
                  let cents = Self.exactCents(account.balance.value) else { throw invalid }
            balances[account.id] = cents
        }

        // Compromissos: nunca acima do saldo da própria conta.
        guard commitments.count <= 100,
              Set(commitments.map(\.id)).count == commitments.count else { throw invalid }
        var committed: [String: Int64] = [:]
        for commitment in commitments {
            guard Self.opaque(commitment.id), Self.filled(commitment.name),
                  commitment.currency == currency,
                  commitment.amount.value >= 0,
                  let cents = Self.exactCents(commitment.amount.value),
                  let balance = balances[commitment.accountId] else { throw invalid }
            let (sum, overflow) = (committed[commitment.accountId] ?? 0).addingReportingOverflow(cents)
            guard !overflow, sum <= balance else { throw invalid }
            committed[commitment.accountId] = sum
        }

        // Meses e despesas.
        guard (1...12).contains(months.count),
              Set(months.map(\.month)).count == months.count else { throw invalid }
        var entryIDs = Set<String>()
        for bucket in months {
            guard CivilDate.monthKey(bucket.month) == bucket.month,
                  bucket.month >= "1994-07", bucket.month <= String(asOf.prefix(7)),
                  (!bucket.complete || Self.isMonthEnded(bucket.month, on: asOf)),
                  bucket.entries.count <= 500 else { throw invalid }
            for entry in bucket.entries {
                guard Self.opaque(entry.id), entryIDs.insert(entry.id).inserted,
                      Self.filled(entry.description), entry.currency == currency,
                      CivilDay(serverDate: entry.date)?.iso == entry.date,
                      entry.date.hasPrefix(bucket.month + "-"), entry.date <= asOf,
                      entry.amount.value > 0,
                      Self.exactCents(entry.amount.value) != nil else { throw invalid }
            }
        }

        if let ptax {
            var rate = ptax.rate.value, rounded = Decimal.zero
            guard CivilDay(serverDate: ptax.date)?.iso == ptax.date, ptax.date >= "1994-07-01",
                  Self.opaque(ptax.version),
                  rate.isFinite, rate > 0, rate < 1_000_000 else { throw invalid }
            NSDecimalRound(&rounded, &rate, 8, .plain)
            guard rounded == rate else { throw invalid }
        }
        return self
    }
}

/// Revisão descartável em memória sobre um snapshot já validado.
struct LiquidityReview: Equatable, Sendable {
    enum Problem: Error, Equatable, Sendable { case unknownEntry, invalidGoalMonths, overflow }

    struct MonthSummary: Identifiable, Equatable, Sendable {
        let month: String
        let complete: Bool
        let essentialCents: Int64
        let nonEssentialCents: Int64
        let internalTransferCents: Int64
        var id: String { month }
    }

    struct Result: Equatable, Sendable {
        let currency: String
        let liquidCents: Int64
        let committedCents: Int64
        let availableCents: Int64
        let monthSummaries: [MonthSummary]
        let completeMonthCount: Int
        let totalEssentialCents: Int64
        let monthlyBudgetCents: Int64?
        let coverage: ReserveCoverage?
        let blockingReasons: [String]
    }

    let snapshot: LiquiditySnapshot
    var goalMonths: Int
    private var overrides: [String: LiquiditySnapshot.EntryKind] = [:]
    var hasOverrides: Bool { !overrides.isEmpty }

    init(snapshot: LiquiditySnapshot, goalMonths: Int = 6) throws {
        self.snapshot = try snapshot.validated()
        guard (1...24).contains(goalMonths) else { throw Problem.invalidGoalMonths }
        self.goalMonths = goalMonths
    }

    func effectiveKind(for entry: LiquiditySnapshot.ExpenseEntry) -> LiquiditySnapshot.EntryKind {
        overrides[entry.id] ?? entry.kind
    }

    mutating func reclassify(entryID: String, to kind: LiquiditySnapshot.EntryKind) throws {
        guard let entry = snapshot.months.lazy.flatMap(\.entries).first(where: { $0.id == entryID }) else {
            throw Problem.unknownEntry
        }
        if entry.kind == kind { overrides[entryID] = nil } else { overrides[entryID] = kind }
    }

    mutating func resetClassifications() { overrides = [:] }

    private static func add(_ lhs: Int64, _ rhs: Int64) throws -> Int64 {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        if overflow { throw Problem.overflow }
        return sum
    }

    private static func cents(_ money: Money) throws -> Int64 {
        guard let value = LiquiditySnapshot.exactCents(money.value) else { throw Problem.overflow }
        return value
    }

    func evaluate() throws -> Result {
        guard (1...24).contains(goalMonths) else { throw Problem.invalidGoalMonths }

        var liquid: Int64 = 0, committed: Int64 = 0
        for account in snapshot.liquidAccounts { liquid = try Self.add(liquid, Self.cents(account.balance)) }
        for item in snapshot.commitments { committed = try Self.add(committed, Self.cents(item.amount)) }
        let (available, subOverflow) = liquid.subtractingReportingOverflow(committed)
        guard !subOverflow, available >= 0 else { throw Problem.overflow }

        var summaries: [MonthSummary] = []
        var totalEssential: Int64 = 0
        for bucket in snapshot.months {
            var essential: Int64 = 0, nonEssential: Int64 = 0, transfer: Int64 = 0
            for entry in bucket.entries {
                let cents = try Self.cents(entry.amount)
                switch effectiveKind(for: entry) {
                case .essential: essential = try Self.add(essential, cents)
                case .nonEssential: nonEssential = try Self.add(nonEssential, cents)
                case .internalTransfer: transfer = try Self.add(transfer, cents)
                }
            }
            totalEssential = try Self.add(totalEssential, essential)
            summaries.append(MonthSummary(month: bucket.month, complete: bucket.complete,
                essentialCents: essential, nonEssentialCents: nonEssential, internalTransferCents: transfer))
        }

        var reasons: [String] = []
        if !snapshot.coverageReady { reasons.append("Cobertura das fontes incompleta.") }
        reasons.append(contentsOf: snapshot.issues)
        for bucket in snapshot.months where !bucket.complete {
            reasons.append("Histórico incompleto em \(bucket.month).")
        }
        let allComplete = snapshot.months.allSatisfy(\.complete)
        var monthlyBudget: Int64?
        if allComplete {
            if totalEssential == 0 {
                reasons.append("Média de despesas essenciais igual a zero.")
            } else {
                let count = Int64(snapshot.months.count)
                let q = totalEssential / count
                let r = totalEssential % count
                monthlyBudget = r == 0 ? q : q + 1
            }
        }

        var coverage: ReserveCoverage?
        if reasons.isEmpty, let monthly = monthlyBudget {
            guard let calculated = ReserveCoverage.calculate(
                available: Decimal(available) / 100,
                monthly: Decimal(monthly) / 100,
                goalMonths: goalMonths,
                complete: true
            ) else { throw Problem.overflow }
            coverage = calculated
        }

        return Result(currency: snapshot.currency, liquidCents: liquid, committedCents: committed,
            availableCents: available, monthSummaries: summaries,
            completeMonthCount: snapshot.months.filter(\.complete).count,
            totalEssentialCents: totalEssential, monthlyBudgetCents: monthlyBudget,
            coverage: coverage, blockingReasons: reasons)
    }

    /// Conversão somente para exibição. Câmbio ausente devolve `nil`.
    func convert(_ amount: Decimal, to displayCurrency: String) -> Decimal? {
        guard amount.isFinite, ["BRL", "USD"].contains(displayCurrency) else { return nil }
        if displayCurrency == snapshot.currency { return amount }
        guard let ptax = snapshot.ptax, ptax.date == snapshot.asOf, ptax.rate.value > 0 else { return nil }
        var raw: Decimal
        if snapshot.currency == "BRL", displayCurrency == "USD" {
            raw = amount / ptax.rate.value
        } else if snapshot.currency == "USD", displayCurrency == "BRL" {
            raw = amount * ptax.rate.value
        } else { return nil }
        guard raw.isFinite else { return nil }
        var rounded = Decimal.zero
        NSDecimalRound(&rounded, &raw, 2, .plain)
        return rounded.isFinite ? rounded : nil
    }
}
