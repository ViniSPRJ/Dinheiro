import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private struct Spec {
    let group: String, code: String, description: String, previous: String, base: String, page: Int
}

private let defaultAssets: [Spec] = [
    Spec(group: "06", code: "01", description: "Conta Principal", previous: "R$ 900,00", base: "R$ 1.000,00", page: 1),
    Spec(group: "07", code: "01", description: "Fundo Horizonte", previous: "R$ 2.000,00", base: "R$ 2.500,00", page: 2),
    Spec(group: "04", code: "02", description: "CDB Aurora", previous: "R$ 400,00", base: "R$ 500,00", page: 3),
    Spec(group: "02", code: "99", description: "Bicicleta Aurora", previous: "R$ 0,00", base: "R$ 1.200,00", page: 4)
]
private let defaultDebts: [Spec] = [
    Spec(group: "11", code: "01", description: "Empréstimo Solar", previous: "R$ 800,00", base: "R$ 500,00", page: 5)
]

private func declarationText(
    exercise: Int = 2026, cpf: String = "***.***.***-42",
    assets: [Spec] = defaultAssets, debts: [Spec] = defaultDebts
) -> String {
    let year = exercise - 1
    func block(_ spec: Spec) -> String {
        """
        Grupo: \(spec.group)
        Código: \(spec.code)
        Discriminação: \(spec.description)
        Situação em 31/12/\(year - 1): \(spec.previous)
        Situação em 31/12/\(year): \(spec.base)
        Página: \(spec.page)
        """
    }
    var lines = ["Exercício: \(exercise)", "Ano-calendário: \(year)", "Data-base: 31/12/\(year)",
                 "CPF do titular: \(cpf)", "BENS E DIREITOS"]
    lines += assets.map(block)
    lines.append("DÍVIDAS E ÔNUS REAIS")
    lines += debts.map(block)
    return lines.joined(separator: "\n")
}

private func declaration(
    exercise: Int = 2026, cpf: String = "***.***.***-42",
    assets: [Spec] = defaultAssets, debts: [Spec] = defaultDebts
) throws -> IRPFDeclaration {
    try IRPFDeclaration(text: declarationText(exercise: exercise, cpf: cpf, assets: assets, debts: debts),
                        pageCount: 5, requiredExercise: exercise)
}

private let ledgerAsOf = "2026-12-17"
private let versionA = String(repeating: "a", count: 64)
private let versionB = String(repeating: "b", count: 64)

private func ledger(
    version: String = versionA, asOf: String? = ledgerAsOf, coverageReady: Bool? = true,
    issues: [String] = [], brlClosing: Decimal = 1_000, difference: Decimal = 0, withUSD: Bool = true,
    holdings: [WealthLedger.Holding]? = nil,
    positions: [String]? = nil,
    investment: Bool = false, usdInvestment: Bool = false, unsplitDebt: Decimal = 0,
    usdDifference: Decimal = 0, usdPurchase: Bool = false
) throws -> WealthLedger {
    let expected = brlClosing - difference
    var accounts = [WealthLedger.Account(
        id: "acc-brl", name: "Conta Principal", kind: "CHECKING", currency: "BRL",
        opening: Money(expected), closing: Money(brlClosing), expected: Money(expected), difference: Money(difference))]
    var totals = [WealthLedger.Total(
        currency: "BRL", opening: Money(expected), closing: Money(brlClosing),
        income: Money(0), expense: Money(0), internalTransfers: Money(0), cardPayments: Money(0),
        pendingCredits: Money(0), pendingDebits: Money(0), unsplitDebt: Money(unsplitDebt),
        purchases: Money(0), principal: Money(0), interest: Money(0), difference: Money(difference))]
    if withUSD {
        accounts.append(WealthLedger.Account(
            id: "acc-usd", name: "Conta Dólar", kind: usdInvestment ? "INVESTMENT" : "CHECKING", currency: "USD",
            opening: Money(50 - usdDifference), closing: Money(50), expected: Money(50 - usdDifference),
            difference: Money(usdDifference)))
        totals.append(WealthLedger.Total(
            currency: "USD", opening: Money(50 - usdDifference), closing: Money(50),
            income: Money(0), expense: Money(0), internalTransfers: Money(0), cardPayments: Money(0),
            pendingCredits: Money(0), pendingDebits: Money(0), unsplitDebt: Money(0), purchases: Money(0),
            principal: Money(0), interest: Money(0), difference: Money(usdDifference)))
    }
    if investment {
        accounts.append(WealthLedger.Account(
            id: "corretora-1", name: "Corretora", kind: "INVESTMENT", currency: "BRL",
            opening: Money(0), closing: Money(0), expected: Money(0), difference: Money(0)))
    }
    var purchases = [WealthLedger.Position(
        id: "buy-cdb", name: "CDB Aurora", date: "2026-12-01", currency: "BRL",
        accountId: "acc-brl", cost: Money(500))]
    if usdPurchase {
        purchases.append(WealthLedger.Position(
            id: "pos-usd-solto", name: "ETF Dólar", date: "2026-12-01", currency: "USD",
            accountId: "acc-usd", cost: Money(10)))
    }
    let resolvedHoldings = holdings ?? [
        WealthLedger.Holding(id: "pos-fundo", name: "Fundo Horizonte", brokerageId: "corretora-1"),
        WealthLedger.Holding(id: "buy-cdb", name: "CDB Aurora", brokerageId: nil)
    ]
    let resolvedPositions = positions ?? resolvedHoldings.map { "\($0.name) · custo" }
    return try WealthLedger(
        asOf: asOf, coverageReady: coverageReady,
        holdings: resolvedHoldings,
        accounts: accounts, totals: totals, entries: [], issues: issues, positions: resolvedPositions,
        availablePurchases: purchases,
        version: version
    ).validated()
}

