import Foundation

/// Cada repositório usa exclusivamente o cliente da sessão que o criou.
struct FinanceRepository: Sendable {
    private let api: API
    private let validate: @MainActor @Sendable () throws -> Void
    private let sessionActive: @MainActor @Sendable () -> Bool

    @MainActor
    init?(session: SessionStore) {
        guard let api = session.client else { return nil }
        self.api = api
        let accessID = session.accessID
        let check: @MainActor @Sendable () -> Bool = { [weak session] in
            guard let session else { return false }
            return session.accessID == accessID && session.client === api
        }
        sessionActive = check
        validate = {
            try Task.checkCancellation()
            guard check() else { throw APIError.expired }
        }
    }

    @MainActor var isSessionActive: Bool { sessionActive() }

    private func read<T: Decodable & Sendable>(_ path: String, page: Int? = nil, query: [URLQueryItem] = []) async throws -> T {
        try await validate()
        let result: T = try await api.get(path, page: page, query: query)
        try await validate()
        return result
    }

    func createCheckingAccount(name: String, currency: String, opening: Decimal) async throws {
        try await validate()
        let created = try await api.createCheckingAccount(name: name, currency: currency, opening: opening)
        try await validate()
        guard created.currency == currency, created.currentBalance.value == opening else { throw APIError.invalidResponse }
    }

    func previewImport(_ draft: BankImportDraft) async throws -> BankImportResult {
        try await validate()
        let result = try await api.bankImport(draft, batchId: nil)
        try await validate()
        return result
    }

    func confirmImport(_ draft: BankImportDraft, batchId: String) async throws -> BankImportResult {
        try await validate()
        let result = try await api.bankImport(draft, batchId: batchId)
        try await validate()
        return result
    }

    func pdfReceipt(_ draft: BankImportDraft, batchId: String) async throws -> BankImportResult {
        try await validate()
        let receipt = try await api.pdfReceipt(draft, batchId: batchId)
        try await validate()
        return receipt
    }

    func reversePDFImport(_ draft: BankImportDraft, receipt: BankImportResult) async throws -> BankImportResult {
        try await validate()
        guard receipt.confirmed, receipt.reversed != true, receipt.rows.count == draft.rows.count,
              receipt.rows.contains(where: { $0.status == "imported" }) else { throw APIError.invalidResponse }
        let result = try await api.reversePDFImport(draft, batchId: receipt.batchId)
        try await validate()
        guard result.rows == receipt.rows else { throw APIError.invalidResponse }
        return result
    }

    func pendingImport() async throws -> (draft: BankImportDraft, batchId: String)? {
        try await validate()
        let pending = await api.pendingImport
        try await validate()
        return pending
    }

    func acknowledgeImport(_ batchId: String) async {
        guard (try? await validate()) != nil else { return }
        await api.acknowledgeImport(batchId)
    }

    func importReceipt(_ batchId: String) async throws -> BankImportResult {
        guard batchId.wholeMatch(of: /[a-f0-9]{64}/) != nil else { throw APIError.invalidResponse }
        try await validate()
        let receipt = try await api.resolveImport(batchId)
        try await validate()
        return receipt
    }

    #if os(macOS)
    func receiptTestHistory() async throws -> WealthLedger {
        let ledger: WealthLedger = try await read("analytics/receipt-test-history")
        return try ledger.validated()
    }

    func pdfTestHistory() async throws -> WealthLedger {
        let ledger: WealthLedger = try await read("analytics/pdf-test-history")
        return try PDFReconciliation.validatedHistory(ledger)
    }

    func irpfTestHistory() async throws -> WealthLedger {
        let ledger: WealthLedger = try await read("analytics/irpf-test-history")
        return try PDFReconciliation.validatedHistory(ledger)
    }

    func liquidityTestPreview() async throws -> LiquiditySnapshot {
        let snapshot: LiquiditySnapshot = try await read("analytics/liquidity-test-preview")
        return try snapshot.validated()
    }
    #endif

    func wealthLedger(version: String? = nil, pairs: [WealthPair] = [], purchases: [WealthPurchase] = []) async throws -> WealthLedger {
        let ledger: WealthLedger
        if let version, !pairs.isEmpty || !purchases.isEmpty {
            try await validate()
            ledger = try await api.ledgerPreview(version: version, pairs: pairs, purchases: purchases)
            try await validate()
            guard version == ledger.version else { throw APIError.invalidResponse }
        } else {
            ledger = try await read("analytics/wealth-ledger")
        }
        return try ledger.validated()
    }

    func weeklyHistory() async throws -> WeeklyHistory {
        try await read("analytics/weekly-test-history")
    }

    func quote() async throws -> PTAX { try await read("analytics/ptax") }
    func historicalQuote(on date: Date) async throws -> PTAX? {
        let day = PTAXHistory.key(for: date)
        guard !day.isEmpty else { throw APIError.invalidResponse }
        let history: PTAXHistory = try await read("analytics/ptax/" + day)
        return try history.observation(for: date)
    }
    func dashboard() async throws -> CurrencyDashboard { try await read("analytics/currency-dashboard") }
    func cashFlow() async throws -> CurrencyFlow { try await read("analytics/currency-flow") }
    func accounts() async throws -> AccountsDTO { try await read("accounts") }
    func portfolio() async throws -> PortfolioDTO { try await read("investments") }
    func dailyReview() async throws -> ReviewDTO { try await read("advisor/daily-review") }

    func budgets() async throws -> BudgetDTO { try await read("budgets") }
    func goalReserves() async throws -> GoalReserveSnapshot {
        try await read("goals/reserve-preview")
    }
    func goals() async throws -> GoalDTO {
        try await read("goals", query: [URLQueryItem(name: "includeCompleted", value: "true")])
    }
    func dividends() async throws -> DividendDTO { try await read("dividends/summary") }
    func benchmark() async throws -> BenchmarkDTO { try await read("risk/benchmark") }
    func tax() async throws -> TaxDTO { try await read("tax/summary") }

    func statement(page: Int) async throws -> (StatementDTO, [String: String]) {
        guard page > 0 else { throw APIError.invalidResponse }
        async let transactions: StatementDTO = read("transactions", page: page)
        async let currencies = accountCurrencies()
        let result = try await (transactions, currencies)
        try await validate()
        guard result.0.pagination.page == page else { throw APIError.invalidResponse }
        return result
    }

    private func accountCurrencies() async throws -> [String: String] {
        do {
            let data = try await accounts()
            var codes = [String: String]()
            for account in data.accounts {
                guard codes[account.id] == nil else { return [:] }
                codes[account.id] = account.currency
            }
            return codes
        } catch APIError.expired {
            throw APIError.expired
        } catch {
            // Uma falha auxiliar não deve ocultar o extrato nem atribuir moeda sem prova.
            try Task.checkCancellation()
            return [:]
        }
    }
}
