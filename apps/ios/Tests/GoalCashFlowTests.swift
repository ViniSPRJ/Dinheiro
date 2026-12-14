import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: GoalCashFlow.assess confere o fluxo de caixa informado contra a
// projeção: uma linha por data de points.dropFirst(), sem faltante, extra,
// duplicada, incompleta, de moeda divergente ou fora de BRL/USD, com resíduo
// diferente de zero, valor negativo ou fração de centavo — qualquer desvio
// devolve nil, inclusive quando a projeção não tem datas. free é a renda
// líquida menos as essenciais e discricionárias pagas, os compromissos
// restantes e as outras reservas, mês a mês, sem carregar sobra para frente.
// planned diz se o livre de cada mês cobre a parcela efetiva até meta da
// própria data, e fica nil quando não há parcelas.

// MARK: - Fixtures

private let datas = ["2026-07-20", "2026-08-20", "2026-09-20", "2026-10-20",
                     "2026-11-20", "2026-12-20", "2027-01-20", "2027-02-20"]

private func resultado(_ dates: [String] = datas, parcela: Decimal = 500) -> GoalSimulation.Result {
    try! GoalSimulation(goalID: "g1", currency: "BRL", target: 4000,
        reserve: .init(id: "c1", currency: "BRL", balance: 0, linkedGoals: ["g1"]),
        asOf: "2026-06-30", deadline: dates.last ?? "2026-06-30", day: 20, monthly: parcela).project()
}

/// Mês com livre 800 por padrão (renda 1000, essenciais 200); o restante zera.
private func mes(_ date: String, income: String = "1000.00", essencial: String = "200.00",
                 discricionaria: String = "0.00", compromissos: String = "0.00",
                 reservas: String = "0.00", residual: String = "0.00",
                 completa: Bool = true, moeda: String = "BRL") -> GoalCashFlow.Month {
    GoalCashFlow.Month(
        date: date, currency: moeda,
        income: Decimal(string: income)!,
        essential: Decimal(string: essencial)!,
        discretionary: Decimal(string: discricionaria)!,
        commitments: Decimal(string: compromissos)!,
        reserved: Decimal(string: reservas)!,
        complete: completa, residual: Decimal(string: residual)!)
}

// MARK: - free

@Test func freeDescontaRendaLiquida() {
    let mes = GoalCashFlow.Month(date: "2026-07-20", currency: "BRL",
                                 income: Decimal(1000), essential: Decimal(300),
                                 discretionary: Decimal(200), commitments: Decimal(150),
                                 reserved: Decimal(100), complete: true, residual: Decimal(0))
    #expect(mes.free == Decimal(250))
}

// MARK: - Comparação com as parcelas

@Test func sobraNaoCarregaEntreMeses() throws {
    // 8 datas, livre 800 nas sete primeiras e 400 na última.
    let meses = datas.dropLast().map { mes($0) } + [mes(datas[7], essencial: "600.00")]
    let fluxo = try #require(GoalCashFlow.assess(resultado(), currency: "BRL", months: meses))
    #expect(fluxo.months.map(\.date) == datas)
    #expect(fluxo.months.dropLast().allSatisfy { $0.free == Decimal(800) })
    #expect(fluxo.months.last?.free == Decimal(400))
    // A sobra de 300 das sete primeiras não socorre a última: 400 < 500.
    #expect(fluxo.planned == false)
    #expect(fluxo.required == false)
}

@Test func fluxoCobreTodasAsParcelas() throws {
    let fluxo = try #require(GoalCashFlow.assess(resultado(), currency: "BRL",
                                                 months: datas.map { mes($0) }))
    #expect(fluxo.planned == true)
    #expect(fluxo.required == true)
    #expect(fluxo.months.count == 8)
}

@Test func empateExatoCobre() throws {
    // Livre 400 (renda 1000 - essenciais 200 - compromissos 300 - reservas 100)
    // cobre a parcela 400 sem sobra.
    let meses = datas.map { mes($0, compromissos: "300.00", reservas: "100.00") }
    let fluxo = try #require(GoalCashFlow.assess(resultado(parcela: 400), currency: "BRL",
                                                 months: meses))
    #expect(fluxo.planned == true)
}

