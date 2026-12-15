import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: WeeklyHistory ganha flows opcional, array JSON
// {id, sourceId, destinationId?, date, currency, kind, amount, version,
// referenceVersion}; kind inflow/earnings/spending/transfer, amount texto
// positiva salvo earnings, que pode ser negativa. Transferência exige
// destinationId, mesma moeda e valor positivo; é neutra entre as fontes.
// Versões distintas por lançamento, data em (before, after] e soma líquida por
// fonte igual ao delta da fonte, com dívida invertida. rateVersion entra junto
// com rate. validated() lança se inválido. breakdown(currency:) ->
// WeeklyBreakdown? exige flows, PTAX nos dois lados e ajuste de centavos
// pequeno; mudança de USD com fluxo conciliado permite breakdown nas moedas.

/// Fonte do histórico, com janelas generosas.
private func fonte(_ id: String, _ kind: String, _ currency: String, _ amount: String) -> String {
    "{\"id\":\"\(id)\",\"kind\":\"\(kind)\",\"currency\":\"\(currency)\",\"version\":\"v-1\","
        + "\"asOf\":\"2026-01-01\",\"validThrough\":\"2026-12-31\",\"amount\":\"\(amount)\"}"
}

/// Lado do histórico; rate, rateDate e rateVersion entram juntos.
private func ponto(_ date: String, _ brl: String, _ usd: String, _ sources: [String],
                   rate: String? = nil, rateDate: String? = nil, rateVersion: String? = nil,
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
    if let rateDate { campos.append("\"rateDate\":\"\(rateDate)\"") }
    if let rateVersion { campos.append("\"rateVersion\":\"\(rateVersion)\"") }
    return "{" + campos.joined(separator: ",") + "}"
}

/// Lançamento vinculado a uma fonte; transferência leva destinationId.
private func flow(_ id: String, _ sourceId: String, _ date: String, _ kind: String, _ amount: String,
                  currency: String = "BRL", destinationId: String? = nil, version: String = "f1",
                  referenceVersion: String = "r1") -> String {
    var campos = [
        "\"id\":\"\(id)\"",
        "\"sourceId\":\"\(sourceId)\"",
        "\"date\":\"\(date)\"",
        "\"currency\":\"\(currency)\"",
        "\"kind\":\"\(kind)\"",
        "\"amount\":\"\(amount)\"",
        "\"version\":\"\(version)\"",
        "\"referenceVersion\":\"\(referenceVersion)\"",
    ]
    if let destinationId { campos.append("\"destinationId\":\"\(destinationId)\"") }
    return "{" + campos.joined(separator: ",") + "}"
}

private func history(_ before: String, _ after: String, flows: [String]? = nil) -> Data {
    var raiz = "\"before\":\(before),\"after\":\(after)"
    if let flows { raiz += ",\"flows\":[" + flows.joined(separator: ",") + "]" }
    return Data("{\(raiz)}".utf8)
}

/// Caixa 1000 menos cartão 200 dá BRL 800; portfólio USD 100.
private let fontesAntes = [fonte("caixa", "asset", "BRL", "1000.00"),
                           fonte("cartao", "debt", "BRL", "200.00"),
                           fonte("corretora", "portfolio", "USD", "100.00")]

/// Caixa 1100 menos o mesmo cartão dá BRL 900; delta do caixa +100.
private let fontesDepois = [fonte("caixa", "asset", "BRL", "1100.00"),
                            fonte("cartao", "debt", "BRL", "200.00"),
                            fonte("corretora", "portfolio", "USD", "100.00")]

/// Aporte 150 e gasto 50 no caixa: líquido +100, igual ao delta da fonte.
private let fluxosBase = [flow("deposito", "caixa", "2026-01-24", "inflow", "150.00"),
                          flow("gasto", "caixa", "2026-01-30", "spending", "50.00")]

