import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: JSONDecoder().decode(WeeklyHistory.self, from: data).validated().
// Raiz before e after; cada lado traz date ISO, version e referenceVersion não
// vazias, brl e usd como texto decimal (saldos líquidos), rate, rateDate e rateVersion
// opcionais juntos ou ausentes, e sources com id, kind (asset/debt/portfolio),
// currency, version, asOf, validThrough e amount texto decimal não negativo.
// change(currency:) devolve ClosingChange só com duas PTAX exatas e válidas.
// A validação exige datas ordenadas, validade incluindo a data, universo comum
// de id/moeda/tipo, ids únicos, soma exata com dívida subtraída e rateDate
// igual à data. Exemplo do PRD: 800/100 a 5 para 900/100 a 5.2. Sem campos
// além dos listados.

/// Fonte da planilha de evidência, com janelas generosas por padrão.
private func fonte(_ id: String, _ kind: String, _ currency: String, _ amount: String,
                   asOf: String = "2026-01-01", validThrough: String = "2026-12-31",
                   version: String = "v-1") -> String {
    "{\"id\":\"\(id)\",\"kind\":\"\(kind)\",\"currency\":\"\(currency)\",\"version\":\"\(version)\","
        + "\"asOf\":\"\(asOf)\",\"validThrough\":\"\(validThrough)\",\"amount\":\"\(amount)\"}"
}

/// Lado do histórico; rate, rateDate e rateVersion só entram juntos.
private func ponto(_ date: String, _ brl: String, _ usd: String, _ sources: [String],
                   rate: String? = nil, rateDate: String? = nil, rateVersion: String? = "ptax-1",
                   version: String = "v-1", referenceVersion: String = "r-1") -> String {
    var campos = [
        "\"date\":\"\(date)\"",
        "\"version\":\"\(version)\"",
        "\"referenceVersion\":\"\(referenceVersion)\"",
        "\"brl\":\"\(brl)\"",
        "\"usd\":\"\(usd)\"",
        "\"sources\":[" + sources.joined(separator: ",") + "]",
    ]
    if let rate { campos.append("\"rate\":\"\(rate)\"") }
    if rate != nil, let rateVersion { campos.append("\"rateVersion\":\"\(rateVersion)\"") }
    if let rateDate { campos.append("\"rateDate\":\"\(rateDate)\"") }
    return "{" + campos.joined(separator: ",") + "}"
}

private func history(_ before: String, _ after: String) -> Data {
    Data("{\"before\":\(before),\"after\":\(after)}".utf8)
}

/// Caixa 1000 menos cartão 200 dá o BRL líquido 800; portfólio USD 100.
private let fontesAntes = [fonte("caixa", "asset", "BRL", "1000.00"),
                           fonte("cartao", "debt", "BRL", "200.00"),
                           fonte("corretora", "portfolio", "USD", "100.00")]

/// Mesmo universo, com o caixa somando 1100 para o líquido 900.
private let fontesDepois = [fonte("caixa", "asset", "BRL", "1100.00"),
                            fonte("cartao", "debt", "BRL", "200.00"),
                            fonte("corretora", "portfolio", "USD", "100.00")]

