import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: kind exchange de cash (BRL) para broker (USD), amount "530.00", destinationAmount
// "100.00"; feeId opcional aponta spending de mesma origem e data com "2.00". cash 1000→468,
// broker 100→200, PTAX 5→5.2. BRL: exchange -10, spending 2, fx 20, change 8; USD: exchange -1.92.

private func fonte(_ id: String, _ kind: String, _ moeda: String, _ valor: String) -> String {
    "{\"id\":\"\(id)\",\"kind\":\"\(kind)\",\"currency\":\"\(moeda)\",\"version\":\"v1\","
        + "\"asOf\":\"2026-01-01\",\"validThrough\":\"2026-12-31\",\"amount\":\"\(valor)\"}"
}

private func lado(_ date: String, _ brl: String, _ usd: String, _ fontes: [String], _ ptax: String) -> String {
    var c = ["\"date\":\"\(date)\"", "\"version\":\"v1\"", "\"referenceVersion\":\"r1\"",
             "\"brl\":\"\(brl)\"", "\"usd\":\"\(usd)\""]
    if !ptax.isEmpty { c.append(ptax) }
    c.append("\"sources\":[" + fontes.joined(separator: ",") + "]")
    return "{" + c.joined(separator: ",") + "}"
}

private func fluxo(_ id: String, _ kind: String, _ origem: String, _ data: String, _ valor: String,
                   destino: String? = nil, destinoValor: String? = nil, tarifa: String? = nil,
                   moeda: String = "BRL", extra: String? = nil) -> String {
    var c = ["\"id\":\"\(id)\"", "\"sourceId\":\"\(origem)\"", "\"date\":\"\(data)\"",
             "\"currency\":\"\(moeda)\"", "\"kind\":\"\(kind)\"", "\"amount\":\"\(valor)\"",
             "\"version\":\"x1\"", "\"referenceVersion\":\"rx\""]
    if let destino { c.append("\"destinationId\":\"\(destino)\"") }
    if let destinoValor { c.append("\"destinationAmount\":\"\(destinoValor)\"") }
    if let tarifa { c.append("\"feeId\":\"\(tarifa)\"") }
    if let extra { c.append(extra) }
    return "{" + c.joined(separator: ",") + "}"
}

private let antes = [fonte("cash", "asset", "BRL", "1000.00"), fonte("broker", "portfolio", "USD", "100.00")]
private let depois = [fonte("cash", "asset", "BRL", "468.00"), fonte("broker", "portfolio", "USD", "200.00")]
private let ptaxA = "\"rate\":\"5.00\",\"rateDate\":\"2026-01-23\",\"rateVersion\":\"q1\""
private let ptaxB = "\"rate\":\"5.20\",\"rateDate\":\"2026-01-30\",\"rateVersion\":\"q2\""

private func exemplo(_ fluxos: [String], _ antesLado: String? = nil, _ depoisLado: String? = nil) -> Data {
    let ladoAntes = antesLado ?? lado("2026-01-23", "1000.00", "100.00", antes, ptaxA)
    let ladoDepois = depoisLado ?? lado("2026-01-30", "468.00", "200.00", depois, ptaxB)
    let json = "{\"before\":\(ladoAntes),\"after\":\(ladoDepois),"
        + "\"flows\":[" + fluxos.joined(separator: ",") + "]}"
    return Data(json.utf8)
}
private let cambio = fluxo("buy", "exchange", "cash", "2026-01-28", "530.00", destino: "broker", destinoValor: "100.00", tarifa: "fee")
private let tarifa = fluxo("fee", "spending", "cash", "2026-01-28", "2.00")

private func falhaEsperada(_ f: () throws -> Any) {
    do { _ = try f(); Issue.record("esperava falha") } catch { }
}

@Test func cambioEmBRL() throws {
    let h = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo([cambio, tarifa]))
    _ = try h.validated()
    let q = try #require(h.breakdown(currency: "BRL"))
    // 100 USD x 5.20 = 520; 520 - 530 = -10 de exchange; tarifa 2 à parte.
    #expect(q.exchange == Decimal(string: "-10.00"))
    #expect(q.spending == Decimal(string: "2.00"))
    #expect(q.change.fx == Decimal(string: "20.00"))
    #expect(q.change.change == Decimal(string: "8.00"))
    #expect(q.adjustment == Decimal(0))
}

@Test func cambioEmUSD() throws {
    let h = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo([cambio, tarifa]))
    _ = try h.validated()
    let q = try #require(h.breakdown(currency: "USD"))
    // 100 - 530/5.20 = -1.92.
    #expect(q.exchange == Decimal(string: "-1.92"))
}

