import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: WeeklyBreakdown.make explica a variação de uma semana com os
// fluxos de origem BRL: entrada e gasto não negativos, rendimento assinado,
// todos em centavos exatos. Exige USD inalterado entre os pontos e a variação
// BRL igual a entrada + rendimento - gasto; reusa ClosingChange.compare, que
// barra moeda, datas e taxas inválidas. Em USD as parcelas convertem pela
// taxa final com .plain em duas casas, e adjustment é o resíduo
// change.change - inflow - earnings + spending - change.fx.

/// Ponto de fechamento com valores textuais, como chegam do servidor.
private func ponto(_ date: String, _ brl: String, _ usd: String, _ rate: String?) -> ClosingPoint {
    ClosingPoint(
        date: date,
        brl: Decimal(string: brl)!,
        usd: Decimal(string: usd)!,
        rate: rate.map { Decimal(string: $0)! }
    )
}

// MARK: - Exemplo sintético

@Test func decomposicaoSemanalEmBRL() throws {
    let inicio = ponto("2026-06-30", "800.00", "100.00", "5.00")
    let fim = ponto("2026-07-31", "900.00", "100.00", "5.20")
    let quebra = try #require(WeeklyBreakdown.make(inicio, fim, currency: "BRL",
                                                    inflow: Decimal(150), earnings: Decimal(0),
                                                    spending: Decimal(50)))
    #expect(quebra.change.before == Decimal(string: "1300.00"))
    #expect(quebra.change.after == Decimal(string: "1420.00"))
    #expect(quebra.change.change == Decimal(string: "120.00"))
    #expect(quebra.change.balance == Decimal(string: "100.00"))
    #expect(quebra.change.fx == Decimal(string: "20.00"))
    // Em BRL as parcelas são a própria entrada de origem.
    #expect(quebra.inflow == Decimal(150))
    #expect(quebra.earnings == Decimal(0))
    #expect(quebra.spending == Decimal(50))
    // 120 - 150 - 0 + 50 - 20 = 0: os fluxos explicam a variação inteira.
    #expect(quebra.adjustment == Decimal(0))
}

@Test func exemploSinteticoEmUSDConverteParcelas() throws {
    let inicio = ponto("2026-06-30", "800.00", "100.00", "5.00")
    let fim = ponto("2026-07-31", "900.00", "100.00", "5.20")
    let quebra = try #require(WeeklyBreakdown.make(inicio, fim, currency: "USD",
                                                    inflow: Decimal(150), earnings: Decimal(0),
                                                    spending: Decimal(50)))
    // 150/5.20 = 28.85 e 50/5.20 = 9.62, .plain em duas casas.
    #expect(quebra.inflow == Decimal(string: "28.85"))
    #expect(quebra.earnings == Decimal(0))
    #expect(quebra.spending == Decimal(string: "9.62"))
    #expect(quebra.change.change == Decimal(string: "13.08"))
    #expect(quebra.change.fx == Decimal(string: "-6.15"))
    // 13.08 - 28.85 - 0 + 9.62 + 6.15 = 0.
    #expect(quebra.adjustment == Decimal(0))
}

// MARK: - Resíduo de centavos

@Test func residueDeCentavosFicaNoAdjustment() throws {
    // 807 - 800 = 7 de entrada; 7/5.20 = 1.35 e 807/5.20 = 155.19 não fecham
    // exatos: a conversão em USD deixa resíduo de -0.01 no adjustment.
    let inicio = ponto("2026-06-30", "800.00", "100.00", "5.00")
    let fim = ponto("2026-07-31", "807.00", "100.00", "5.20")
    let quebra = try #require(WeeklyBreakdown.make(inicio, fim, currency: "USD",
                                                    inflow: Decimal(7), earnings: Decimal(0),
                                                    spending: Decimal(0)))
    #expect(quebra.inflow == Decimal(string: "1.35"))
    #expect(quebra.change.change == Decimal(string: "-4.81"))
    #expect(quebra.adjustment == Decimal(string: "-0.01"))
}

// MARK: - Rendimento assinado

@Test func rendimentoAssinadoPassa() throws {
    // Perda de 50 no BRL com USD parado: earnings negativo é aceito e a
    // equação 750 - 800 = 0 + (-50) - 0 fecha.
    let inicio = ponto("2026-06-30", "800.00", "100.00", "5.00")
    let fim = ponto("2026-07-31", "750.00", "100.00", "5.20")
    let quebra = try #require(WeeklyBreakdown.make(inicio, fim, currency: "BRL",
                                                    inflow: Decimal(0), earnings: Decimal(-50),
                                                    spending: Decimal(0)))
    #expect(quebra.earnings == Decimal(-50))
    #expect(quebra.change.change == Decimal(-30))
    #expect(quebra.adjustment == Decimal(0))
}

