import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: GoalAlertEvidence.init(plan: GoalSimulation, complete: Bool), sem
// throws. Verdict: incomplete, uncertain, shortfall ou covered. Sem dados
// completos, erro de project(), sem datas ou sem faixa = incomplete com
// minimumGap e result nil, somente com cobertura completa a meta atingida (.reached) = covered.
// Com dados completos: .uncertain = uncertain; .covered ou .reached =
// covered; .shortfall = shortfall com minimumGap = target - último high.
// minimumGap é nil em todo verdict que não seja shortfall.

/// Plano sintético em BRL: reserva 100, meta por parâmetro, 6 datas de
/// 2026-02-28 a 2026-07-31 (dia 31, ajustado ao fim de mês).
private func plano(target: Decimal = 1000, balance: Decimal = 100, monthly: Decimal = 100,
                   low: Decimal? = 30, high: Decimal? = 400,
                   deadline: String = "2026-07-31") -> GoalSimulation {
    GoalSimulation(goalID: "meta", currency: "BRL", target: target,
                   reserve: .init(id: "fundo", currency: "BRL", balance: balance, linkedGoals: ["meta"]),
                   asOf: "2026-01-31", deadline: deadline, day: 31, monthly: monthly, low: low, high: high)
}

// MARK: - Dados incompletos

@Test func planIncompletoSemEvidencia() {
    // A faixa 30/400 até fecharia em uncertain, mas sem dados completos não há veredito.
    let evidencia = GoalAlertEvidence(plan: plano(), complete: false)
    #expect(evidencia.verdict == .incomplete)
    #expect(evidencia.minimumGap == nil)
    #expect(evidencia.result == nil)
}

@Test func reservaNaoConfirmadaNaoResolveAlerta() {
    // Sem cobertura, nem o saldo aparente da reserva está confirmado.
    let evidencia = GoalAlertEvidence(plan: plano(target: 100, balance: 200), complete: false)
    #expect(evidencia.verdict == .incomplete)
    #expect(evidencia.minimumGap == nil)
    #expect(evidencia.result == nil)
}

@Test func erroDeProjecaoViraIncomplete() {
    // Moeda divergente da reserva: project() lança, e init não pode lançar.
    let invalido = GoalSimulation(goalID: "meta", currency: "EUR", target: 1000,
                                  reserve: .init(id: "fundo", currency: "BRL", balance: 100,
                                                 linkedGoals: ["meta"]),
                                  asOf: "2026-01-31", deadline: "2026-07-31", day: 31, monthly: 100)
    for complete in [true, false] {
        let evidencia = GoalAlertEvidence(plan: invalido, complete: complete)
        #expect(evidencia.verdict == .incomplete)
        #expect(evidencia.minimumGap == nil)
        #expect(evidencia.result == nil)
    }
}

@Test func semDatasViraIncomplete() {
    // Deadline igual a asOf: nenhuma data restante, sem projeção possível.
    let evidencia = GoalAlertEvidence(plan: plano(deadline: "2026-01-31"), complete: true)
    #expect(evidencia.verdict == .incomplete)
    #expect(evidencia.minimumGap == nil)
    #expect(evidencia.result == nil)
}

@Test func semFaixaViraIncomplete() {
    // Sem low/high não há banda: project() devolve .baseOnly, sem veredito.
    let evidencia = GoalAlertEvidence(plan: plano(low: nil, high: nil), complete: true)
    #expect(evidencia.verdict == .incomplete)
    #expect(evidencia.minimumGap == nil)
    #expect(evidencia.result == nil)
}

// MARK: - Vereditos com dados completos

@Test func incertezaViraUncertain() {
    // Faixa 30/400: último ponto vai de 280 a 2500 contra a meta 1000.
    let evidencia = GoalAlertEvidence(plan: plano(), complete: true)
    #expect(evidencia.verdict == .uncertain)
    #expect(evidencia.minimumGap == nil)
    #expect(evidencia.result?.status == .uncertain)
}

@Test func coberturaDaFaixaViraCovered() {
    // Faixa 400/500 com monthly 400: o piso já cobre a meta 1000 no último ponto.
    let evidencia = GoalAlertEvidence(plan: plano(monthly: 400, low: 400, high: 500), complete: true)
    #expect(evidencia.verdict == .covered)
    #expect(evidencia.minimumGap == nil)
    #expect(evidencia.result?.status == .covered)
}

@Test func metaAtingidaViraCovered() {
    let evidencia = GoalAlertEvidence(plan: plano(target: 100, balance: 200), complete: true)
    #expect(evidencia.verdict == .covered)
    #expect(evidencia.minimumGap == nil)
    #expect(evidencia.result?.status == .reached)
}

@Test func faltaViraShortfallComMinimumGap() {
    // Meta 3000 com faixa 30/400: o teto fecha em 2500, faltam 500.
    let evidencia = GoalAlertEvidence(plan: plano(target: 3000), complete: true)
    #expect(evidencia.verdict == .shortfall)
    #expect(evidencia.result?.status == .shortfall)
    #expect(evidencia.result?.points.last?.high == 2500)
    #expect(evidencia.minimumGap == 500)
}
