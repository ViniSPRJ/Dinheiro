import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Valores sintéticos. Todas as entradas monetárias são precisas até duas casas
// decimais e vêm de string, nunca de literal de ponto flutuante.
// A meta de reserva é monthly × goalMonths; months é available / monthly sem
// arredondamento; progress é limitado a 0...1.
private let limiteDeCentavos = d("70368744177664.00")   // 2^46, excluído
private let epsilon = Decimal(sign: .plus, exponent: -15, significand: 1)

private func d(_ texto: String) -> Decimal {
    Decimal(string: texto)!
}

private func proximo(_ a: Decimal, _ b: Decimal) -> Bool {
    abs(a - b) < epsilon
}

@Test func exemploOitentaMilComQuarentaMilMensalMeta6() throws {
    let cobertura = try #require(
        ReserveCoverage.calculate(
            available: d("80000.00"), monthly: d("40000.00"), goalMonths: 6, complete: true
        )
    )
    #expect(cobertura.months == 2)
    #expect(cobertura.target == d("240000.00"))
    #expect(cobertura.gap == d("160000.00"))
    #expect(proximo(cobertura.progress, Decimal(1) / 3))
}

@Test func mesesNaoSaoArredondados() throws {
    let cobertura = try #require(
        ReserveCoverage.calculate(
            available: d("100.00"), monthly: d("3.00"), goalMonths: 12, complete: true
        )
    )
    #expect(proximo(cobertura.months, d("100.00") / d("3.00")))
    #expect(cobertura.target == d("36.00"))
    #expect(cobertura.gap == 0)
    #expect(cobertura.progress == 1)
}

@Test func semDisponivelTemMesesZeroEProgressoZero() throws {
    let cobertura = try #require(
        ReserveCoverage.calculate(
            available: d("0.00"), monthly: d("40000.00"), goalMonths: 6, complete: true
        )
    )
    #expect(cobertura.months == 0)
    #expect(cobertura.gap == cobertura.target)
    #expect(cobertura.progress == 0)
}

@Test func exatamenteNaMetaZeraLacunaELimitaProgresso() throws {
    let cobertura = try #require(
        ReserveCoverage.calculate(
            available: d("240000.00"), monthly: d("40000.00"), goalMonths: 6, complete: true
        )
    )
    #expect(cobertura.months == 6)
    #expect(cobertura.target == d("240000.00"))
    #expect(cobertura.gap == 0)
    #expect(cobertura.progress == 1)
}

@Test func acimaDaMetaNaoCriaLacunaNegativaNemPassaDeUm() throws {
    let cobertura = try #require(
        ReserveCoverage.calculate(
            available: d("300000.00"), monthly: d("40000.00"), goalMonths: 6, complete: true
        )
    )
    #expect(cobertura.months == d("7.5"))
    #expect(cobertura.gap == 0)
    #expect(cobertura.progress == 1)
}

@Test func centavoMinimoEAceito() throws {
    let cobertura = try #require(
        ReserveCoverage.calculate(
            available: d("0.01"), monthly: d("0.01"), goalMonths: 1, complete: true
        )
    )
    #expect(cobertura.months == 1)
    #expect(cobertura.target == d("0.01"))
    #expect(cobertura.gap == 0)
    #expect(cobertura.progress == 1)
}

@Test(arguments: [1, 24])
func limitesDeMesesDeMetaSaoAceitos(meses: Int) throws {
    let cobertura = try #require(
        ReserveCoverage.calculate(
            available: d("10000.00"), monthly: d("1000.00"), goalMonths: meses, complete: true
        )
    )
    #expect(cobertura.target == Decimal(meses) * d("1000.00"))
}

@Test(arguments: [0, 25, -1])
func metaForaDeUmAVinteQuatroNaoCalcula(meses: Int) {
    #expect(
        ReserveCoverage.calculate(
            available: d("80000.00"), monthly: d("40000.00"), goalMonths: meses, complete: true
        ) == nil
    )
}

@Test func dadosIncompletosNaoCalculam() {
    #expect(
        ReserveCoverage.calculate(
            available: d("80000.00"), monthly: d("40000.00"), goalMonths: 6, complete: false
        ) == nil
    )
}

