import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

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

    private var allBRL: String {
        fixture.replacingOccurrences(of: ": 500,00", with: ": R$ 500,00")
            .replacingOccurrences(of: ": 700,00", with: ": R$ 700,00")
    }

    private var reversedSections: String {
        allBRL.replacingOccurrences(of: "BENS E DIREITOS", with: "DÍVIDAS E ÔNUS REAIS")
            .replacingOccurrences(of: "Página: 3\nDÍVIDAS E ÔNUS REAIS", with: "Página: 3\nBENS E DIREITOS")
    }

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
        let declaration = try parse(allBRL)
        let existing = IRPFCandidate(id: "pos-1", name: "Conta fictícia Aurora 0042", kind: .account)
        let linkedAndPriced = try #require(declaration.items[0].withCurrentValuation(cents: 300_000, source: "Avaliação sintética", date: "2026-12-16"))
        let newAndPriced = try #require(declaration.items[1].withCurrentValuation(cents: 90_000, source: "Cotação fictícia", date: "2026-12-16"))
        var matching = IRPFMatching(items: [linkedAndPriced, newAndPriced], candidates: [existing])
        #expect(matching.matches[0].decision == .pending)
        try matching.decide(index: 0, as: .linked(candidateID: "pos-1"))
        try matching.decide(index: 1, as: .declaredNew)
        let summary = try IRPFPortfolioSummary(matches: matching.matches, debtsCovered: true)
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

        let covered = try IRPFPortfolioSummary(matches: matching.matches, debtsCovered: true)
        #expect(covered.pendingItemIdentities.isEmpty)
        #expect(covered.knownSubtotalCents == 70_000)
        #expect(covered.completeTotalCents == 70_000)

        let uncovered = try IRPFPortfolioSummary(matches: matching.matches, debtsCovered: false)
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
        let summary = try IRPFPortfolioSummary(matches: matching.matches, debtsCovered: false)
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

    @Test func correctionsPreserveSectionCurrencyAndPageChanges() throws {
        let original = try parse(allBRL)
        let changes = [
            reversedSections,
            allBRL.replacingOccurrences(of: "R$ ", with: ""),
            allBRL.replacingOccurrences(of: "Página: 2", with: "Página: 1")
        ]
        for text in changes {
            var history = IRPFDeclarationHistory()
            _ = history.importDeclaration(original)
            let corrected = try parse(text)
            guard case let .newVersion(version: 2, comparison: comparison?) = history.importDeclaration(corrected) else {
                Issue.record("A mudança de ficha, moeda ou origem deve abrir comparação")
                continue
            }
            #expect(comparison.changes.contains(.metadataChanged(original.items[0].identity)))
            #expect(history.versions[0].items[0] == original.items[0])
            #expect(history.versions[1].items[0] == corrected.items[0])
        }
    }

    @Test func correctionsCompareOnlyWithinTaxpayerAndExercise() throws {
        var history = IRPFDeclarationHistory()
        _ = history.importDeclaration(try parse())
        let other = try parse(fixture.replacingOccurrences(of: "***-42", with: "***-73"))
        guard case .newVersion(version: 2, comparison: nil) = history.importDeclaration(other) else {
            Issue.record("Outro titular não é uma retificação")
            return
        }
        let correction = try parse(fixture.replacingOccurrences(of: "1.250,99", with: "1.300,00"))
        guard case let .newVersion(version: 3, comparison: comparison?) = history.importDeclaration(correction) else {
            Issue.record("Esperava comparação com o primeiro titular")
            return
        }
        #expect(comparison.changes == [.valueChanged(correction.items[0].identity,
            oldPreviousCents: 100_001, newPreviousCents: 100_001, oldBaseCents: 125_099, newBaseCents: 130_000)])
    }

    @Test func subtotalRejectsOverflowForAssetsAndDebts() throws {
        for text in [allBRL, reversedSections] {
            let items = try parse(text).items.prefix(2).map { item in
                try #require(item.withCurrentValuation(cents: .max, source: "Teste", date: "2026-12-16"))
            }
            var matching = IRPFMatching(items: items, candidates: [])
            for index in matching.matches.indices { try matching.decide(index: index, as: .declaredNew) }
            #expect(throws: IRPFPortfolioSummary.Problem.overflow) {
                try IRPFPortfolioSummary(matches: matching.matches, debtsCovered: true)
            }
        }
    }

    @Test func valuationWithoutKnownCurrencyRemainsPending() throws {
        let item = try #require(parse().items[1].withCurrentValuation(cents: 90_000, source: "Teste", date: "2026-12-16"))
        var matching = IRPFMatching(items: [item], candidates: [])
        try matching.decide(index: 0, as: .declaredNew)
        let summary = try IRPFPortfolioSummary(matches: matching.matches, debtsCovered: true)
        #expect(summary.knownSubtotalCents == 0)
        #expect(summary.completeTotalCents == nil)
        #expect(summary.pendingItemIdentities == [item.identity])
    }

    @Test func invalidExerciseCannotOverflowDateArithmetic() {
        for exercise in [Int.min, 1001, 10000, Int.max] {
            let text = fixture.replacingOccurrences(of: "Exercício: 2026", with: "Exercício: \(exercise)")
            #expect(throws: IRPFDeclaration.Problem.invalidBaseDate) {
                try IRPFDeclaration(text: text, pageCount: 5, requiredExercise: exercise)
            }
        }
    }

    @Test func repeatedIdentityCannotEnterSubtotalTwice() throws {
        let first = try #require(parse().items[0].withCurrentValuation(cents: 100, source: "Teste", date: "2026-12-16"))
        let second = try #require(first.withCurrentValuation(cents: 200, source: "Outra fonte", date: "2026-12-17"))
        var matching = IRPFMatching(items: [first, second], candidates: [])
        for index in matching.matches.indices { try matching.decide(index: index, as: .declaredNew) }
        #expect(throws: IRPFPortfolioSummary.Problem.duplicateIdentity) {
            try IRPFPortfolioSummary(matches: matching.matches, debtsCovered: true)
        }
    }

    @Test func repeatedFieldsCannotOverwriteItemOrHeader() {
        for line in ["Grupo: 01", "Código: 01", "Discriminação: Conta fictícia Aurora 0042",
                     "Situação em 31/12/2024: R$ 1.000,01", "Situação em 31/12/2025: R$ 1.250,99", "Página: 2"] {
            let duplicate = fixture.replacingOccurrences(of: line, with: "\(line)\n\(line)")
            #expect(throws: IRPFDeclaration.Problem.invalidItem) { try parse(duplicate) }
        }
        for line in ["Exercício: 2025", "Ano-calendário: 2024", "Data-base: 31/12/2024", "CPF do titular: ***.***.***-73"] {
            #expect(throws: IRPFDeclaration.Problem.malformedHeader) { try parse(fixture + "\n" + line) }
        }
    }

    @Test func typedErrorsRejectInvalidDeclarationInputs() throws {
        #expect(throws: IRPFDeclaration.Problem.missingSheets) { try parse("Exercício: 2026\n", pages: 1) }
        #expect(throws: IRPFDeclaration.Problem.exercise(expected: 2026, actual: 2025)) { try parse(fixture.replacingOccurrences(of: "Exercício: 2026", with: "Exercício: 2025")) }
        #expect(throws: IRPFDeclaration.Problem.invalidPageRange) { try parse(pages: 3) }
        #expect(throws: IRPFDeclaration.Problem.invalidValue) { try parse(fixture.replacingOccurrences(of: "R$ 1.250,99", with: "R$ 12x,99")) }
        #expect(throws: IRPFDeclaration.Problem.ambiguousCurrency) { try parse(fixture.replacingOccurrences(of: "R$ 1.250,99", with: "US$ 1.250,99")) }
    }
}