@Test func cambioForaDoSaldoRecusado() {
    // destinationAmount 99.99 não fecha com o broker (+100): não volta a bater.
    let fora = fluxo("buy", "exchange", "cash", "2026-01-28", "530.00", destino: "broker", destinoValor: "99.99", tarifa: "fee")
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo([fora, tarifa])).validated() }
}

@Test func faltaTaxaImpedeBreakdown() throws {
    // Sem rate/rateDate/rateVersion no depois: valida, mas não quebra.
    let semTaxa = lado("2026-01-30", "468.00", "200.00", depois, "")
    let h = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo([cambio, tarifa], nil, semTaxa))
    _ = try h.validated()
    #expect(h.breakdown(currency: "BRL") == nil)
    #expect(h.breakdown(currency: "USD") == nil)
}

@Test func destinoMesmaMoedaRecusado() {
    // broker em BRL: exchange BRL→BRL não é conversão; os saldos fecham.
    let a = [fonte("cash", "asset", "BRL", "1000.00"), fonte("broker", "portfolio", "BRL", "100.00")]
    let d = [fonte("cash", "asset", "BRL", "468.00"), fonte("broker", "portfolio", "BRL", "200.00")]
    let data = exemplo([cambio, tarifa], lado("2026-01-23", "1100.00", "0.00", a, ptaxA),
                       lado("2026-01-30", "668.00", "0.00", d, ptaxB))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func destinoDividaRecusado() {
    // broker como dívida USD 200→100: o exchange fecha (+100 invertido), mas
    // destino não pode ser dívida.
    let a = [fonte("cash", "asset", "BRL", "1000.00"), fonte("broker", "debt", "USD", "200.00")]
    let d = [fonte("cash", "asset", "BRL", "468.00"), fonte("broker", "debt", "USD", "100.00")]
    let data = exemplo([cambio, tarifa], lado("2026-01-23", "1000.00", "-200.00", a, ptaxA),
                       lado("2026-01-30", "468.00", "-100.00", d, ptaxB))
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func tarifaRepetidaRecusada() {
    // Duas compras de 265/50 fecham os saldos, mas não podem dividir uma tarifa.
    let h1 = fluxo("buy", "exchange", "cash", "2026-01-28", "265.00", destino: "broker", destinoValor: "50.00", tarifa: "fee")
    let h2 = fluxo("buy2", "exchange", "cash", "2026-01-28", "265.00", destino: "broker", destinoValor: "50.00", tarifa: "fee")
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo([h1, h2, tarifa])).validated() }
}

@Test func tarifaIncorretaRecusada() {
    // feeId desconhecido, feeId no próprio exchange e tarifa em outra data.
    let desconhecida = fluxo("buy", "exchange", "cash", "2026-01-28", "530.00", destino: "broker", destinoValor: "100.00", tarifa: "inexistente")
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo([desconhecida, tarifa])).validated() }
    let propria = fluxo("buy", "exchange", "cash", "2026-01-28", "530.00", destino: "broker", destinoValor: "100.00", tarifa: "buy")
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo([propria])).validated() }
    let outraData = fluxo("fee", "spending", "cash", "2026-01-27", "2.00")
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo([cambio, outraData])).validated() }
}

@Test func metadadoEmTipoErradoRecusado() {
    // feeId e destinationAmount só valem em exchange; na spending caem.
    let feeIdNaSpending = fluxo("fee", "spending", "cash", "2026-01-28", "2.00", extra: "\"feeId\":\"buy\"")
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo([cambio, feeIdNaSpending])).validated() }
    let destinoNaSpending = fluxo("fee", "spending", "cash", "2026-01-28", "2.00", extra: "\"destinationAmount\":\"2.00\"")
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo([cambio, destinoNaSpending])).validated() }
}

@Test func versaoDaPTAXObrigatoria() {
    // rate + rateDate sem rateVersion caem.
    let semVersao = lado("2026-01-30", "468.00", "200.00", depois, "\"rate\":\"5.20\",\"rateDate\":\"2026-01-30\"")
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo([cambio, tarifa], nil, semVersao)).validated() }
}

@Test func weeklyExchangeSaleInDollars() throws {
    let sale = fluxo("sell", "exchange", "broker", "2026-01-28", "20.00",
                     destino: "cash", destinoValor: "100.00", moeda: "USD")
    let end = [fonte("cash", "asset", "BRL", "1100.00"), fonte("broker", "portfolio", "USD", "80.00")]
    let data = exemplo([sale], nil, lado("2026-01-30", "1100.00", "80.00", end, ptaxB))
    let history = try JSONDecoder().decode(WeeklyHistory.self, from: data).validated()
    #expect(history.flows?.first?.effectiveRate == 5)
    #expect(history.breakdown(currency: "BRL")?.exchange == -4)
    #expect(history.breakdown(currency: "BRL")?.change.change == 16)
    #expect(history.breakdown(currency: "USD")?.exchange == Decimal(string: "-0.77"))
}
