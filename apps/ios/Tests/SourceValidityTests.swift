import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private let owner = "titular-sintetico"

private func source(_ id: String = "s1", _ cls: SourceClass = .bankAccount,
                    kind: ScopedSource.Kind = .asset, currency: String = "BRL",
                    cents: Int64 = 10_000, asOf: String = "2026-12-17",
                    validThrough: String? = nil, missing: Int = 0,
                    owner: String = owner) -> ScopedSource {
    ScopedSource(id: id, name: "Fonte \(id)", owner: owner, sourceClass: cls, kind: kind,
                 currency: currency, amountCents: cents, asOf: asOf,
                 validThrough: validThrough, missingCount: missing)
}

private func closing(_ sources: [ScopedSource],
                     liabilities: ScopedClosing.LiabilitiesStatus = .confirmedNone,
                     policy: SourceValidityPolicy = .syntheticExample) throws -> ScopedClosing {
    try closing("2026-12-17", sources, liabilities: liabilities, policy: policy)
}

private func closing(_ date: String, _ sources: [ScopedSource],
                     liabilities: ScopedClosing.LiabilitiesStatus = .confirmedNone,
                     policy: SourceValidityPolicy = .syntheticExample) throws -> ScopedClosing {
    try ScopedClosing(date: date, owner: owner, version: "v1", sources: sources,
                      liabilities: liabilities, policy: policy)
}

@Suite("Política de validade por classe")
struct SourceValidityPolicyTests {
    let policy = SourceValidityPolicy.syntheticExample

    @Test func diasCivisIncluindoBissexto() {
        #expect(SourceValidityPolicy.civilDaysBetween("2024-02-28", "2024-03-01") == 2)
        #expect(SourceValidityPolicy.civilDaysBetween("2025-02-28", "2025-03-01") == 1)
        #expect(SourceValidityPolicy.addingCivilDays(1, to: "2024-02-28") == "2024-02-29")
        #expect(SourceValidityPolicy.addingCivilDays(30, to: "2026-12-01") == "2026-12-31")
    }

    @Test func rejeitaDatasInvalidas() {
        #expect(SourceValidityPolicy.civilDaysBetween("2026-02-29", "2026-03-01") == nil)
        #expect(SourceValidityPolicy.addingCivilDays(1, to: "2026-02-29") == nil)
        #expect(SourceValidityPolicy.civilDaysBetween("1994-06-30", "1994-07-02") == nil)
        #expect(SourceValidityPolicy.civilDaysBetween("2026-12-17T00:00:00.000Z", "2026-12-18") == nil)
        #expect(SourceValidityPolicy.addingCivilDays(-1, to: "1994-07-01") == nil)
        #expect(SourceValidityPolicy.addingCivilDays(Int.max, to: "2026-12-17") == nil)
    }

    @Test func contaBancariaValidaEmUmDiaEVenceEmDois() {
        let s = source(asOf: "2026-12-17")
        #expect(policy.evaluate(s, on: "2026-12-17") == .valid(ageDays: 0, expiresOn: "2026-12-18"))
        #expect(policy.evaluate(s, on: "2026-12-18") == .valid(ageDays: 1, expiresOn: "2026-12-18"))
        let state = policy.evaluate(s, on: "2026-12-19")
        #expect(state == .expired(reason: "Validade encerrada em 18/12/2026"))
        #expect(!state.contributesToSubtotal)
        #expect(state.issueDescription == "Validade encerrada em 18/12/2026")
    }

    @Test func bemFisicoValidoEm2DiasEVenceEm31() {
        let s = source("bem", .physicalAsset, asOf: "2026-12-01")
        #expect(policy.evaluate(s, on: "2026-12-03") == .valid(ageDays: 2, expiresOn: "2026-12-31"))
        #expect(policy.evaluate(s, on: "2026-12-31").isValid)
        #expect(policy.evaluate(s, on: "2027-01-01") == .expired(reason: "Validade encerrada em 31/12/2026"))
        #expect(SourceValidityPolicy.civilDaysBetween("2026-12-01", "2027-01-01") == 31)
    }