/// Exemplo do PRD: BRL 800/USD 100 a 5.00 para BRL 900/USD 100 a 5.20.
private var exemplo: Data {
    history(ponto("2026-06-30", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-06-30"),
            ponto("2026-07-31", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-07-31"))
}

/// Confirma que decode ou validação falham; o tipo do erro não é contrato.
private func falhaEsperada(_ operacao: () throws -> Any) {
    do {
        _ = try operacao()
        Issue.record("esperava falha, mas a operação passou")
    } catch {
        // Qualquer erro satisfaz o contrato.
    }
}

// MARK: - Exemplo do PRD

@Test func exemploPRDBRL() throws {
    let history = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo)
    _ = try history.validated()
    let quebra = try #require(history.change(currency: "BRL"))
    #expect(quebra.before == Decimal(string: "1300.00"))
    #expect(quebra.after == Decimal(string: "1420.00"))
    #expect(quebra.change == Decimal(string: "120.00"))
    #expect(quebra.balance == Decimal(string: "100.00"))
    #expect(quebra.fx == Decimal(string: "20.00"))
    #expect(quebra.adjustment == Decimal(0))
}

@Test func exemploPRDUSD() throws {
    let history = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo)
    _ = try history.validated()
    let quebra = try #require(history.change(currency: "USD"))
    #expect(quebra.before == Decimal(string: "260.00"))
    #expect(quebra.after == Decimal(string: "273.08"))
    #expect(quebra.change == Decimal(string: "13.08"))
    #expect(quebra.balance == Decimal(string: "19.23"))
    #expect(quebra.fx == Decimal(string: "-6.15"))
    #expect(quebra.adjustment == Decimal(0))
}

// MARK: - Soma exata com dívida subtraída

@Test func somaDivergenteRecusada() {
    let data = history(
        ponto("2026-06-30", "801.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-06-30"),
        ponto("2026-07-31", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-07-31"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func dividaESubtraidaNaoSomada() {
    // 1000 - 200 = 800; somar a dívida em vez de subtrair não fecha.
    let data = history(
        ponto("2026-06-30", "1200.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-06-30"),
        ponto("2026-07-31", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-07-31"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

// MARK: - Datas e janelas

@Test func datasForaDeOrdemRecusadas() {
    let data = history(
        ponto("2026-07-31", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-07-31"),
        ponto("2026-06-30", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-06-30"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func dataInvalidaRecusada() {
    for data in ["2026-02-30", "2026-13-01", "2026-6-30"] {
        let json = history(
            ponto(data, "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: data),
            ponto("2026-07-31", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-07-31"))
        falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: json).validated() }
    }
}

@Test func janelaForaDaDataRecusada() {
    // asOf depois da data do lado...
    let futura = [fonte("caixa", "asset", "BRL", "1000.00", asOf: "2026-07-01"),
                  fonte("cartao", "debt", "BRL", "200.00"),
                  fonte("corretora", "portfolio", "USD", "100.00")]
    let comAsOfFuturo = history(
        ponto("2026-06-30", "800.00", "100.00", futura, rate: "5.00", rateDate: "2026-06-30"),
        ponto("2026-07-31", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-07-31"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: comAsOfFuturo).validated() }
    // ...e validThrough antes da data.
    let expirada = [fonte("caixa", "asset", "BRL", "1000.00", validThrough: "2026-06-01"),
                    fonte("cartao", "debt", "BRL", "200.00"),
                    fonte("corretora", "portfolio", "USD", "100.00")]
    let comJanelaExpirada = history(
        ponto("2026-06-30", "800.00", "100.00", expirada, rate: "5.00", rateDate: "2026-06-30"),
        ponto("2026-07-31", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-07-31"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: comJanelaExpirada).validated() }
}

@Test func janelaIncluindoDataPassa() throws {
    // asOf e validThrough iguais à data: a validade inclui a data.
    let antes = [fonte("caixa", "asset", "BRL", "1000.00", asOf: "2026-06-30", validThrough: "2026-06-30"),
                 fonte("cartao", "debt", "BRL", "200.00", asOf: "2026-06-30", validThrough: "2026-06-30"),
                 fonte("corretora", "portfolio", "USD", "100.00", asOf: "2026-06-30", validThrough: "2026-06-30")]
    let depois = [fonte("caixa", "asset", "BRL", "1100.00", asOf: "2026-07-31", validThrough: "2026-07-31"),
                  fonte("cartao", "debt", "BRL", "200.00", asOf: "2026-07-31", validThrough: "2026-07-31"),
                  fonte("corretora", "portfolio", "USD", "100.00", asOf: "2026-07-31", validThrough: "2026-07-31")]
    let data = history(ponto("2026-06-30", "800.00", "100.00", antes, rate: "5.00", rateDate: "2026-06-30"),
                       ponto("2026-07-31", "900.00", "100.00", depois, rate: "5.20", rateDate: "2026-07-31"))
    let decoded = try JSONDecoder().decode(WeeklyHistory.self, from: data)
    _ = try decoded.validated()
}

// MARK: - Universo, ids e versões

@Test func universoDivergenteRecusado() {
    // Falta a dívida no depois (soma ainda fecha com caixa 700).
    let semCartao = history(
        ponto("2026-06-30", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-06-30"),
        ponto("2026-07-31", "700.00", "100.00",
              [fonte("caixa", "asset", "BRL", "700.00"), fonte("corretora", "portfolio", "USD", "100.00")],
              rate: "5.20", rateDate: "2026-07-31"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: semCartao).validated() }
    // Tipo diferente: dívida vira portfólio, com caixa 700 para a soma fechar.
    let tipoTrocar = history(
        ponto("2026-06-30", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-06-30"),
        ponto("2026-07-31", "900.00", "100.00",
              [fonte("caixa", "asset", "BRL", "700.00"), fonte("cartao", "portfolio", "BRL", "200.00"),
               fonte("corretora", "portfolio", "USD", "100.00")],
              rate: "5.20", rateDate: "2026-07-31"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: tipoTrocar).validated() }
    // Moeda diferente: portfólio em BRL, com caixa 1000 e usd 0 para a soma fechar.
    let moedaTrocar = history(
        ponto("2026-06-30", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-06-30"),
        ponto("2026-07-31", "900.00", "0.00",
              [fonte("caixa", "asset", "BRL", "1000.00"), fonte("cartao", "debt", "BRL", "200.00"),
               fonte("corretora", "portfolio", "BRL", "100.00")],
              rate: "5.20", rateDate: "2026-07-31"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: moedaTrocar).validated() }
}

@Test func idsDuplicadosRecusados() {
    // Os dois lados repetem o id caixa com a mesma estrutura; a soma fecha
    // (800 + 200 - 200 = 800 e 900 + 200 - 200 = 900), o id repetido não.
    let duplicados = [fonte("caixa", "asset", "BRL", "800.00"),
                      fonte("caixa", "asset", "BRL", "200.00"),
                      fonte("cartao", "debt", "BRL", "200.00"),
                      fonte("corretora", "portfolio", "USD", "100.00")]
    let depoisDuplicados = [fonte("caixa", "asset", "BRL", "900.00"),
                            fonte("caixa", "asset", "BRL", "200.00"),
                            fonte("cartao", "debt", "BRL", "200.00"),
                            fonte("corretora", "portfolio", "USD", "100.00")]
    let data = history(
        ponto("2026-06-30", "800.00", "100.00", duplicados, rate: "5.00", rateDate: "2026-06-30"),
        ponto("2026-07-31", "900.00", "100.00", depoisDuplicados, rate: "5.20", rateDate: "2026-07-31"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func versoesVaziasRecusadas() {
    falhaEsperada {
        try JSONDecoder().decode(
            WeeklyHistory.self,
            from: history(ponto("2026-06-30", "800.00", "100.00", fontesAntes,
                                rate: "5.00", rateDate: "2026-06-30", version: ""),
                          ponto("2026-07-31", "900.00", "100.00", fontesDepois,
                                rate: "5.20", rateDate: "2026-07-31"))).validated()
    }
    falhaEsperada {
        try JSONDecoder().decode(
            WeeklyHistory.self,
            from: history(ponto("2026-06-30", "800.00", "100.00", fontesAntes,
                                rate: "5.00", rateDate: "2026-06-30", referenceVersion: ""),
                          ponto("2026-07-31", "900.00", "100.00", fontesDepois,
                                rate: "5.20", rateDate: "2026-07-31"))).validated()
    }
}

// MARK: - PTAX

@Test func ptaxParcialRecusada() {
    // rate sem rateDate...
    let semRateDate = history(
        ponto("2026-06-30", "800.00", "100.00", fontesAntes, rate: "5.00"),
        ponto("2026-07-31", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-07-31"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: semRateDate).validated() }
    // ...e rateDate sem rate.
    let semRate = history(
        ponto("2026-06-30", "800.00", "100.00", fontesAntes, rateDate: "2026-06-30"),
        ponto("2026-07-31", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-07-31"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: semRate).validated() }
}

@Test func rateDateDiferenteRecusado() {
    let data = history(
        ponto("2026-06-30", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-06-29"),
        ponto("2026-07-31", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-07-31"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func ausenciaDePTAXPermiteApenasNativo() throws {
    // Sem rate/rateDate nos dois lados: valida, mas não gera change.
    let data = history(ponto("2026-06-30", "800.00", "100.00", fontesAntes),
                       ponto("2026-07-31", "900.00", "100.00", fontesDepois))
    let decoded = try JSONDecoder().decode(WeeklyHistory.self, from: data)
    _ = try decoded.validated()
    #expect(decoded.change(currency: "BRL") == nil)
    #expect(decoded.change(currency: "USD") == nil)
}

@Test func rateNaoPositivoNaoGeraChange() {
    // Rate não positivo não vira PTAX válida: a validação barra ou o change nil.
    let data = history(
        ponto("2026-06-30", "800.00", "100.00", fontesAntes, rate: "-1.00", rateDate: "2026-06-30"),
        ponto("2026-07-31", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-07-31"))
    do {
        let decoded = try JSONDecoder().decode(WeeklyHistory.self, from: data)
        _ = try decoded.validated()
        #expect(decoded.change(currency: "BRL") == nil)
    } catch {
        // A validação também recusa rate não positivo.
    }
}

@Test func moedaInvalidaNoChange() throws {
    let decoded = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo)
    _ = try decoded.validated()
    #expect(decoded.change(currency: "EUR") == nil)
}

// MARK: - Campos e estrutura

@Test func kindInvalidoRecusado() {
    let invalido = [fonte("caixa", "fx", "BRL", "1000.00"),
                    fonte("cartao", "debt", "BRL", "200.00"),
                    fonte("corretora", "portfolio", "USD", "100.00")]
    let data = history(
        ponto("2026-06-30", "800.00", "100.00", invalido, rate: "5.00", rateDate: "2026-06-30"),
        ponto("2026-07-31", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-07-31"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func amountNegativoRecusado() {
    // Com brl 1200 a soma fecha mesmo (1000 - (-200) = 1200); só o sinal negativo
    // do amount viola o contrato.
    let negativo = [fonte("caixa", "asset", "BRL", "1000.00"),
                    fonte("cartao", "debt", "BRL", "-200.00"),
                    fonte("corretora", "portfolio", "USD", "100.00")]
    let data = history(
        ponto("2026-06-30", "1200.00", "100.00", negativo, rate: "5.00", rateDate: "2026-06-30"),
        ponto("2026-07-31", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-07-31"))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func textoNaoDecimalRecusado() {
    falhaEsperada {
        try JSONDecoder().decode(
            WeeklyHistory.self,
            from: history(ponto("2026-06-30", "abc", "100.00", fontesAntes,
                                rate: "5.00", rateDate: "2026-06-30"),
                          ponto("2026-07-31", "900.00", "100.00", fontesDepois,
                                rate: "5.20", rateDate: "2026-07-31"))).validated()
    }
    let texto = [fonte("caixa", "asset", "BRL", "abc"),
                 fonte("cartao", "debt", "BRL", "200.00"),
                 fonte("corretora", "portfolio", "USD", "100.00")]
    falhaEsperada {
        try JSONDecoder().decode(
            WeeklyHistory.self,
            from: history(ponto("2026-06-30", "800.00", "100.00", texto,
                                rate: "5.00", rateDate: "2026-06-30"),
                          ponto("2026-07-31", "900.00", "100.00", fontesDepois,
                                rate: "5.20", rateDate: "2026-07-31"))).validated()
    }
}

@Test func estruturaIncompletaRecusada() {
    for json in ["{}", "{\"before\":{}}", "{\"before\":{},\"after\":{}}"] {
        falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: Data(json.utf8)) }
    }
}

@Test func weeklyQuoteRequiresValidVersion() throws {
    for version in [nil, "", "invalida!"] as [String?] {
        let data = history(
            ponto("2026-06-30", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-06-30", rateVersion: version),
            ponto("2026-07-31", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-07-31"))
        let decoded = try JSONDecoder().decode(WeeklyHistory.self, from: data)
        falhaEsperada { try decoded.validated() }
        #expect(decoded.change(currency: "BRL") == nil)
    }
}