// MARK: - Negativos

@Test func usdAlteradoNaoFecha() {
    let inicio = ponto("2026-06-30", "800.00", "100.00", "5.00")
    let fim = ponto("2026-07-31", "900.00", "110.00", "5.20")
    #expect(WeeklyBreakdown.make(inicio, fim, currency: "BRL", inflow: Decimal(150),
                                 earnings: Decimal(0), spending: Decimal(50)) == nil)
}

@Test func equacaoBRLDivergenteNaoFecha() {
    let inicio = ponto("2026-06-30", "800.00", "100.00", "5.00")
    // Variação de 101 contra 150 + 0 - 50 = 100.
    let fim = ponto("2026-07-31", "901.00", "100.00", "5.20")
    #expect(WeeklyBreakdown.make(inicio, fim, currency: "BRL", inflow: Decimal(150),
                                 earnings: Decimal(0), spending: Decimal(50)) == nil)
}

@Test func fluxoNegativoNaoFecha() {
    let inicio = ponto("2026-06-30", "800.00", "100.00", "5.00")
    // A equação até fecha (799 - 800 = -1), mas entrada negativa é recusada.
    let queda = ponto("2026-07-31", "799.00", "100.00", "5.20")
    #expect(WeeklyBreakdown.make(inicio, queda, currency: "BRL", inflow: Decimal(-1),
                                 earnings: Decimal(0), spending: Decimal(0)) == nil)
    // Idem gasto negativo: 801 - 800 = 1 = 0 + 0 - (-1).
    let alta = ponto("2026-07-31", "801.00", "100.00", "5.20")
    #expect(WeeklyBreakdown.make(inicio, alta, currency: "BRL", inflow: Decimal(0),
                                 earnings: Decimal(0), spending: Decimal(-1)) == nil)
}

@Test func fracaoDeCentavoNaoFecha() {
    let inicio = ponto("2026-06-30", "800.00", "100.00", "5.00")
    let fim = ponto("2026-07-31", "900.00", "100.00", "5.20")
    // 150.005 + 0 - 50.005 fecha a variação, mas não é centavo exato.
    #expect(WeeklyBreakdown.make(inicio, fim, currency: "BRL",
                                 inflow: Decimal(string: "150.005")!,
                                 earnings: Decimal(0),
                                 spending: Decimal(string: "50.005")!) == nil)
}

@Test func moedaInvalidaNaoFecha() {
    let inicio = ponto("2026-06-30", "800.00", "100.00", "5.00")
    let fim = ponto("2026-07-31", "900.00", "100.00", "5.20")
    for moeda in ["EUR", ""] {
        #expect(WeeklyBreakdown.make(inicio, fim, currency: moeda, inflow: Decimal(150),
                                     earnings: Decimal(0), spending: Decimal(50)) == nil)
    }
}

@Test func taxaInvalidaNaoFecha() {
    let inicio = ponto("2026-06-30", "800.00", "100.00", "5.00")
    let semTaxa = ponto("2026-07-31", "900.00", "100.00", nil)
    #expect(WeeklyBreakdown.make(inicio, semTaxa, currency: "BRL", inflow: Decimal(150),
                                 earnings: Decimal(0), spending: Decimal(50)) == nil)
    let zero = ponto("2026-07-31", "900.00", "100.00", "0")
    #expect(WeeklyBreakdown.make(inicio, zero, currency: "BRL", inflow: Decimal(150),
                                 earnings: Decimal(0), spending: Decimal(50)) == nil)
    let negativa = ponto("2026-07-31", "900.00", "100.00", "-1")
    #expect(WeeklyBreakdown.make(inicio, negativa, currency: "BRL", inflow: Decimal(150),
                                 earnings: Decimal(0), spending: Decimal(50)) == nil)
}

@Test func datasForaDeOrdemNaoComparam() {
    let primeiro = ponto("2026-06-30", "800.00", "100.00", "5.00")
    let depois = ponto("2026-07-31", "900.00", "100.00", "5.20")
    // Invertidas ou no mesmo dia, ClosingChange.compare barra.
    #expect(WeeklyBreakdown.make(depois, primeiro, currency: "BRL", inflow: Decimal(150),
                                 earnings: Decimal(0), spending: Decimal(50)) == nil)
    #expect(WeeklyBreakdown.make(primeiro, primeiro, currency: "BRL", inflow: Decimal(0),
                                 earnings: Decimal(0), spending: Decimal(0)) == nil)
}