/// Sessão completa: tudo vinculado ou declarado, com avaliações na data do razão.
private func completeSession(
    assets: [Spec] = defaultAssets, debts: [Spec] = defaultDebts,
    ledger customLedger: WealthLedger? = nil
) throws -> IRPFReconciliation {
    var session = try IRPFReconciliation(declaration: declaration(assets: assets, debts: debts),
                                         ledger: customLedger ?? ledger())
    try session.decide(index: 0, as: .linked(candidateID: "acc-brl"))
    try session.decide(index: 1, as: .linked(candidateID: "pos-fundo"))
    try session.setValuation(index: 1, cents: 250_000, source: "Corretora fictícia", date: ledgerAsOf)
    try session.decide(index: 2, as: .linked(candidateID: "buy-cdb"))
    try session.setValuation(index: 2, cents: 50_000, source: "Banco fictício", date: ledgerAsOf)
    try session.decide(index: 3, as: .declaredNew)
    try session.setValuation(index: 3, cents: 120_000, source: "Estimativa fictícia", date: ledgerAsOf)
    try session.decide(index: 4, as: .declaredNew)
    try session.setValuation(index: 4, cents: 50_000, source: "Saldo devedor fictício", date: ledgerAsOf)
    session.debtsCovered = true
    return session
}

@Suite("Leitura local do IRPF")
struct IRPFLocalDocumentTests {
    @Test func parsesValidTextAndPages() throws {
        let text = declarationText()
        let parsed = try IRPFLocalDocument.parseText(Data(text.utf8))
        #expect(parsed.items.count == 5)
        #expect(parsed.pageCount == 5)
        let pages = try IRPFLocalDocument.parsePages([text, "", "", "", ""])
        #expect(pages.items == parsed.items)
        #expect(pages.pageCount == 5)
    }

    @Test func parsePagesUsesPageArrayCount() throws {
        let first = declarationText(assets: [defaultAssets[0]], debts: [])
        #expect(try IRPFLocalDocument.parsePages([first, "", ""]).pageCount == 3)
    }

    @Test func rejectsEmptyNulAndOversizedText() {
        #expect(throws: IRPFLocalDocument.Problem.empty) { try IRPFLocalDocument.parseText(Data()) }
        #expect(throws: IRPFLocalDocument.Problem.empty) { try IRPFLocalDocument.parseText(Data(" \n\t ".utf8)) }
        #expect(throws: IRPFLocalDocument.Problem.nullByte) {
            try IRPFLocalDocument.parseText(Data("Exercício: 2026\0".utf8))
        }
        #expect(throws: IRPFLocalDocument.Problem.tooLarge) {
            try IRPFLocalDocument.parseText(Data(repeating: 0x61, count: IRPFLocalDocument.maxTextBytes + 1))
        }
        #expect(throws: IRPFLocalDocument.Problem.textTooLong) {
            try IRPFLocalDocument.parseText(Data(String(repeating: "a", count: IRPFLocalDocument.maxCharacters + 1).utf8))
        }
        #expect(throws: IRPFLocalDocument.Problem.invalidEncoding) {
            try IRPFLocalDocument.parseText(Data([0xFF, 0xFE, 0x41]))
        }
    }

    @Test func rejectsTooManyPagesInTextAndArray() {
        let text = declarationText(assets: [Spec(group: "06", code: "01", description: "Conta Principal",
                                                 previous: "R$ 0,00", base: "R$ 1,00", page: 13)], debts: [])
        #expect(throws: IRPFLocalDocument.Problem.tooManyPages) {
            try IRPFLocalDocument.parseText(Data(text.utf8))
        }
        #expect(throws: IRPFLocalDocument.Problem.tooManyPages) {
            try IRPFLocalDocument.parsePages(Array(repeating: "x", count: IRPFLocalDocument.maxPDFPages + 1))
        }
        #expect(throws: IRPFLocalDocument.Problem.empty) { try IRPFLocalDocument.parsePages([]) }
        #expect(throws: IRPFLocalDocument.Problem.empty) { try IRPFLocalDocument.parsePages([" ", "\n"]) }
        #expect(throws: IRPFLocalDocument.Problem.nullByte) { try IRPFLocalDocument.parsePages(["a", "b\0"]) }
        #expect(throws: IRPFLocalDocument.Problem.textTooLong) {
            try IRPFLocalDocument.parsePages([String(repeating: "a", count: IRPFLocalDocument.maxCharacters + 1)])
        }
    }

    @Test func rejectsPageBeyondPageCountWrongExerciseAndUnmaskedTaxpayer() throws {
        let text = declarationText()
        #expect(throws: IRPFDeclaration.Problem.invalidPageRange) {
            try IRPFLocalDocument.parsePages([text, ""])
        }
        let zero = declarationText(assets: [Spec(group: "06", code: "01", description: "Conta Principal",
                                                 previous: "R$ 0,00", base: "R$ 1,00", page: 0)], debts: [])
        #expect(throws: IRPFDeclaration.Problem.invalidPageRange) {
            try IRPFLocalDocument.parseText(Data(zero.utf8))
        }
        #expect(throws: IRPFDeclaration.Problem.exercise(expected: 2026, actual: 2025)) {
            try IRPFLocalDocument.parseText(Data(declarationText(exercise: 2025).utf8))
        }
        #expect(throws: IRPFDeclaration.Problem.unmaskedTaxpayer) {
            try IRPFLocalDocument.parseText(Data(declarationText(cpf: "123.456.789-42").utf8))
        }
        #expect(throws: IRPFDeclaration.Problem.unmaskedTaxpayer) {
            try IRPFLocalDocument.parsePages([declarationText(cpf: "12345678942")])
        }
    }

    @Test func parsesBRLCentsStrictly() {
        #expect(IRPFLocalDocument.parseBRLCents("0,00") == 0)
        #expect(IRPFLocalDocument.parseBRLCents("1000,00") == 100_000)
        #expect(IRPFLocalDocument.parseBRLCents("1.000,00") == 100_000)
        #expect(IRPFLocalDocument.parseBRLCents("1.234.567,89") == 123_456_789)
        #expect(IRPFLocalDocument.parseBRLCents(" 10,50\n") == 1_050)
        #expect(IRPFLocalDocument.parseBRLCents("999999999999,99") == 99_999_999_999_999)
        for invalid in ["-10,00", "+10,00", "R$ 10,00", "10.00", "10,0", "10,000", "", "1 000,00",
                        "1.00,00", "1234567890123,00", "1.000.000.000.000,00", "abc"] {
            #expect(IRPFLocalDocument.parseBRLCents(invalid) == nil, "\(invalid)")
        }
    }
}

