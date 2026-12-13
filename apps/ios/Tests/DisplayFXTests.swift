import Foundation

import Testing

#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

@Suite
struct DisplayFXTests {

    // MARK: - Helpers

    private func d(_ s: String) -> Decimal {
        Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))!
    }

    private let taxa5 = DisplayFX(code: "USD", rate: 5)
    private let reais = DisplayFX(code: "BRL", rate: 5)

    // MARK: - Conversão com taxa 5, nos dois sentidos

    @Test("BRL -> USD com taxa 5 divide pela taxa")
    func brlParaUsd() {
        #expect(taxa5.convert(d("100"), from: "BRL") == d("20"))
        #expect(taxa5.convert(d("50"), from: "BRL") == d("10"))
    }

    @Test("USD -> BRL com taxa 5 multiplica pela taxa")
    func usdParaBrl() {
        #expect(reais.convert(d("20"), from: "USD") == d("100"))
        #expect(reais.convert(d("10"), from: "USD") == d("50"))
    }

    // MARK: - Negativos e zero

    @Test("Valores negativos preservam o sinal nos dois sentidos")
    func negativos() {
        #expect(taxa5.convert(d("-50"), from: "BRL") == d("-10"))
        #expect(reais.convert(d("-10"), from: "USD") == d("-50"))
    }

    @Test("Zero converte para zero nos dois sentidos")
    func zero() {
        #expect(taxa5.convert(0, from: "BRL") == 0)
        #expect(reais.convert(0, from: "USD") == 0)
    }

    // MARK: - Mesma moeda, sem taxa

    @Test("Mesma moeda devolve o valor mesmo sem taxa")
    func mesmaMoedaSemTaxa() {
        let semTaxaUSD = DisplayFX(code: "USD", rate: nil)
        let semTaxaBRL = DisplayFX(code: "BRL", rate: nil)
        #expect(semTaxaUSD.convert(d("10"), from: "USD") == d("10"))
        #expect(semTaxaBRL.convert(d("10"), from: "BRL") == d("10"))
    }

    // MARK: - Taxa ausente, zero ou negativa

    @Test("Taxa ausente invalida conversão entre moedas distintas")
    func taxaAusente() {
        let fx = DisplayFX(code: "USD", rate: nil)
        #expect(fx.convert(d("10"), from: "BRL") == nil)
    }

    @Test("Taxa zero invalida conversão entre moedas distintas")
    func taxaZero() {
        let fx = DisplayFX(code: "USD", rate: 0)
        #expect(fx.convert(d("10"), from: "BRL") == nil)
    }

    @Test("Taxa negativa invalida conversão entre moedas distintas")
    func taxaNegativa() {
        let fx = DisplayFX(code: "USD", rate: -5)
        #expect(fx.convert(d("10"), from: "BRL") == nil)
    }

    // MARK: - Moeda desconhecida

    @Test("EUR não é conversível")
    func eurDesconhecido() {
        #expect(taxa5.convert(d("10"), from: "EUR") == nil)
    }

    // MARK: - Sem arredondamento intermediário (0.01 / 5)

    @Test("0.01 BRL / 5 preserva 0.002 exato, sem arredondamento")
    func precisaoFracionaria() {
        #expect(taxa5.convert(d("0.01"), from: "BRL") == d("0.002"))
        #expect(reais.convert(d("0.01"), from: "USD") == d("0.05"))
    }

    // MARK: - Totais de portfólio nas duas moedas

    @Test("Total de 100 reais e 20 dólares em USD é 40")
    func totalEmUSD() {
        let totalUSD = taxa5.convert(d("100"), from: "BRL")! + taxa5.convert(d("20"), from: "USD")!
        #expect(totalUSD == d("40"))
    }

    @Test("Total de 100 reais e 20 dólares em BRL é 200")
    func totalEmBRL() {
        let totalBRL = d("100") + reais.convert(d("20"), from: "USD")!
        #expect(totalBRL == d("200"))
    }
}
@Test func referenceDateWindowUsesSaoPaulo() throws {
    let now = try Date.ISO8601FormatStyle().parse("2026-01-10T01:00:00Z")
    func usable(_ date: String, _ rate: Decimal = 5) -> Bool {
        PTAX(date: date, rate: Money(rate)).usable(at: now)
    }
    #expect(usable("2026-01-09"))
    #expect(usable("2026-01-02"))
    #expect(!usable("2026-01-01"))
    #expect(!usable("2026-01-10"))
    #expect(!usable("2025-02-29"))
    #expect(!usable("2026-01-09", 0))
}

@Test func totalsDoNotUseNominalSumsOrPartialAmounts() throws {
    let brl = DisplayFX(code: "BRL", rate: nil)
    let mixed = CurrencyPair(BRL: Money(100), USD: Money(20))
    #expect(mixed.value(in: brl) == nil)
    #expect(CurrencyPair(BRL: Money(100), USD: Money(0)).value(in: brl) == 100)
    #expect(mixed.value(in: DisplayFX(code: "USD", rate: 5)) == 40)
    let json = #"{"investments":[{"id":"a","name":"A","totalInvested":"100","acquisitionCurrency":"BRL"},{"id":"b","name":"B","totalInvested":"20","acquisitionCurrency":"USD"}],"totalInvested":120}"#
    let investments = try JSONDecoder().decode(PortfolioDTO.self, from: Data(json.utf8))
    #expect(investments.cost(in: brl) == nil)
    #expect(investments.cost(in: DisplayFX(code: "USD", rate: 5)) == 40)
    let legacy = json.replacingOccurrences(of: "acquisitionCurrency", with: "ignored")
    let unknown = try JSONDecoder().decode(PortfolioDTO.self, from: Data(legacy.utf8))
    #expect(unknown.cost(in: DisplayFX(code: "BRL", rate: 5)) == nil)
}

@Test func chartRequiresCurrencyAndUniqueMonths() throws {
    let fx = DisplayFX(code: "USD", rate: 5)
    let pair = CurrencyPair(BRL: Money(100), USD: Money(20))
    let month = CurrencyFlow.Month(month: "2026-01", income: pair, expenses: pair)
    let incomplete = CurrencyFlow.Month(month: "2026-02", income: pair, expenses: nil)
    #expect(CurrencyFlow(months: [month]).points(in: fx)?.first?.income.value == 40)
    #expect(CurrencyFlow(months: [month, month]).points(in: fx) == nil)
    #expect(CurrencyFlow(months: [incomplete]).points(in: fx) == nil)
}

@Test func historicalClosePreservesRequestedCivilDay() throws {
    let instant = try #require(ISO8601DateFormatter().date(from: "2024-03-03T02:55:00Z"))
    let day = PTAXHistory.key(for: instant)
    #expect(day == "2024-03-02")
    func read(_ previous: String?, _ observations: [String] = [], start: String = "2024-03-02") throws -> String? {
        let point = { (key: String) in PTAX(date: key, rate: Money(5)) }
        let history = PTAXHistory(start: start, end: day, observations: observations.map(point),
                                  previous: previous.map(point))
        return try history.observation(for: instant)?.date
    }
    #expect(try read(nil) == nil)
    #expect(try read("2024-03-01") == "2024-03-01")
    #expect(try read("2024-02-29", [day]) == day)
    #expect(throws: APIError.self) { try read("2024-02-23") }
    #expect(throws: APIError.self) { try read(day) }
    #expect(throws: APIError.self) { try read(nil, [day, day]) }
    #expect(throws: APIError.self) { try read(nil, ["2024-03-03"]) }
    #expect(throws: APIError.self) { try read(nil, start: "2024-03-01") }
}