/// Semanas de 23 a 30 de janeiro, PTAX 5.00 e 5.20.
private var exemplo: Data {
    history(ponto("2026-01-23", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
            ponto("2026-01-30", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
            flows: fluxosBase)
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

// MARK: - Breakdown

@Test func aportesEMenosGastosEmBRL() throws {
    let history = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo)
    _ = try history.validated()
    let quebra = try #require(history.breakdown(currency: "BRL"))
    #expect(quebra.inflow == Decimal(string: "150.00"))
    #expect(quebra.earnings == Decimal(0))
    #expect(quebra.spending == Decimal(string: "50.00"))
    #expect(quebra.change.before == Decimal(string: "1300.00"))
    #expect(quebra.change.after == Decimal(string: "1420.00"))
    #expect(quebra.change.change == Decimal(string: "120.00"))
    #expect(quebra.change.balance == Decimal(string: "100.00"))
    #expect(quebra.change.fx == Decimal(string: "20.00"))
    // 120 - 150 - 0 + 50 - 20 = 0: os fluxos explicam a variação inteira.
    #expect(quebra.adjustment == Decimal(0))
}

@Test func mesmasParcelasEmUSD() throws {
    let history = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo)
    _ = try history.validated()
    let quebra = try #require(history.breakdown(currency: "USD"))
    // 150/5.20 = 28.85 e 50/5.20 = 9.62 pela taxa final.
    #expect(quebra.inflow == Decimal(string: "28.85"))
    #expect(quebra.earnings == Decimal(0))
    #expect(quebra.spending == Decimal(string: "9.62"))
    #expect(quebra.change.change == Decimal(string: "13.08"))
    #expect(quebra.change.fx == Decimal(string: "-6.15"))
    #expect(quebra.adjustment == Decimal(0))
}

@Test func perdaComRendimentoNegativo() throws {
    // Caixa 1000 para 950: BRL 800 para 750; rendimento -50 fecha a fonte.
    let antes = [fonte("caixa", "asset", "BRL", "1000.00"),
                 fonte("cartao", "debt", "BRL", "200.00"),
                 fonte("corretora", "portfolio", "USD", "100.00")]
    let depois = [fonte("caixa", "asset", "BRL", "950.00"),
                  fonte("cartao", "debt", "BRL", "200.00"),
                  fonte("corretora", "portfolio", "USD", "100.00")]
    let perda = [flow("prejuizo", "caixa", "2026-01-27", "earnings", "-50.00")]
    let data = history(ponto("2026-01-23", "800.00", "100.00", antes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                       ponto("2026-01-30", "750.00", "100.00", depois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                       flows: perda)
    let decoded = try JSONDecoder().decode(WeeklyHistory.self, from: data)
    _ = try decoded.validated()
    let quebra = try #require(decoded.breakdown(currency: "BRL"))
    #expect(quebra.earnings == Decimal(string: "-50.00"))
    #expect(quebra.inflow == Decimal(0))
    #expect(quebra.spending == Decimal(0))
    // 1270 - 1300 = -30; -30 - 0 + 50 - 20 = 0.
    #expect(quebra.change.change == Decimal(string: "-30.00"))
    #expect(quebra.adjustment == Decimal(0))
}

@Test func mudancaDeSaldoUSDComFluxoConciliado() throws {
    // Portfólio 100 para 110 com aporte de 10 USD: a fonte fecha e o breakdown
    // sai nas duas moedas, convertendo o fluxo pela taxa final.
    let antes = [fonte("caixa", "asset", "BRL", "1000.00"),
                 fonte("cartao", "debt", "BRL", "200.00"),
                 fonte("corretora", "portfolio", "USD", "100.00")]
    let depois = [fonte("caixa", "asset", "BRL", "1000.00"),
                  fonte("cartao", "debt", "BRL", "200.00"),
                  fonte("corretora", "portfolio", "USD", "110.00")]
    let juros = [flow("rendimento", "corretora", "2026-01-28", "inflow", "10.00", currency: "USD")]
    let data = history(ponto("2026-01-23", "800.00", "100.00", antes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                       ponto("2026-01-30", "800.00", "110.00", depois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                       flows: juros)
    let decoded = try JSONDecoder().decode(WeeklyHistory.self, from: data)
    _ = try decoded.validated()
    let emBRL = try #require(decoded.breakdown(currency: "BRL"))
    // 10 USD x 5.20 = 52.00; 1372 - 1300 = 72 = saldo 52 + câmbio 20.
    #expect(emBRL.inflow == Decimal(string: "52.00"))
    #expect(emBRL.change.change == Decimal(string: "72.00"))
    #expect(emBRL.change.balance == Decimal(string: "52.00"))
    #expect(emBRL.change.fx == Decimal(string: "20.00"))
    #expect(emBRL.adjustment == Decimal(0))
    let emUSD = try #require(decoded.breakdown(currency: "USD"))
    // 263.85 - 260 = 3.85 = saldo 10 + câmbio -6.15.
    #expect(emUSD.inflow == Decimal(string: "10.00"))
    #expect(emUSD.change.change == Decimal(string: "3.85"))
    #expect(emUSD.change.fx == Decimal(string: "-6.15"))
    #expect(emUSD.adjustment == Decimal(0))
}

@Test func transferenciaInternaNeutra() throws {
    // Caixa 1000 para 950 pagando cartão 200 para 150: BRL fica 800 nos dois
    // lados; a dívida encolhe 50 e o fluxo casa as duas fontes.
    let antes = [fonte("caixa", "asset", "BRL", "1000.00"),
                 fonte("cartao", "debt", "BRL", "200.00"),
                 fonte("corretora", "portfolio", "USD", "100.00")]
    let depois = [fonte("caixa", "asset", "BRL", "950.00"),
                  fonte("cartao", "debt", "BRL", "150.00"),
                  fonte("corretora", "portfolio", "USD", "100.00")]
    let pagamento = [flow("pagamento", "caixa", "2026-01-26", "transfer", "50.00", destinationId: "cartao")]
    let data = history(ponto("2026-01-23", "800.00", "100.00", antes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                       ponto("2026-01-30", "800.00", "100.00", depois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                       flows: pagamento)
    let decoded = try JSONDecoder().decode(WeeklyHistory.self, from: data)
    _ = try decoded.validated()
    let quebra = try #require(decoded.breakdown(currency: "BRL"))
    // Transferência não é aporte, rendimento nem gasto: os três ficam zero.
    #expect(quebra.inflow == Decimal(0))
    #expect(quebra.earnings == Decimal(0))
    #expect(quebra.spending == Decimal(0))
    // Só o câmbio de 100 USD: 1320 - 1300 = 20 = 0 + 20.
    #expect(quebra.change.change == Decimal(string: "20.00"))
    #expect(quebra.change.balance == Decimal(0))
    #expect(quebra.change.fx == Decimal(string: "20.00"))
    #expect(quebra.adjustment == Decimal(0))
}

// MARK: - Falhas que impedem o breakdown

@Test func faltaPTAXImpedeBreakdown() throws {
    // Sem rate/rateDate/rateVersion no depois: validação passa, breakdown não sai.
    let data = history(ponto("2026-01-23", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                       ponto("2026-01-30", "900.00", "100.00", fontesDepois),
                       flows: fluxosBase)
    let decoded = try JSONDecoder().decode(WeeklyHistory.self, from: data)
    _ = try decoded.validated()
    #expect(decoded.breakdown(currency: "BRL") == nil)
    #expect(decoded.breakdown(currency: "USD") == nil)
}

@Test func flowsNilImpedeBreakdown() throws {
    let data = history(ponto("2026-01-23", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                       ponto("2026-01-30", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"))
    let decoded = try JSONDecoder().decode(WeeklyHistory.self, from: data)
    #expect(decoded.flows == nil)
    _ = try decoded.validated()
    #expect(decoded.breakdown(currency: "BRL") == nil)
    #expect(decoded.breakdown(currency: "USD") == nil)
}

// MARK: - Validação dos lançamentos

@Test func rateSemVersaoRecusado() {
    // rate existe sem rateVersion: o trio PTAX é tudo ou nada.
    let data = history(ponto("2026-01-23", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                       ponto("2026-01-30", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-01-30"),
                       flows: fluxosBase)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func divergenciasCompensadasPorFonteLancam() {
    // Caixa +100 com aporte 110 e poupança 0 com gasto 10: no agregado fecha
    // (110 - 10 = 100), mas por fonte cada divergência aparece.
    let antes = [fonte("caixa", "asset", "BRL", "1000.00"), fonte("poupanca", "asset", "BRL", "500.00")]
    let depois = [fonte("caixa", "asset", "BRL", "1100.00"), fonte("poupanca", "asset", "BRL", "500.00")]
    let data = history(
        ponto("2026-01-23", "1500.00", "0.00", antes),
        ponto("2026-01-30", "1600.00", "0.00", depois),
        flows: [flow("aporte", "caixa", "2026-01-24", "inflow", "110.00"),
                flow("gasto", "poupanca", "2026-01-25", "spending", "10.00")])
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func versoesDistintasExigidas() {
    let iguais = [flow("deposito", "caixa", "2026-01-24", "inflow", "150.00", version: "d1", referenceVersion: "d1"),
                 flow("gasto", "caixa", "2026-01-30", "spending", "50.00")]
    let data = history(ponto("2026-01-23", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                       ponto("2026-01-30", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                       flows: iguais)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func janelaDeDataExigida() {
    // Data igual ao before e data depois do after caem; (before, after] é estrita.
    let foraAntes = [flow("deposito", "caixa", "2026-01-23", "inflow", "150.00"),
                     flow("gasto", "caixa", "2026-01-30", "spending", "50.00")]
    let dataAntes = history(ponto("2026-01-23", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                            ponto("2026-01-30", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                            flows: foraAntes)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: dataAntes).validated() }
    let depoisDoFim = [flow("deposito", "caixa", "2026-01-24", "inflow", "150.00"),
                       flow("gasto", "caixa", "2026-01-31", "spending", "50.00")]
    let dataDepois = history(ponto("2026-01-23", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                             ponto("2026-01-30", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                             flows: depoisDoFim)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: dataDepois).validated() }
}

@Test func amountNegativoSoNoRendimento() {
    // Aporte e gasto negativos caem; rendimento negativo é o caso do teste da perda.
    let aporteNegativo = [flow("deposito", "caixa", "2026-01-24", "inflow", "-150.00"),
                          flow("gasto", "caixa", "2026-01-30", "spending", "50.00")]
    let dataAporte = history(ponto("2026-01-23", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                             ponto("2026-01-30", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                             flows: aporteNegativo)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: dataAporte).validated() }
    let gastoNegativo = [flow("deposito", "caixa", "2026-01-24", "inflow", "150.00"),
                         flow("gasto", "caixa", "2026-01-30", "spending", "-50.00")]
    let dataGasto = history(ponto("2026-01-23", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                            ponto("2026-01-30", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                            flows: gastoNegativo)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: dataGasto).validated() }
}

@Test func kindDeFluxoInvalidoRecusado() {
    let invalido = [flow("deposito", "caixa", "2026-01-24", "juros", "150.00"),
                    flow("gasto", "caixa", "2026-01-30", "spending", "50.00")]
    let data = history(ponto("2026-01-23", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                       ponto("2026-01-30", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                       flows: invalido)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func sourceIdDesconhecidoRecusado() {
    let unknown = [flow("deposito", "inexistente", "2026-01-24", "inflow", "150.00"),
                   flow("gasto", "caixa", "2026-01-30", "spending", "50.00")]
    let data = history(ponto("2026-01-23", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                       ponto("2026-01-30", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                       flows: unknown)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func duplicataRecusada() {
    // Dois lançamentos com o mesmo id.
    let repetidos = [flow("deposito", "caixa", "2026-01-24", "inflow", "150.00"),
                     flow("deposito", "caixa", "2026-01-25", "inflow", "100.00"),
                     flow("gasto", "caixa", "2026-01-30", "spending", "50.00")]
    let data = history(ponto("2026-01-23", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                       ponto("2026-01-30", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                       flows: repetidos)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func fracaoDeCentavoRecusada() {
    let fracionado = [flow("deposito", "caixa", "2026-01-24", "inflow", "150.00"),
                      flow("gasto", "caixa", "2026-01-30", "spending", "50.001")]
    let data = history(ponto("2026-01-23", "800.00", "100.00", fontesAntes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                       ponto("2026-01-30", "900.00", "100.00", fontesDepois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                       flows: fracionado)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: data).validated() }
}

@Test func transferenciaInvalidaRecusada() {
    let antes = [fonte("caixa", "asset", "BRL", "1000.00"),
                 fonte("cartao", "debt", "BRL", "200.00"),
                 fonte("corretora", "portfolio", "USD", "100.00")]
    let depois = [fonte("caixa", "asset", "BRL", "950.00"),
                  fonte("cartao", "debt", "BRL", "150.00"),
                  fonte("corretora", "portfolio", "USD", "100.00")]
    // Transferência sem destinationId.
    let semDestino = [flow("pagamento", "caixa", "2026-01-26", "transfer", "50.00")]
    let dataSemDestino = history(ponto("2026-01-23", "800.00", "100.00", antes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                                 ponto("2026-01-30", "800.00", "100.00", depois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                                 flows: semDestino)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: dataSemDestino).validated() }
    // Destino de moeda diferente: corretora é USD e o fluxo é BRL.
    let moedaTroca = [flow("pagamento", "caixa", "2026-01-26", "transfer", "50.00", destinationId: "corretora")]
    let dataMoeda = history(ponto("2026-01-23", "800.00", "100.00", antes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                            ponto("2026-01-30", "800.00", "100.00", depois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                            flows: moedaTroca)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: dataMoeda).validated() }
    // Valor negativo em transferência.
    let negativo = [flow("pagamento", "caixa", "2026-01-26", "transfer", "-50.00", destinationId: "cartao")]
    let dataNegativo = history(ponto("2026-01-23", "800.00", "100.00", antes, rate: "5.00", rateDate: "2026-01-23", rateVersion: "q1"),
                               ponto("2026-01-30", "800.00", "100.00", depois, rate: "5.20", rateDate: "2026-01-30", rateVersion: "q2"),
                               flows: negativo)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: dataNegativo).validated() }
}