@Suite("Conciliação do IRPF com o razão")
struct IRPFReconciliationTests {
    @Test func rejectsInvalidLedgerHistory() throws {
        let declaration = try declaration()
        #expect(throws: APIError.invalidResponse) {
            try IRPFReconciliation(declaration: declaration, ledger: ledger(version: "abc"))
        }
        #expect(throws: APIError.invalidResponse) {
            try IRPFReconciliation(declaration: declaration, ledger: ledger(version: String(repeating: "A", count: 64)))
        }
        #expect(throws: APIError.invalidResponse) {
            try IRPFReconciliation(declaration: declaration, ledger: ledger(asOf: nil))
        }
        #expect(throws: APIError.invalidResponse) {
            try IRPFReconciliation(declaration: declaration, ledger: ledger(asOf: "2026-12-17T00:00:00.000Z"))
        }
        #expect(throws: APIError.invalidResponse) {
            try IRPFReconciliation(declaration: declaration, ledger: ledger(asOf: "2026-02-30"))
        }
    }

    @Test func startsPendingWithProposalsFromAccountsHoldingsAndPurchases() throws {
        let session = try IRPFReconciliation(declaration: declaration(), ledger: ledger())
        #expect(session.asOf == ledgerAsOf)
        #expect(session.versionCount == 1)
        #expect(session.matches.allSatisfy { $0.decision == .pending })
        #expect(session.matches.map { $0.candidates.map(\.id) } == [["acc-brl"], ["pos-fundo"], ["buy-cdb"], [], []])
        #expect(session.matches.map { $0.candidates.map(\.kind) } == [[.account], [.position], [.position], [], []])
        let summary = try session.summary
        #expect(summary.completeTotalCents == nil)
        #expect(summary.knownSubtotalCents == 0)
    }

    @Test func candidateInfoDescribesLedgerEntries() throws {
        let session = try IRPFReconciliation(declaration: declaration(), ledger: ledger())
        let account = try #require(session.candidateInfo(for: "acc-brl"))
        #expect(account.kind == .account && account.currency == "BRL" && account.closingCents == 100_000)
        #expect(account.detail.contains("Conta corrente"))
        let holding = try #require(session.candidateInfo(for: "pos-fundo"))
        #expect(holding.kind == .position && holding.detail.contains("corretora-1"))
        let purchase = try #require(session.candidateInfo(for: "buy-cdb"))
        #expect(purchase.kind == .position && purchase.currency == "BRL")
        #expect(session.candidateInfo(for: "inexistente") == nil)
    }

    @Test func linkedAccountIsCountedOnce() throws {
        var session = try IRPFReconciliation(declaration: declaration(), ledger: ledger())
        let before = try session.snapshot()
        #expect(before.rows.first { $0.id == "acc-brl" }?.linkedItemIdentity == nil)
        try session.decide(index: 0, as: .linked(candidateID: "acc-brl"))
        let after = try session.snapshot()
        let rows = after.rows.filter { $0.name == "Conta Principal" }
        #expect(rows.count == 1)
        #expect(rows.first?.observedCents == 100_000)
        #expect(rows.first?.linkedItemIdentity == session.matches[0].item.identity)
        #expect(rows.first?.origin == "Razão · Conta corrente")
        #expect(after.brlSubtotalCents == before.brlSubtotalCents)
        #expect(after.pendingCount == 4)
    }

    @Test func linkedPositionNeedsValidCurrentValuation() throws {
        var session = try IRPFReconciliation(declaration: declaration(), ledger: ledger())
        try session.decide(index: 1, as: .linked(candidateID: "pos-fundo"))
        func row() throws -> IRPFReconciliation.WealthRow {
            try #require(try session.snapshot().rows.first { $0.id == "pos-fundo" })
        }
        #expect(try row().observedCents == nil)
        #expect(try row().issue == "Posição sem avaliação atual")
        try session.setValuation(index: 1, cents: 250_000, source: "Corretora fictícia", date: ledgerAsOf)
        #expect(try row().observedCents == 250_000)
        #expect(try row().origin == "Corretora fictícia")
        #expect(try row().issue == nil)
        #expect(try session.snapshot().rows.filter { $0.name == "Fundo Horizonte" }.count == 1)
        try session.setValuation(index: 1, cents: 250_000, source: "Corretora fictícia", date: "2026-12-16")
        #expect(try row().observedCents == nil)
        #expect(try row().issue == "Avaliação fora da data ou moeda do razão")
        try session.clearValuation(index: 1)
        #expect(try row().issue == "Posição sem avaliação atual")
        #expect(session.declaration.items[1].currentValuationCents == nil)
    }

    @Test func linkedPositionWithoutCurrencyIsSuspended() throws {
        var assets = defaultAssets
        assets[1] = Spec(group: "07", code: "01", description: "Fundo Horizonte", previous: "2.000,00", base: "2.500,00", page: 2)
        var session = try IRPFReconciliation(declaration: declaration(assets: assets), ledger: ledger())
        try session.decide(index: 1, as: .linked(candidateID: "pos-fundo"))
        try session.setValuation(index: 1, cents: 250_000, source: "Corretora fictícia", date: ledgerAsOf)
        let row = try #require(try session.snapshot().rows.first { $0.id == "pos-fundo" })
        #expect(row.observedCents == nil)
        #expect(row.issue == "Avaliação fora da data ou moeda do razão")
    }

    @Test func rejectsMissingAndDuplicateCandidatesAndInvalidInputs() throws {
        var assets = defaultAssets
        assets.append(Spec(group: "06", code: "02", description: "Conta Principal Reserva",
                           previous: "R$ 0,00", base: "R$ 10,00", page: 1))
        var session = try IRPFReconciliation(declaration: declaration(assets: assets), ledger: ledger())
        #expect(throws: IRPFMatching.Problem.candidate) { try session.decide(index: 0, as: .linked(candidateID: "nada")) }
        #expect(throws: IRPFMatching.Problem.candidate) { try session.decide(index: 3, as: .linked(candidateID: "acc-brl")) }
        try session.decide(index: 0, as: .linked(candidateID: "acc-brl"))
        #expect(throws: IRPFMatching.Problem.candidateAlreadyUsed) {
            try session.decide(index: 4, as: .linked(candidateID: "acc-brl"))
        }
        #expect(throws: IRPFMatching.Problem.index) { try session.decide(index: 99, as: .declaredNew) }
        #expect(throws: IRPFMatching.Problem.index) {
            try session.setValuation(index: 99, cents: 1, source: "x", date: ledgerAsOf)
        }
        #expect(throws: IRPFMatching.Problem.index) { try session.clearValuation(index: -1) }
        #expect(throws: IRPFDeclaration.Problem.invalidValue) {
            try session.setValuation(index: 0, cents: -1, source: "x", date: ledgerAsOf)
        }
        #expect(throws: IRPFDeclaration.Problem.invalidValue) {
            try session.setValuation(index: 0, cents: 1, source: "  ", date: ledgerAsOf)
        }
        #expect(throws: IRPFDeclaration.Problem.invalidValue) {
            try session.setValuation(index: 0, cents: 1, source: "x", date: "2026-13-01")
        }
    }

    @Test func declaredNewAssetsAddAndDebtsSubtract() throws {
        let session = try completeSession()
        let snapshot = try session.snapshot()
        let bike = try #require(snapshot.rows.first { $0.name == "Bicicleta Aurora" })
        let debt = try #require(snapshot.rows.first { $0.name == "Empréstimo Solar" })
        #expect(bike.observedCents == 120_000 && bike.origin == "Estimativa fictícia")
        #expect(debt.observedCents == -50_000)
        #expect(snapshot.brlSubtotalCents == 100_000 + 250_000 + 50_000 + 120_000 - 50_000)
        #expect(snapshot.brlCompleteTotalCents == 470_000)
        #expect(snapshot.pendingCount == 0)
        #expect(snapshot.rows.allSatisfy { $0.issue == nil })
        #expect(snapshot.asOf == ledgerAsOf && snapshot.ledgerVersion == versionA)
        #expect(try session.summary.knownSubtotalCents == 70_000)
    }

    @Test func wrongDateOrCurrencySuspendsOnlyThatRow() throws {
        var wrongDate = try completeSession()
        try wrongDate.setValuation(index: 3, cents: 120_000, source: "Estimativa", date: "2026-12-16")
        var snapshot = try wrongDate.snapshot()
        #expect(snapshot.rows.first { $0.name == "Bicicleta Aurora" }?.issue == "Avaliação fora da data do razão")
        #expect(snapshot.rows.filter { $0.issue != nil }.count == 1)
        #expect(snapshot.brlSubtotalCents == 350_000)
        #expect(snapshot.brlCompleteTotalCents == nil)

        var assets = defaultAssets
        assets[3] = Spec(group: "02", code: "99", description: "Bicicleta Aurora", previous: "0,00", base: "1.200,00", page: 4)
        let noCurrency = try completeSession(assets: assets)
        snapshot = try noCurrency.snapshot()
        #expect(snapshot.rows.first { $0.name == "Bicicleta Aurora" }?.issue == "Moeda fora de BRL ou não informada")
        #expect(snapshot.rows.filter { $0.issue != nil }.count == 1)
        #expect(snapshot.brlSubtotalCents == 350_000)
        #expect(snapshot.brlCompleteTotalCents == nil)

        var unpriced = try completeSession()
        try unpriced.clearValuation(index: 3)
        snapshot = try unpriced.snapshot()
        #expect(snapshot.rows.first { $0.name == "Bicicleta Aurora" }?.issue == "Sem avaliação atual")
        #expect(snapshot.brlSubtotalCents == 350_000)
        #expect(snapshot.brlCompleteTotalCents == nil)
    }

    @Test func foreignBalancesStayIsolated() throws {
        let snapshot = try completeSession().snapshot()
        #expect(snapshot.foreignBalances == [.init(id: "acc-usd", name: "Conta Dólar", currency: "USD", closingCents: 5_000, issue: nil)])
        #expect(!snapshot.rows.contains { $0.id == "acc-usd" })
        #expect(snapshot.brlSubtotalCents == 470_000)
        #expect(snapshot.brlCompleteTotalCents == 470_000)
        let withoutUSD = try completeSession(ledger: ledger(withUSD: false)).snapshot()
        #expect(withoutUSD.foreignBalances.isEmpty)
        #expect(withoutUSD.brlSubtotalCents == snapshot.brlSubtotalCents)
    }

    @Test func debtLinkedToPositionAndForeignBrokeragePositionAreSuspended() throws {
        let usdHolding = WealthLedger.Holding(id: "pos-usd", name: "ETF Global", brokerageId: "acc-usd")
        let l = try ledger(holdings: [usdHolding])
        let decl = try declaration(
            assets: [Spec(group: "07", code: "01", description: "ETF Global", previous: "R$ 100,00", base: "R$ 100,00", page: 1)],
            debts: [Spec(group: "11", code: "01", description: "CDB Aurora", previous: "R$ 50,00", base: "R$ 50,00", page: 2)]
        )
        var session = try IRPFReconciliation(declaration: decl, ledger: l)
        try session.decide(index: 0, as: .linked(candidateID: "pos-usd"))
        try session.setValuation(index: 0, cents: 10_000, source: "Corretora", date: ledgerAsOf)
        try session.decide(index: 1, as: .linked(candidateID: "buy-cdb"))
        try session.setValuation(index: 1, cents: 5_000, source: "Banco", date: ledgerAsOf)
        session.debtsCovered = true
        let snap = try session.snapshot()
        let usdRow = try #require(snap.rows.first { $0.id == "pos-usd" })
        let debtRow = try #require(snap.rows.first { $0.id == "buy-cdb" })
        #expect(usdRow.observedCents == nil && usdRow.issue == "Avaliação fora da data ou moeda do razão")
        #expect(debtRow.observedCents == nil && debtRow.issue == "Dívida vinculada a posição de carteira")
        #expect(snap.brlCompleteTotalCents == nil)
    }

    @Test func completeTotalBlockersPreserveSubtotal() throws {
        let notReady = try completeSession(ledger: ledger(coverageReady: false)).snapshot()
        let unknownCoverage = try completeSession(ledger: ledger(coverageReady: nil)).snapshot()
        let withIssues = try completeSession(ledger: ledger(issues: ["Saldo inconsistente"])).snapshot()
        let withDifference = try completeSession(ledger: ledger(difference: 10)).snapshot()
        for blocked in [notReady, unknownCoverage, withIssues, withDifference] {
            #expect(blocked.brlSubtotalCents == 470_000)
            #expect(blocked.brlCompleteTotalCents == nil)
        }
        #expect(withIssues.ledgerIssues == ["Saldo inconsistente"])
        #expect(withDifference.rows.first { $0.id == "acc-brl" }?.issue == "Diferença de saldo no razão")

        var noDebtCoverage = try completeSession()
        noDebtCoverage.debtsCovered = false
        let uncovered = try noDebtCoverage.snapshot()
        #expect(uncovered.brlSubtotalCents == 470_000 && uncovered.brlCompleteTotalCents == nil)

        var unlinkedPosition = try completeSession()
        try unlinkedPosition.decide(index: 2, as: .pending)
        let missingPrice = try unlinkedPosition.snapshot()
        #expect(missingPrice.rows.first { $0.id == "buy-cdb" }?.issue == "Posição sem avaliação atual")
        #expect(missingPrice.brlSubtotalCents == 420_000)
        #expect(missingPrice.brlCompleteTotalCents == nil)
        #expect(missingPrice.pendingCount == 1)
        #expect(missingPrice.rows.contains { $0.origin == "IRPF · Decisão pendente" && $0.issue == "Decisão pendente" })
    }

    @Test func identicalReimportKeepsVersionDecisionsAndValuations() throws {
        var session = try completeSession()
        let before = try session.snapshot()
        let decisions = session.matches.map(\.decision)
        let report = try session.compareIncoming(declaration())
        #expect(report.isReimport && report.comparison == nil && !report.perimeterChanged)
        #expect(report.versionCount == 1 && session.versionCount == 1)
        #expect(session.matches.map(\.decision) == decisions)
        #expect(try session.snapshot() == before)
    }

    @Test func rectificationFlagsPerimeterWithoutOverwriting() throws {
        var session = try completeSession()
        let before = try session.snapshot()
        let original = session.declaration.items
        var assets = defaultAssets
        assets[1] = Spec(group: "07", code: "01", description: "Fundo Horizonte", previous: "R$ 2.000,00", base: "R$ 2.650,00", page: 2)
        assets[3] = Spec(group: "02", code: "99", description: "Câmera Boreal", previous: "R$ 0,00", base: "R$ 900,00", page: 4)
        let incoming = try declaration(assets: assets)
        let report = try session.compareIncoming(incoming)
        #expect(!report.isReimport && report.perimeterChanged && report.versionCount == 2)
        let changes = try #require(report.comparison).changes
        let fund = original[1].identity, bike = original[3].identity
        let camera = incoming.items[3].identity
        #expect(changes.contains(.included(camera)))
        #expect(changes.contains(.removed(bike)))
        #expect(changes.contains(.valueChanged(fund, oldPreviousCents: 200_000, newPreviousCents: 200_000,
                                               oldBaseCents: 250_000, newBaseCents: 265_000)))
        #expect(report.comparedDeclaration.items == incoming.items)
        #expect(session.declaration.items == original)
        #expect(session.versionCount == 1)
        #expect(try session.snapshot() == before)
        #expect(session.matches.map(\.decision)[1] == .linked(candidateID: "pos-fundo"))
    }

    @Test func valueOnlyRectificationDoesNotChangePerimeter() throws {
        var session = try completeSession()
        var assets = defaultAssets
        assets[1] = Spec(group: "07", code: "01", description: "Fundo Horizonte", previous: "R$ 2.000,00", base: "R$ 2.650,00", page: 2)
        let report = try session.compareIncoming(declaration(assets: assets))
        #expect(!report.isReimport && !report.perimeterChanged)
        #expect(report.comparison?.changes.count == 1)
        #expect(report == report)
    }

    @Test func incompatibleExerciseOrTaxpayerIsRejected() throws {
        var session = try completeSession()
        #expect(throws: IRPFReconciliation.Problem.incompatibleDeclaration) {
            try session.compareIncoming(declaration(exercise: 2025))
        }
        #expect(throws: IRPFReconciliation.Problem.incompatibleDeclaration) {
            try session.compareIncoming(declaration(cpf: "***.***.***-43"))
        }
        #expect(session.versionCount == 1)
    }

    @Test func reloadingSameVersionKeepsLinks() throws {
        var session = try completeSession()
        let before = try session.snapshot()
        #expect(try session.reloadLedger(ledger()) == 0)
        #expect(session.matches.map(\.decision) == [
            .linked(candidateID: "acc-brl"), .linked(candidateID: "pos-fundo"),
            .linked(candidateID: "buy-cdb"), .declaredNew, .declaredNew])
        #expect(try session.snapshot() == before)
    }

    @Test func reloadingNewVersionClearsLinksAndKeepsDeclaredNew() throws {
        var session = try completeSession()
        let cleared = try session.reloadLedger(ledger(version: versionB, asOf: "2026-12-18", brlClosing: 2_000))
        #expect(cleared == 3)
        #expect(session.asOf == "2026-12-18" && session.ledger.version == versionB)
        #expect(session.matches.map(\.decision) == [.pending, .pending, .pending, .declaredNew, .declaredNew])
        let snapshot = try session.snapshot()
        #expect(snapshot.pendingCount == 3)
        #expect(snapshot.brlCompleteTotalCents == nil)
        #expect(snapshot.rows.first { $0.id == "acc-brl" }?.observedCents == 200_000)
        // Avaliações permanecem, mas a data antiga deixa de valer contra o novo asOf.
        #expect(snapshot.rows.first { $0.name == "Bicicleta Aurora" }?.issue == "Avaliação fora da data do razão")
        #expect(throws: APIError.invalidResponse) { try session.reloadLedger(ledger(version: "xyz")) }
        #expect(session.ledger.version == versionB)
    }

    @Test func overflowIsRejected() throws {
        var assets = defaultAssets
        assets[3] = Spec(group: "02", code: "99", description: "Bicicleta Aurora", previous: "R$ 0,00", base: "R$ 1,00", page: 4)
        var sum = try completeSession(assets: assets)
        try sum.setValuation(index: 3, cents: Int64.max, source: "Estimativa", date: ledgerAsOf)
        #expect(throws: IRPFPortfolioSummary.Problem.overflow) { try sum.snapshot() }

        var debts = defaultDebts
        debts.append(Spec(group: "11", code: "02", description: "Financiamento Lua", previous: "R$ 0,00", base: "R$ 1,00", page: 5))
        var negative = try completeSession(debts: debts)
        try negative.decide(index: 5, as: .declaredNew)
        try negative.setValuation(index: 4, cents: Int64.max, source: "Saldo", date: ledgerAsOf)
        try negative.setValuation(index: 5, cents: Int64.max, source: "Saldo", date: ledgerAsOf)
        #expect(throws: IRPFPortfolioSummary.Problem.overflow) { try negative.snapshot() }

        #expect(throws: IRPFPortfolioSummary.Problem.overflow) { try IRPFReconciliation.negated(Int64.min) }
        #expect(try IRPFReconciliation.negated(5) == -5)
        #expect(throws: IRPFPortfolioSummary.Problem.overflow) { try IRPFReconciliation.cents(Decimal(string: "1e30")!) }
        #expect(throws: IRPFPortfolioSummary.Problem.overflow) { try IRPFReconciliation.cents(Decimal(string: "0.001")!) }
        #expect(try IRPFReconciliation.cents(Decimal(string: "12.34")!) == 1_234)

        let huge = try ledger(brlClosing: Decimal(string: "1e30")!)
        let session = try IRPFReconciliation(declaration: declaration(), ledger: huge)
        #expect(throws: IRPFPortfolioSummary.Problem.overflow) { try session.snapshot() }
    }

    private static let resolvable = [
        "Custos de aquisição não são preços de mercado. Posições fora da soma para evitar dupla contagem.",
        "Ausência de passivos não confirmada."
    ]

    @Test func resolvableServerMessagesDoNotBlockButOthersDo() throws {
        let ok = try completeSession(ledger: ledger(issues: Self.resolvable)).snapshot()
        #expect(ok.brlCompleteTotalCents == 470_000)
        #expect(ok.ledgerIssues == Self.resolvable)
        for blocked in [
            try ledger(issues: Self.resolvable + ["Confira a conta vinculada e a moeda de aquisição das posições."]),
            try ledger(unsplitDebt: 10)
        ] {
            let snap = try completeSession(ledger: blocked).snapshot()
            #expect(snap.brlCompleteTotalCents == nil)
        }
        var uncovered = try completeSession(ledger: ledger(issues: Self.resolvable))
        uncovered.debtsCovered = false
        #expect(try uncovered.snapshot().brlCompleteTotalCents == nil)
    }

    @Test func brokerageConfirmationAvoidsDoubleCounting() throws {
        let l = try ledger(issues: Self.resolvable, investment: true)
        var session = try completeSession(ledger: l)
        #expect(session.requiresBrokerageConfirmation(for: "pos-fundo"))
        #expect(!session.requiresBrokerageConfirmation(for: "buy-cdb"))
        #expect(session.brokerageInclusion(for: "pos-fundo") == .unconfirmed)
        #expect(throws: IRPFMatching.Problem.candidate) {
            try session.setBrokerageInclusion(positionID: "buy-cdb", .includedInBrokerage)
        }
        let unconfirmed = try session.snapshot()
        let row = try #require(unconfirmed.rows.first { $0.id == "pos-fundo" })
        #expect(row.observedCents == nil && row.issue == "Confirme se a posição já integra o saldo da corretora")
        #expect(unconfirmed.brlSubtotalCents == 220_000 && unconfirmed.brlCompleteTotalCents == nil)

        try session.setBrokerageInclusion(positionID: "pos-fundo", .includedInBrokerage)
        let included = try session.snapshot()
        let incRow = try #require(included.rows.first { $0.id == "pos-fundo" })
        #expect(incRow.observedCents == 0 && incRow.issue == nil)
        #expect(incRow.origin == "Já incluída no saldo da corretora · não somar novamente")
        #expect(included.brlSubtotalCents == 220_000)
        #expect(included.brlCompleteTotalCents == 220_000)

        try session.setBrokerageInclusion(positionID: "pos-fundo", .separateFromBrokerage)
        let separate = try session.snapshot()
        #expect(separate.rows.first { $0.id == "pos-fundo" }?.observedCents == 250_000)
        #expect(separate.brlSubtotalCents == 470_000)

        try session.setValuation(index: 1, cents: 250_000, source: "Corretora", date: "2026-12-16")
        let stale = try session.snapshot()
        #expect(stale.rows.first { $0.id == "pos-fundo" }?.issue == "Avaliação fora da data ou moeda do razão")
        #expect(stale.brlCompleteTotalCents == nil)

        try session.setBrokerageInclusion(positionID: "pos-fundo", .includedInBrokerage)
        _ = try session.reloadLedger(ledger(issues: Self.resolvable, investment: true))
        #expect(session.brokerageInclusion(for: "pos-fundo") == .includedInBrokerage)
        _ = try session.reloadLedger(ledger(version: versionB, issues: Self.resolvable, investment: true))
        #expect(session.brokerageInclusion(for: "pos-fundo") == .unconfirmed)
    }

    @Test func unlinkedPositionStillRequiresBrokerageChoiceWhenIncludedCompletes() throws {
        let l = try ledger(issues: Self.resolvable, investment: true)
        var session = try completeSession(ledger: l)
        try session.setBrokerageInclusion(positionID: "pos-fundo", .includedInBrokerage)
        let snap = try session.snapshot()
        #expect(snap.rows.allSatisfy { $0.issue == nil })
        #expect(snap.brlCompleteTotalCents == 220_000)
    }

    @Test func holdingWithoutBrokerageKeepsPurchaseCurrency() throws {
        let holding = WealthLedger.Holding(id: "pos-usd-solto", name: "ETF Dólar", brokerageId: nil)
        let l = try ledger(holdings: [holding], usdPurchase: true)
        let decl = try declaration(
            assets: [Spec(group: "07", code: "01", description: "ETF Dólar", previous: "R$ 100,00", base: "R$ 100,00", page: 1)],
            debts: [])
        var session = try IRPFReconciliation(declaration: decl, ledger: l)
        try session.decide(index: 0, as: .linked(candidateID: "pos-usd-solto"))
        try session.setValuation(index: 0, cents: 10_000, source: "Corretora", date: ledgerAsOf)
        let snap = try session.snapshot()
        let row = try #require(snap.rows.first { $0.id == "pos-usd-solto" })
        #expect(row.currency == "USD")
        #expect(row.observedCents == nil)
        #expect(row.issue == "Avaliação fora da data ou moeda do razão")
        #expect(snap.brlSubtotalCents == 100_000)
        #expect(snap.brlCompleteTotalCents == nil)
    }

    @Test func foreignAccountDifferenceBlocksCompleteTotal() throws {
        let session = try completeSession(ledger: ledger(usdDifference: 5))
        let snap = try session.snapshot()
        #expect(snap.foreignBalances.first?.issue == "Diferença de saldo no razão")
        #expect(snap.brlSubtotalCents == 470_000)
        #expect(snap.brlCompleteTotalCents == nil)
    }

    @Test func localDocumentRejectsUnmaskedCPFInsideDescription() throws {
        for leaked in ["Conta João 123.456.789-01", "Conta CPF 12345678901",
                       "Conta cpf: 12345678901", "Transferência para 12345678901"] {
            let text = declarationText(assets: [Spec(group: "06", code: "01", description: leaked,
                                                     previous: "R$ 0,00", base: "R$ 1,00", page: 1)], debts: [])
            #expect(throws: IRPFDeclaration.Problem.unmaskedTaxpayer) {
                try IRPFLocalDocument.parseText(Data(text.utf8))
            }
            #expect(throws: IRPFDeclaration.Problem.unmaskedTaxpayer) {
                try IRPFLocalDocument.parsePages([text])
            }
        }
        let masked = declarationText(assets: [Spec(group: "06", code: "01", description: "Conta ***.***.***-42",
                                                   previous: "R$ 0,00", base: "R$ 1.200,00", page: 1)], debts: [])
        #expect(try IRPFLocalDocument.parseText(Data(masked.utf8)).items.count == 1)
    }

    @Test func foreignBrokerageIncludedPositionRemainsSuspended() throws {
        let usdHolding = WealthLedger.Holding(id: "pos-usd", name: "ETF Global", brokerageId: "acc-usd")
        let l = try ledger(holdings: [usdHolding, WealthLedger.Holding(id: "buy-cdb", name: "CDB Aurora", brokerageId: nil)],
                           usdInvestment: true)
        let decl = try declaration(
            assets: [
                Spec(group: "07", code: "01", description: "ETF Global", previous: "R$ 100,00", base: "R$ 100,00", page: 1),
                Spec(group: "04", code: "02", description: "CDB Aurora", previous: "R$ 400,00", base: "R$ 500,00", page: 2)
            ],
            debts: [])
        var session = try IRPFReconciliation(declaration: decl, ledger: l)
        #expect(session.requiresBrokerageConfirmation(for: "pos-usd"))
        try session.decide(index: 0, as: .linked(candidateID: "pos-usd"))
        try session.setBrokerageInclusion(positionID: "pos-usd", .includedInBrokerage)
        try session.decide(index: 1, as: .linked(candidateID: "buy-cdb"))
        try session.setValuation(index: 1, cents: 50_000, source: "Banco", date: ledgerAsOf)
        session.debtsCovered = true
        let snap = try session.snapshot()
        let usdRow = try #require(snap.rows.first { $0.id == "pos-usd" })
        #expect(usdRow.observedCents == nil)
        #expect(usdRow.issue == "Posição em corretora fora de BRL")
        #expect(snap.brlCompleteTotalCents == nil)
    }

    @Test func incompleteHoldingsInventoryBlocksCompleteTotal() throws {
        let extraPosition = try ledger(positions: ["Fundo Horizonte · custo", "CDB Aurora · custo", "Oculto · custo"])
        let missingPurchaseHolding = try ledger(
            holdings: [WealthLedger.Holding(id: "pos-fundo", name: "Fundo Horizonte", brokerageId: "corretora-1")],
            positions: ["Fundo Horizonte · custo"])
        let duplicateHoldingID = try ledger(
            holdings: [
                WealthLedger.Holding(id: "pos-fundo", name: "Fundo Horizonte", brokerageId: "corretora-1"),
                WealthLedger.Holding(id: "pos-fundo", name: "Fundo Horizonte 2", brokerageId: "corretora-1")
            ],
            positions: ["Fundo Horizonte · custo", "Fundo Horizonte 2 · custo"])
        for invalid in [extraPosition, missingPurchaseHolding, duplicateHoldingID] {
            let snap = try completeSession(ledger: invalid).snapshot()
            #expect(snap.brlCompleteTotalCents == nil)
        }
    }
}