@Test func semParcelasPlannedFicaNulo() throws {
    let fluxo = try #require(GoalCashFlow.assess(resultado(parcela: 0),
        currency: "BRL", months: datas.map { mes($0) }))
    #expect(fluxo.planned == nil)
    #expect(fluxo.required == true)
}

@Test func ordenaMesesPorData() throws {
    let embaralhado = datas.map { mes($0) }.reversed()
    let fluxo = try #require(GoalCashFlow.assess(resultado(), currency: "BRL",
                                                 months: Array(embaralhado)))
    #expect(fluxo.months.map(\.date) == datas)
}

// MARK: - Desvios devolvem nil

@Test func faltandoDataDaNil() {
    let meses = datas.dropLast().map { mes($0) } // 7 de 8 datas da projeção
    #expect(GoalCashFlow.assess(resultado(), currency: "BRL", months: meses) == nil)
}

@Test func dataExtraDaNil() {
    var meses = datas.map { mes($0) }
    meses.append(mes("2027-03-20")) // data fora da projeção
    #expect(GoalCashFlow.assess(resultado(), currency: "BRL", months: meses) == nil)
}

@Test func dataDuplicadaDaNil() {
    let meses = datas.map { mes($0) } + [mes(datas[0])] // 9 linhas, uma repetida
    #expect(GoalCashFlow.assess(resultado(), currency: "BRL", months: meses) == nil)
}

@Test func mesIncompletoDaNil() {
    var meses = datas.map { mes($0) }
    meses[3] = mes(datas[3], completa: false)
    #expect(GoalCashFlow.assess(resultado(), currency: "BRL", months: meses) == nil)
}

@Test func moedaDivergenteDaNil() {
    var meses = datas.map { mes($0) }
    meses[0] = mes(datas[0], moeda: "USD")
    #expect(GoalCashFlow.assess(resultado(), currency: "BRL", months: meses) == nil)
}

@Test func moedaForaDoParBrlUsdDaNil() {
    #expect(GoalCashFlow.assess(resultado(), currency: "EUR",
                                months: datas.map { mes($0) }) == nil)
}

@Test func residualDiferenteDeZeroDaNil() {
    var meses = datas.map { mes($0) }
    meses[2] = mes(datas[2], residual: "0.01")
    #expect(GoalCashFlow.assess(resultado(), currency: "BRL", months: meses) == nil)
}

@Test func valoresNegativosDaNil() {
    let resto = datas.dropFirst().map { mes($0) }
    #expect(GoalCashFlow.assess(resultado(), currency: "BRL",
        months: [mes(datas[0], income: "-1.00")] + resto) == nil)
    #expect(GoalCashFlow.assess(resultado(), currency: "BRL",
        months: [mes(datas[0], essencial: "-1.00")] + resto) == nil)
    #expect(GoalCashFlow.assess(resultado(), currency: "BRL",
        months: [mes(datas[0], compromissos: "-0.50")] + resto) == nil)
    #expect(GoalCashFlow.assess(resultado(), currency: "BRL",
        months: [mes(datas[0], reservas: "-0.01")] + resto) == nil)
}

@Test func fracaoDeCentavoDaNil() {
    let resto = datas.dropFirst().map { mes($0) }
    // Livres positivos, mas com meia centésima de sobra nos campos.
    #expect(GoalCashFlow.assess(resultado(), currency: "BRL",
        months: [mes(datas[0], income: "1000.005")] + resto) == nil)
    #expect(GoalCashFlow.assess(resultado(), currency: "BRL",
        months: [mes(datas[0], discricionaria: "0.005")] + resto) == nil)
}

@Test func semDatasDaNil() {
    // points só com o marco inicial: dropFirst() vazio é nil, não fluxo vazio.
    #expect(GoalCashFlow.assess(resultado([]), currency: "BRL", months: []) == nil)
}