    @Test func validadeExplicitaMaisRestritivaPrevalece() {
        let s = source("bem", .physicalAsset, asOf: "2026-12-01", validThrough: "2026-12-05")
        #expect(policy.evaluate(s, on: "2026-12-05") == .valid(ageDays: 4, expiresOn: "2026-12-05"))
        #expect(policy.evaluate(s, on: "2026-12-06") == .expired(reason: "Validade encerrada em 05/12/2026"))
        // Validade explícita mais larga não estende a política.
        let wide = source("bem", .physicalAsset, asOf: "2026-12-01", validThrough: "2027-06-01")
        #expect(policy.evaluate(wide, on: "2027-01-01") == .expired(reason: "Validade encerrada em 31/12/2026"))
        // Validade anterior à observação é inválida.
        #expect(policy.evaluate(source(asOf: "2026-12-10", validThrough: "2026-12-09"), on: "2026-12-10") == .invalidDate)
        #expect(policy.evaluate(source(validThrough: "2026-02-30"), on: "2026-12-17") == .invalidDate)
    }

    @Test func dataFuturaMoedaEDatasInvalidas() {
        #expect(policy.evaluate(source(asOf: "2026-12-18"), on: "2026-12-17") == .future)
        #expect(policy.evaluate(source(currency: "EUR"), on: "2026-12-17") == .invalidCurrency)
        #expect(policy.evaluate(source(), on: "2026-02-29") == .invalidDate)
        #expect(policy.evaluate(source(asOf: "1990-01-01"), on: "2026-12-17") == .invalidDate)
        #expect(policy.evaluate(source(currency: "USD"), on: "2026-12-17").isValid)
    }

    @Test func carteiraParcialContribuiMasBloqueiaTotal() throws {
        let partial = source("carteira", .brokeragePosition, kind: .portfolio, cents: 12_000, missing: 2)
        let state = policy.evaluate(partial, on: "2026-12-17")
        #expect(state == .partial(missingCount: 2, ageDays: 0, expiresOn: "2026-12-18"))
        #expect(state.contributesToSubtotal)
        #expect(!state.isValid)
        let result = try closing([partial])
        #expect(result.knownSubtotalByCurrency == ["BRL": 12_000])
        #expect(result.completeTotalByCurrency == nil)
        #expect(!result.isComplete)
        #expect(result.validCount == 0 && result.declaredCount == 1)
    }

    @Test func semCriterioFicaPendenteEForaDoSubtotal() throws {
        let missingRule = SourceValidityPolicy(rules: [.bankAccount: 1])
        #expect(missingRule.evaluate(source("b", .brokeragePosition), on: "2026-12-17") == .missingPolicy)
        #expect(policy.evaluate(source("u", .unclassified), on: "2026-12-17") == .missingPolicy)
        #expect(policy.evaluate(source("t", .taxReference), on: "2026-12-17") == .missingPolicy)

        let forced = SourceValidityPolicy(rules: [.taxReference: 365, .unclassified: 365, .bankAccount: -1])
        #expect(forced.maxAgeDays(for: .taxReference) == nil)
        #expect(forced.maxAgeDays(for: .unclassified) == nil)
        #expect(forced.maxAgeDays(for: .bankAccount) == nil)
        for cls in [SourceClass.taxReference, .unclassified, .bankAccount] {
            let state = forced.evaluate(source("x", cls), on: "2026-12-17")
            #expect(state == .missingPolicy)
            #expect(!state.contributesToSubtotal)
        }
        let result = try closing([source("t", .taxReference, cents: 99_999)], policy: forced)
        #expect(result.knownSubtotalByCurrency.isEmpty)
        #expect(result.completeTotalByCurrency == nil)
        #expect(policy.maxAgeDays(for: .physicalAsset) == 30)
        #expect(SourceClass.allCases.allSatisfy { !$0.label.isEmpty })
    }
}

@Suite("Perímetro entre fechamentos")
struct ClosingScopeTests {
    @Test func contagemDeCoberturaEDividaSubtraidaUmaVez() throws {
        let result = try closing([
            source("conta", cents: 100_000),
            source("divida", .debt, kind: .debt, cents: 30_000),
            source("velha", asOf: "2026-12-01"),
        ], liabilities: .declared)
        #expect(result.validCount == 2 && result.declaredCount == 3)
        #expect(result.knownSubtotalByCurrency == ["BRL": 70_000])
        #expect(result.evaluated[1].signedCents == -30_000)
        #expect(result.completeTotalByCurrency == nil)
        #expect(result.blockingReasons.count == 1)
        #expect(result.blockingReasons[0].hasPrefix("Fonte velha:"))
    }

