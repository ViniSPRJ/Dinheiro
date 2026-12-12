import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

let agoraWidget = Date(timeIntervalSince1970: 1_760_000_000) // fixo, sintético
let saldoWidget = Decimal(12450) / 100

func snapshotWidgetValido() -> WidgetSnapshot {
    WidgetSnapshot(
        userID: "u1", baseURL: "https://api.exemplo.test",
        createdAt: agoraWidget.addingTimeInterval(-3600), saldo: saldoWidget,
        moeda: "BRL")
}

func projetarWidget(
    optIn: Bool = true, bloqueado: Bool = false, sessao: Bool = true,
    snapshot: WidgetSnapshot? = snapshotWidgetValido(), userID: String = "u1",
    baseURL: String = "https://api.exemplo.test",
    quando: Date? = nil
) -> WidgetProjection? {
    WidgetPolicy.projetar(
        optIn: optIn, dispositivoBloqueado: bloqueado, sessaoAtiva: sessao,
        snapshot: snapshot, userID: userID,
        baseURL: baseURL,
        agora: quando ?? agoraWidget)
}

@Test func ocultaPorPadraoSemOptInWidget() {
    #expect(projetarWidget(optIn: false) == nil)
}

@Test func dispositivoBloqueadoOuSessaoAusenteOcultamWidget() {
    #expect(projetarWidget(bloqueado: true) == nil)
    #expect(projetarWidget(sessao: false) == nil)
}

@Test func identidadeDivergenteOcultaWidget() {
    #expect(projetarWidget(userID: "u2") == nil)
    #expect(projetarWidget(baseURL: "https://outro.exemplo.test") == nil)
    #expect(projetarWidget(userID: "") == nil)
    #expect(projetarWidget(baseURL: "") == nil)
    #expect(projetarWidget(snapshot: nil) == nil)
}

@Test func dataFuturaOuIdadeDe24hOuMaisOcultamWidget() {
    var futuro = snapshotWidgetValido()
    futuro.createdAt = agoraWidget.addingTimeInterval(1) // data futura
    #expect(projetarWidget(snapshot: futuro) == nil)
    let limite = WidgetPolicy.projetar(
        optIn: true, dispositivoBloqueado: false, sessaoAtiva: true,
        snapshot: snapshotWidgetValido(), userID: "u1",
        baseURL: "https://api.exemplo.test",
        agora: snapshotWidgetValido().createdAt.addingTimeInterval(
            WidgetPolicy.maxSnapshotAge))
    #expect(limite == nil) // idade exatamente 24h
    #expect(
        projetarWidget(quando: snapshotWidgetValido().createdAt.addingTimeInterval(
            WidgetPolicy.maxSnapshotAge + 1)) == nil)
}

@Test func moedaInvalidaOcultaWidget() {
    var euro = snapshotWidgetValido()
    euro.moeda = "EUR"
    #expect(projetarWidget(snapshot: euro) == nil)
    var vazia = snapshotWidgetValido()
    vazia.moeda = ""
    #expect(projetarWidget(snapshot: vazia) == nil)
}

@Test func condicoesSatisfeitasRetornamProjecaoMinima() {
    #expect(projetarWidget() == WidgetProjection(
        instante: agoraWidget.addingTimeInterval(-3600), saldo: saldoWidget,
        moeda: "BRL"))
    var dolar = snapshotWidgetValido()
    dolar.moeda = "USD"
    #expect(projetarWidget(snapshot: dolar)!.moeda == "USD")
}

@Test func projecaoNaoCarregaTextoLivreNemDescricao() {
    let projecao = projetarWidget()!
    // Campos da projeção: apenas instante, saldo e moeda.
    #expect(projecao.instante < agoraWidget)
    #expect(projecao.saldo == saldoWidget)
    #expect(projecao.moeda == "BRL")
    // Snapshot sintético não contém descrição de transação: só agregados.
    let snap = snapshotWidgetValido()
    #expect(snap.userID == "u1" && snap.baseURL == "https://api.exemplo.test")
    #expect(!(snap.moeda.isEmpty))
}