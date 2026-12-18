import Foundation
import Testing
@testable import DinheiroCore

@Suite("IRPF 2026 sintético")
struct IRPFDeclarationTests {
    // Texto didático fictício; nenhum dado ou documento real é usado.
    private let fixture = """
    Declaração de Ajuste Anual
    Exercício: 2026
    Ano-calendário: 2025
    Data-base: 31/12/2025
    CPF do titular: ***.***.***-42
    BENS E DIREITOS
    Grupo: 01
    Código: 01
    Discriminação: Conta fictícia Aurora 0042
    Situação em 31/12/2024: R$ 1.000,01
    Situação em 31/12/2025: R$ 1.250,99
    Página: 2
    Grupo: 06
    Código: 01
    Discriminação: Fundo fictício Horizonte
    Situação em 31/12/2024: 500,00
    Situação em 31/12/2025: 700,00
    Página: 3
    DÍVIDAS E ÔNUS REAIS
    Grupo: 11
    Código: 01
    Discriminação: Empréstimo fictício Aurora
    Situação em 31/12/2024: R$ 300,00
    Situação em 31/12/2025: R$ 200,00
    Página: 4
    """

    private func parse(_ text: String? = nil, pages: Int = 5) throws -> IRPFDeclaration {
        try IRPFDeclaration(text: text ?? fixture, pageCount: pages)
    }

    @Test func parsesHistoricalFieldsAndKeepsCurrentValuationEmpty() throws {
        let declaration = try parse()
        #expect(declaration.exercise == 2026)
        #expect(declaration.calendarYear == 2025)
        #expect(declaration.baseDate == "31/12/2025")
        #expect(declaration.maskedTaxpayer == "***.***.***-42")
        #expect(declaration.items[0].previousYearCents == 100_001)
        #expect(declaration.items[0].baseYearCents == 125_099)
        #expect(declaration.items[0].currency == "BRL")
        #expect(declaration.items[1].currency == nil)
        #expect(declaration.items[2].section == .debts)
        #expect(declaration.items[0].page == 2)
        #expect(declaration.items.allSatisfy { $0.currentValuationCents == nil && $0.currentValuationSource == nil && $0.currentValuationDate == nil })
    }

    @Test func identityNormalizesWhitespaceDiacriticsAndCase() throws {
        let first = try parse().items[0]
        let changed = fixture.replacingOccurrences(of: "Conta fictícia Aurora 0042", with: " CONTA  ficticia aurora 0042 ")
        #expect(try parse(changed).items[0].identity == first.identity)
    }

    @Test func matchingNeedsExplicitDecisionAndExistingPositionCountsOnce() throws {
        let declaration = try parse()
        let existing = IRPFCandidate(id: "pos-1", name: "Conta fictícia Aurora 0042", kind: .account)
        let linkedAndPriced = try #require(declaration.items[0].withCurrentValuation(cents: 300_000, source: "Avaliação sintética", date: "2026-12-16"))
        let newAndPriced = try #require(declaration.items[1].withCurrentValuation(cents: 90_000, source: "Cotação fictícia", date: "2026-12-16"))
        var matching = IRPFMatching(items: [linkedAndPriced, newAndPriced], candidates: [existing])
        #expect(matching.matches[0].decision == .pending)
        try matching.decide(index: 0, as: .linked(candidateID: "pos-1"))
        try matching.decide(index: 1, as: .declaredNew)
        let summary = IRPFPortfolioSummary(matches: matching.matches, debtsCovered: true)
        #expect(matching.matches[0].item.currentValuationCents == 300_000)
        #expect(summary.knownSubtotalCents == 90_000)
        #expect(summary.completeTotalCents == 90_000)
    }