@Test func disponivelNegativoNaoCalcula() {
    #expect(
        ReserveCoverage.calculate(
            available: d("-1.00"), monthly: d("40000.00"), goalMonths: 6, complete: true
        ) == nil
    )
    #expect(
        ReserveCoverage.calculate(
            available: d("-0.01"), monthly: d("40000.00"), goalMonths: 6, complete: true
        ) == nil
    )
}

@Test func mensalZeroOuNegativoNaoCalcula() {
    #expect(
        ReserveCoverage.calculate(
            available: d("80000.00"), monthly: d("0.00"), goalMonths: 6, complete: true
        ) == nil
    )
    #expect(
        ReserveCoverage.calculate(
            available: d("80000.00"), monthly: d("-40000.00"), goalMonths: 6, complete: true
        ) == nil
    )
}

@Test func fracaoDeCentavoNaoCalcula() {
    #expect(
        ReserveCoverage.calculate(
            available: d("0.001"), monthly: d("40000.00"), goalMonths: 6, complete: true
        ) == nil
    )
    #expect(
        ReserveCoverage.calculate(
            available: d("80000.00"), monthly: d("0.005"), goalMonths: 6, complete: true
        ) == nil
    )
}

@Test func limiteDe2Elevado46ExcluiMasAceitaOAnterior() {
    let anterior = d("70368744177663.99")
    #expect(
        ReserveCoverage.calculate(
            available: anterior, monthly: d("1.00"), goalMonths: 1, complete: true
        ) != nil
    )
    #expect(
        ReserveCoverage.calculate(
            available: limiteDeCentavos, monthly: d("1.00"), goalMonths: 1, complete: true
        ) == nil
    )
    #expect(
        ReserveCoverage.calculate(
            available: d("1.00"), monthly: limiteDeCentavos, goalMonths: 1, complete: true
        ) == nil
    )
    #expect(
        ReserveCoverage.calculate(
            available: d("1.00"), monthly: anterior, goalMonths: 1, complete: true
        ) != nil
    )
}

@Test func gapENaoNegativoEProgressoFicaEntreZeroEUm() throws {
    let disponiveis: [Decimal] = [
        d("0.00"), d("0.01"), d("1.00"), d("99.00"), d("239999.99"),
        d("240000.00"), d("240000.01"), d("300000.00"),
    ]
    for disponivel in disponiveis {
        let cobertura = try #require(
            ReserveCoverage.calculate(
                available: disponivel, monthly: d("40000.00"), goalMonths: 6, complete: true
            )
        )
        #expect(cobertura.gap >= 0)
        #expect(cobertura.progress >= 0)
        #expect(cobertura.progress <= 1)
        #expect(cobertura.months >= 0)
    }
}

@Test func reservaConvertidaPreservaCobertura() throws {
    let usd = try #require(ReserveCoverage.calculate(available: 16_000, monthly: 8_000, goalMonths: 6, complete: true))
    #expect(usd.months == 2)
    #expect(usd.target == 48_000)
    #expect(usd.gap == 32_000)
    #expect(usd.progress == Decimal(1) / 3)
    #expect(ReserveCoverage.calculate(available: .nan, monthly: 1, goalMonths: 1, complete: true) == nil)
}

@Test func mediaFracionariaNaoInvalidaHistoricoCompleto() throws {
    let budget = try #require(ReserveCoverage.monthlyBudget([38_000, 40_000, d("42000.01")]))
    #expect(budget == d("40000.01"))
    let value = try #require(ReserveCoverage.calculate(available: 80_000, monthly: budget, goalMonths: 6, complete: true))
    #expect(value.gap == d("160000.06"))
    #expect(ReserveCoverage.monthlyBudget([38_000, 40_000, 42_000]) == 40_000)
    #expect(ReserveCoverage.monthlyBudget([]) == nil)
    #expect(ReserveCoverage.monthlyBudget([0, 0]) == nil)
    #expect(ReserveCoverage.monthlyBudget([1, -1, 3]) == nil)
    #expect(ReserveCoverage.monthlyBudget([1, d("0.001")]) == nil)
}