    @Test func totalCompletoQuandoTudoValido() throws {
        let result = try closing([
            source("conta", cents: 100_000),
            source("divida", .debt, kind: .debt, cents: 30_000),
        ], liabilities: .declared)
        #expect(result.isComplete)
        #expect(result.completeTotalByCurrency == ["BRL": 70_000])
    }

    @Test func contradicaoDePassivosELimitesDeEntrada() throws {
        #expect(throws: ScopedClosing.Problem.contradictoryLiabilities) {
            try closing([source("divida", .debt, kind: .debt)], liabilities: .confirmedNone)
        }
        #expect(throws: ScopedClosing.Problem.duplicateSourceID) { try closing([source("a"), source("a")]) }
        #expect(throws: ScopedClosing.Problem.emptySources) { try closing([]) }
        #expect(throws: ScopedClosing.Problem.invalidDate) { try closing("2026-02-29", [source()]) }
        #expect(throws: ScopedClosing.Problem.invalidIdentity) { try closing([source("id inválido")]) }
        #expect(throws: ScopedClosing.Problem.ownerMismatch) { try closing([source(owner: "outro")]) }
        #expect(throws: ScopedClosing.Problem.negativeAmount) { try closing([source(cents: -1)]) }
        #expect(throws: ScopedClosing.Problem.negativeMissingCount) { try closing([source(missing: -1)]) }
    }

    @Test func passivosNaoConfirmadosSuspendemTotal() throws {
        for status in [ScopedClosing.LiabilitiesStatus.unconfirmed, .declared] {
            let result = try closing([source("conta", cents: 50_000)], liabilities: status)
            #expect(result.knownSubtotalByCurrency == ["BRL": 50_000])
            #expect(result.completeTotalByCurrency == nil)
            #expect(result.blockingReasons == ["Passivos sem confirmação"])
        }
    }

    @Test func overflowELancado() throws {
        #expect(throws: ScopedClosing.Problem.overflow) {
            try closing([source("a", cents: Int64.max), source("b", cents: 1)])
        }
    }

    @Test func moedasNuncaSaoMisturadas() throws {
        let result = try closing([source("a", cents: 1_000), source("b", currency: "USD", cents: 2_500)])
        #expect(result.knownSubtotalByCurrency == ["BRL": 1_000, "USD": 2_500])
        #expect(result.completeTotalByCurrency == ["BRL": 1_000, "USD": 2_500])
        let eur = try closing([source("a", currency: "EUR")])
        #expect(eur.knownSubtotalByCurrency.isEmpty)
    }

    @Test func prdSeis_compensacaoEntreCaixaEDividaEDetectadaPorFonte() throws {
        let reference: [ScopedClosing.ReferenceEntry] = [
            .init(id: "caixa", currency: "BRL", signedCents: 100_000),
            .init(id: "divida", currency: "BRL", signedCents: -20_000),
        ]
        let clean = try closing([source("caixa", cents: 100_000), source("divida", .debt, kind: .debt, cents: 20_000)],
                                liabilities: .declared)
        #expect(try clean.reconcile(against: reference).isEmpty)

        let observed = try closing([source("caixa", cents: 101_000), source("divida", .debt, kind: .debt, cents: 21_000)],
                                   liabilities: .declared)
        #expect(observed.completeTotalByCurrency == clean.completeTotalByCurrency)
        let issues = try observed.reconcile(against: reference)
        #expect(issues.count == 2)
        #expect(issues.map(\.deltaCents) == [1_000, -1_000])
        #expect(issues.map(\.id) == ["caixa", "divida"])

        let before = try closing("2026-12-10", [source("caixa", cents: 100_000, asOf: "2026-12-10"),
                                                source("divida", .debt, kind: .debt, cents: 20_000, asOf: "2026-12-10")],
                                 liabilities: .declared)
        let comparison = try ClosingScopeComparison(before: before, after: observed, afterReference: reference)
        #expect(comparison.status == .blockedByReconciliation)
        #expect(comparison.economicDeltaByCurrency == nil)
        #expect(comparison.afterDiscrepancies.count == 2)
    }

    @Test func conciliacaoReportaFaltasExcessosMoedaEFonteInvalida() throws {
        let result = try closing([
            source("a", cents: 10), source("b", cents: 20), source("c", cents: 30, asOf: "2026-12-01"),
        ])
        let issues = try result.reconcile(against: [
            .init(id: "a", currency: "BRL", signedCents: 10),
            .init(id: "b", currency: "USD", signedCents: 20),
            .init(id: "c", currency: "BRL", signedCents: 30),
            .init(id: "z", currency: "BRL", signedCents: 5),
        ])
        #expect(issues.map(\.id) == ["b", "c", "z"])
        #expect(issues[0].deltaCents == nil && issues[0].reason.hasPrefix("Moeda divergente"))
        #expect(issues[0].currency == "BRL" && issues[0].referenceCurrency == "USD")
        #expect(issues[1].observedCents == nil && issues[1].reason.hasPrefix("Fonte não validada"))
        #expect(issues[2].observedCents == nil && issues[2].referenceCents == 5)
        let missing = try result.reconcile(against: [.init(id: "a", currency: "BRL", signedCents: 10)])
        #expect(missing.map(\.id) == ["b", "c"])
        #expect(missing[0].referenceCents == nil && missing[0].referenceCurrency == nil)
        #expect(throws: ScopedClosing.Problem.duplicateSourceID) {
            try result.reconcile(against: [.init(id: "a", currency: "BRL", signedCents: 1),
                                           .init(id: "a", currency: "BRL", signedCents: 1)])
        }
        let big = try closing([source("a", cents: Int64.max)])
        #expect(throws: ScopedClosing.Problem.overflow) {
            try big.reconcile(against: [.init(id: "a", currency: "BRL", signedCents: -1)])
        }
    }

    @Test func classeEDataExtremaSeguindoPrioridadeDePolitica() throws {
        let policy = SourceValidityPolicy.syntheticExample
        // Referência fiscal ou classe sem critério sempre retornam missingPolicy,
        // inclusive com data futura, moeda estrangeira ou data da fonte inválida.
        let futureTax = source("irpf", .taxReference, asOf: "2026-12-20")
        #expect(policy.evaluate(futureTax, on: "2026-12-17") == .missingPolicy)
        let eurTax = source("irpf-eur", .taxReference, currency: "EUR", asOf: "2026-12-17")
        #expect(policy.evaluate(eurTax, on: "2026-12-17") == .missingPolicy)
        let badDateUnclassified = source("sem-classe", .unclassified, asOf: "2026-02-29")
        #expect(policy.evaluate(badDateUnclassified, on: "2026-12-17") == .missingPolicy)
        #expect(policy.evaluate(eurTax, on: "2026-02-29") == .invalidDate)

        // Prazo que extrapola 9999-12-31 com validThrough na data limite permanece válido.
        let maxDay = source("fim", .bankAccount, asOf: "9999-12-31", validThrough: "9999-12-31")
        #expect(policy.evaluate(maxDay, on: "9999-12-31") == .valid(ageDays: 0, expiresOn: "9999-12-31"))
        #expect(SourceValidityPolicy.addingCivilDays(-4_000_000, to: "1994-07-01") == nil)

        // Classe debt com kind asset (e vice-versa) é rejeitada antes de somar ou validar passivos.
        #expect(throws: ScopedClosing.Problem.inconsistentSourceClass) {
            try closing([source("d1", .debt, kind: .asset, cents: 1_000)], liabilities: .confirmedNone)
        }
        #expect(throws: ScopedClosing.Problem.inconsistentSourceClass) {
            try closing([source("d2", .bankAccount, kind: .debt, cents: 1_000)], liabilities: .declared)
        }
    }

    private func pair(before: [ScopedSource], after: [ScopedSource]) throws -> ClosingScopeComparison {
        try ClosingScopeComparison(before: try closing("2026-12-10", before), after: try closing(after))
    }

    private func base(_ id: String = "conta", _ cls: SourceClass = .bankAccount, currency: String = "BRL",
                      cents: Int64 = 1_000, asOf: String) -> ScopedSource {
        source(id, cls, currency: currency, cents: cents, asOf: asOf)
    }

    @Test func inclusaoDeContaAntigaBloqueiaPerimetro() throws {
        let result = try pair(
            before: [base(asOf: "2026-12-10")],
            after: [base(cents: 1_500, asOf: "2026-12-17"), base("antiga", cents: 9_000, asOf: "2026-12-17")])
        #expect(result.status == .blockedByPerimeterChange)
        #expect(result.perimeterChanged)
        #expect(result.perimeterChanges.map(\.kind) == [.added])
        #expect(result.perimeterChanges[0].id == "antiga")
        #expect(result.economicDeltaByCurrency == nil)
        #expect(result.before.completeTotalByCurrency == ["BRL": 1_000])
        #expect(result.after.completeTotalByCurrency == ["BRL": 10_500])
        #expect(result.commonBase?.includedSourceIDs == ["conta"])
        #expect(result.commonBase?.deltaByCurrency == ["BRL": 500])
        #expect(result.commonBase?.excludedChanges == result.perimeterChanges)
    }

    @Test func remocaoDeBemBloqueiaPerimetro() throws {
        let result = try pair(
            before: [base(asOf: "2026-12-10"), base("bem", .physicalAsset, cents: 5_000, asOf: "2026-12-10")],
            after: [base(asOf: "2026-12-17")])
        #expect(result.status == .blockedByPerimeterChange)
        #expect(result.perimeterChanges.map(\.kind) == [.removed])
        #expect(result.economicDeltaByCurrency == nil)
        #expect(result.commonBase?.deltaByCurrency == ["BRL": 0])
    }

    @Test func mudancaDeMoedaOuClasseEReclassificacao() throws {
        let currency = try pair(before: [base(asOf: "2026-12-10"), base("x", asOf: "2026-12-10")],
                                after: [base(asOf: "2026-12-17"), base("x", currency: "USD", asOf: "2026-12-17")])
        #expect(currency.status == .blockedByPerimeterChange)
        #expect(currency.perimeterChanges.map(\.kind) == [.reclassified])
        #expect(currency.commonBase?.includedSourceIDs == ["conta"])
        #expect(currency.economicDeltaByCurrency == nil)

        let cls = try pair(before: [base("x", .bankAccount, asOf: "2026-12-10")],
                           after: [base("x", .brokeragePosition, asOf: "2026-12-17")])
        #expect(cls.perimeterChanges.map(\.kind) == [.reclassified])
        #expect(cls.commonBase == nil)
        #expect(cls.status == .blockedByPerimeterChange)
    }

    @Test func cronologiaETitularInvalidos() throws {
        let a = try closing("2026-12-10", [source(asOf: "2026-12-10")])
        let b = try closing("2026-12-17", [source()])
        #expect(throws: ClosingScopeComparison.Problem.invalidChronology) { try ClosingScopeComparison(before: b, after: a) }
        #expect(throws: ClosingScopeComparison.Problem.invalidChronology) { try ClosingScopeComparison(before: a, after: a) }
        let other = try ScopedClosing(date: "2026-12-17", owner: "outro", version: "v1",
                                      sources: [source(owner: "outro")], liabilities: .confirmedNone,
                                      policy: .syntheticExample)
        #expect(throws: ClosingScopeComparison.Problem.ownerMismatch) { try ClosingScopeComparison(before: a, after: other) }
    }

    @Test func comparavelComDeltasExatosPorMoeda() throws {
        let result = try pair(
            before: [base(cents: 1_000, asOf: "2026-12-10"), base("usd", currency: "USD", cents: 500, asOf: "2026-12-10")],
            after: [base(cents: 1_250, asOf: "2026-12-17"), base("usd", currency: "USD", cents: 450, asOf: "2026-12-17")])
        #expect(result.status == .comparable)
        #expect(!result.perimeterChanged)
        #expect(result.economicDeltaByCurrency == ["BRL": 250, "USD": -50])
        #expect(result.commonBase == nil)
    }

    @Test func coberturaTemPrioridadeEPreservaFechamentos() throws {
        let result = try pair(
            before: [base(asOf: "2026-12-10")],
            after: [base(asOf: "2026-12-17"), base("antiga", asOf: "2026-12-01")])
        #expect(result.status == .blockedByCoverage)
        #expect(result.perimeterChanges.map(\.kind) == [.added])
        #expect(result.commonBase == nil && result.economicDeltaByCurrency == nil)
        #expect(result.after.declaredCount == 2 && result.after.validCount == 1)
        #expect(result.before.isComplete)
    }

    @Test func divergenciaNaBaseComumImpedePrevisao() throws {
        let before = try closing("2026-12-10", [base(asOf: "2026-12-10")])
        let after = try closing([base(cents: 1_500, asOf: "2026-12-17"), base("nova", asOf: "2026-12-17")])
        let result = try ClosingScopeComparison(
            before: before, after: after,
            afterReference: [.init(id: "conta", currency: "BRL", signedCents: 1_000),
                             .init(id: "nova", currency: "BRL", signedCents: 1_000)])
        #expect(result.status == .blockedByPerimeterChange)
        #expect(result.commonBase == nil)
    }
}