    @Test func declaredDebtReducesSubtotalAndCompletenessRequiresCoverage() throws {
        let declaration = try parse()
        let asset = try #require(declaration.items[0].withCurrentValuation(cents: 100_000, source: "Avaliação sintética", date: "2026-12-16"))
        let debt = try #require(declaration.items[2].withCurrentValuation(cents: 30_000, source: "Saldo fictício", date: "2026-12-16"))
        var matching = IRPFMatching(items: [asset, debt], candidates: [])
        for index in matching.matches.indices { try matching.decide(index: index, as: .declaredNew) }

        let covered = IRPFPortfolioSummary(matches: matching.matches, debtsCovered: true)
        #expect(covered.pendingItemIdentities.isEmpty)
        #expect(covered.knownSubtotalCents == 70_000)
        #expect(covered.completeTotalCents == 70_000)

        let uncovered = IRPFPortfolioSummary(matches: matching.matches, debtsCovered: false)
        #expect(uncovered.completeTotalCents == nil)
        #expect(uncovered.pendingItemIdentities.contains("cobertura-de-dividas"))
    }

    @Test func unpricedPositionAndUnknownDebtCoverageSuspendCompleteTotal() throws {
        let declaration = try parse()
        var matching = IRPFMatching(items: declaration.items, candidates: [])
        try matching.decide(index: 0, as: .declaredNew)
        try matching.decide(index: 1, as: .declaredNew)
        try matching.decide(index: 2, as: .declaredNew)
        let priced = try #require(declaration.items[0].withCurrentValuation(cents: 12_000, source: "Fonte sintética", date: "2026-12-16"))
        matching = IRPFMatching(items: [priced, declaration.items[1], declaration.items[2]], candidates: [])
        for i in matching.matches.indices { try matching.decide(index: i, as: .declaredNew) }
        let summary = IRPFPortfolioSummary(matches: matching.matches, debtsCovered: false)
        #expect(summary.knownSubtotalCents == 12_000)
        #expect(summary.completeTotalCents == nil)
        #expect(summary.pendingItemIdentities.contains(declaration.items[1].identity))
        #expect(summary.pendingItemIdentities.contains("cobertura-de-dividas"))
    }

    @Test func reimportIsIdempotentAndCorrectionComparesWithoutOverwriting() throws {
        let original = try parse()
        var history = IRPFDeclarationHistory()
        if case .newVersion(version: 1, comparison: nil) = history.importDeclaration(original) {} else { Issue.record("Esperava primeira versão") }
        if case .reimported(version: 1) = history.importDeclaration(try parse()) {} else { Issue.record("Reimportação criou versão") }
        let correctedText = fixture
            .replacingOccurrences(of: "R$ 1.250,99", with: "R$ 1.300,00")
            .replacingOccurrences(of: "Discriminação: Fundo fictício Horizonte\nSituação", with: "Discriminação: Fundo fictício removido\nSituação")
            .replacingOccurrences(of: "Discriminação: Empréstimo fictício Aurora", with: "Discriminação: Bem sintético incluído")
        guard case let .newVersion(version: 2, comparison: comparison?) = history.importDeclaration(try parse(correctedText)) else {
            Issue.record("Retificação não abriu comparação"); return
        }
        #expect(history.versions.count == 2)
        #expect(history.versions[0].items[0].baseYearCents == 125_099)
        #expect(comparison.changes.contains { if case .valueChanged = $0 { true } else { false } })
        #expect(comparison.changes.contains { if case .removed = $0 { true } else { false } })
        #expect(comparison.changes.contains { if case .included = $0 { true } else { false } })
    }

    @Test func typedErrorsRejectInvalidDeclarationInputs() throws {
        #expect(throws: IRPFDeclaration.Problem.missingSheets) { try parse("Exercício: 2026\n", pages: 1) }
        #expect(throws: IRPFDeclaration.Problem.exercise(expected: 2026, actual: 2025)) { try parse(fixture.replacingOccurrences(of: "Exercício: 2026", with: "Exercício: 2025")) }
        #expect(throws: IRPFDeclaration.Problem.invalidPageRange) { try parse(pages: 3) }
        #expect(throws: IRPFDeclaration.Problem.invalidValue) { try parse(fixture.replacingOccurrences(of: "R$ 1.250,99", with: "R$ 12x,99")) }
        #expect(throws: IRPFDeclaration.Problem.ambiguousCurrency) { try parse(fixture.replacingOccurrences(of: "R$ 1.250,99", with: "US$ 1.250,99")) }
    }
}