@Suite("Exemplo sintético de validade e perímetro")
struct ScopeValidityExampleTests {
    @Test func padraoEComparavel() throws {
        let result = try ScopeValidityExample().build()
        #expect(result.status == .comparable)
        #expect(result.before.date == "2026-12-10" && result.after.date == "2026-12-17")
        #expect(result.economicDeltaByCurrency == ["BRL": 15_000, "USD": 0])
        #expect(result.after.validCount == 5 && result.after.declaredCount == 5)
        #expect(result.beforeDiscrepancies.isEmpty && result.afterDiscrepancies.isEmpty)
    }

    @Test func avancarOFechamentoExpiraContasEMantemBemFisico() throws {
        let day1 = try ScopeValidityExample(closingDayOffset: 1).build()
        #expect(day1.status == .comparable)
        let day2 = try ScopeValidityExample(closingDayOffset: 2).build()
        #expect(day2.after.date == "2026-12-19")
        #expect(day2.status == .blockedByCoverage)
        #expect(day2.after.completeTotalByCurrency == nil)
        let states = Dictionary(uniqueKeysWithValues: day2.after.evaluated.map { ($0.id, $0.state) })
        #expect(states["conta-corrente-brl"] == .expired(reason: "Validade encerrada em 18/12/2026"))
        #expect(states["bem-fisico-brl"]?.isValid == true)
        #expect(day2.after.validCount == 1 && day2.after.declaredCount == 5)
        let day15 = try ScopeValidityExample(closingDayOffset: 15).build()
        #expect(day15.after.evaluated.first { $0.id == "bem-fisico-brl" }?.state
                == .expired(reason: "Validade encerrada em 31/12/2026"))
        #expect(throws: ScopedClosing.Problem.invalidDate) { try ScopeValidityExample(closingDayOffset: -4_000_001).build() }
    }

    @Test func contaAntigaBloqueiaPerimetroComBaseComumConsultiva() throws {
        let result = try ScopeValidityExample(includeOldAccountInAfter: true).build()
        #expect(result.status == .blockedByPerimeterChange)
        #expect(result.perimeterChanges.map(\.id) == ["conta-antiga-brl"])
        #expect(result.economicDeltaByCurrency == nil)
        #expect(result.after.completeTotalByCurrency?["BRL"] == 545_000)
        #expect(result.commonBase?.deltaByCurrency == ["BRL": 15_000, "USD": 0])
        #expect(result.commonBase?.includedSourceIDs.count == 5)
    }

    @Test func semPoliticaDoBemFisicoSuspendeTotal() throws {
        let result = try ScopeValidityExample(dropPhysicalAssetPolicy: true).build()
        #expect(result.status == .blockedByCoverage)
        let bem = result.after.evaluated.first { $0.id == "bem-fisico-brl" }
        #expect(bem?.state == .missingPolicy)
        #expect(result.after.completeTotalByCurrency == nil)
        #expect(result.after.knownSubtotalByCurrency["BRL"] == 395_000)
        #expect(result.economicDeltaByCurrency == nil)
    }

    @Test func compensacaoDeDezReaisGeraDuasDivergencias() throws {
        let result = try ScopeValidityExample(simulateOffsettingMismatch: true).build()
        #expect(result.after.completeTotalByCurrency == (try ScopeValidityExample().build()).after.completeTotalByCurrency)
        #expect(result.status == .blockedByReconciliation)
        #expect(result.afterDiscrepancies.count == 2)
        #expect(result.afterDiscrepancies.map(\.deltaCents) == [1_000, -1_000])
        #expect(result.economicDeltaByCurrency == nil)
    }

    @Test func referenciaFiscalNuncaEntraComoPrecoAtual() throws {
        let result = try ScopeValidityExample(includeTaxReferenceSource: true).build()
        #expect(result.status == .blockedByCoverage)
        let tax = result.after.evaluated.first { $0.id == "irpf-referencia" }
        #expect(tax?.state == .missingPolicy)
        #expect(tax?.signedCents == nil)
        #expect(result.after.knownSubtotalByCurrency["BRL"] == 495_000)
        #expect(result.before.completeTotalByCurrency == nil)
    }
}
