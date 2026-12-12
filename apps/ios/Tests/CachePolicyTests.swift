import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private let base = Date(timeIntervalSince1970: 1_760_000_000) // fixo, sintético
private let payload = Data("agregados-sinteticos".utf8)

private func snapshotValido() -> CacheSnapshot {
    CacheSnapshot(
        userID: "u1", baseURL: "https://api.exemplo.test", createdAt: base,
        payload: payload, authFailed: false)
}

@Test func redeAcessivelRetornaRedeMesmoComCacheLigado() {
    let decisao = CachePolicy.decidir(
        redeAcessivel: true, optIn: true, sessaoAutenticadaDesbloqueada: true,
        snapshot: snapshotValido(), userID: "u1",
        baseURL: "https://api.exemplo.test", agora: base.addingTimeInterval(60))
    #expect(decisao == .rede)
}

@Test func offlineAutorizadoRetornaData() {
    let decisao = CachePolicy.decidir(
        redeAcessivel: false, optIn: true, sessaoAutenticadaDesbloqueada: true,
        snapshot: snapshotValido(), userID: "u1",
        baseURL: "https://api.exemplo.test", agora: base.addingTimeInterval(3600))
    #expect(decisao == .snapshot(data: payload, createdAt: base))
}

@Test func vencimentoNoLimiteDe24hFicaIndisponivel() {
    // Idade exatamente 24h viola "< 24h"; 1 segundo antes ainda vale.
    let borda = CachePolicy.decidir(
        redeAcessivel: false, optIn: true, sessaoAutenticadaDesbloqueada: true,
        snapshot: snapshotValido(), userID: "u1",
        baseURL: "https://api.exemplo.test",
        agora: base.addingTimeInterval(CachePolicy.maxSnapshotAge))
    #expect(borda == .indisponivel)
    let valida = CachePolicy.decidir(
        redeAcessivel: false, optIn: true, sessaoAutenticadaDesbloqueada: true,
        snapshot: snapshotValido(), userID: "u1",
        baseURL: "https://api.exemplo.test",
        agora: base.addingTimeInterval(CachePolicy.maxSnapshotAge - 1))
    #expect(valida == .snapshot(data: payload, createdAt: base))
}

@Test func relogioRegressivoRejeitaIdadeNegativa() {
    let decisao = CachePolicy.decidir(
        redeAcessivel: false, optIn: true, sessaoAutenticadaDesbloqueada: true,
        snapshot: snapshotValido(), userID: "u1",
        baseURL: "https://api.exemplo.test", agora: base.addingTimeInterval(-1))
    #expect(decisao == .indisponivel)
}

@Test func usuarioDivergenteFicaIndisponivel() {
    let decisao = CachePolicy.decidir(
        redeAcessivel: false, optIn: true, sessaoAutenticadaDesbloqueada: true,
        snapshot: snapshotValido(), userID: "u2",
        baseURL: "https://api.exemplo.test", agora: base.addingTimeInterval(60))
    #expect(decisao == .indisponivel)
}

@Test func servidorAlteradoFicaIndisponivel() {
    let decisao = CachePolicy.decidir(
        redeAcessivel: false, optIn: true, sessaoAutenticadaDesbloqueada: true,
        snapshot: snapshotValido(), userID: "u1",
        baseURL: "https://outro.exemplo.test", agora: base.addingTimeInterval(60))
    #expect(decisao == .indisponivel)
}

@Test func cacheDesligadoOuSessaoBloqueadaFicaIndisponivel() {
    let optInOff = CachePolicy.decidir(
        redeAcessivel: false, optIn: false, sessaoAutenticadaDesbloqueada: true,
        snapshot: snapshotValido(), userID: "u1",
        baseURL: "https://api.exemplo.test", agora: base.addingTimeInterval(60))
    #expect(optInOff == .indisponivel)
    let sessaoBloqueada = CachePolicy.decidir(
        redeAcessivel: false, optIn: true, sessaoAutenticadaDesbloqueada: false,
        snapshot: snapshotValido(), userID: "u1",
        baseURL: "https://api.exemplo.test", agora: base.addingTimeInterval(60))
    #expect(sessaoBloqueada == .indisponivel)
}

@Test func falhaDeAutenticacaoNuncaPermiteLeitura() {
    var comprometido = snapshotValido()
    comprometido.authFailed = true
    let decisao = CachePolicy.decidir(
        redeAcessivel: false, optIn: true, sessaoAutenticadaDesbloqueada: true,
        snapshot: comprometido, userID: "u1",
        baseURL: "https://api.exemplo.test", agora: base.addingTimeInterval(60))
    #expect(decisao == .indisponivel)
}

@Test func chavesVaziasOuAusentesFicamIndisponiveis() {
    let userIDVazio = CachePolicy.decidir(
        redeAcessivel: false, optIn: true, sessaoAutenticadaDesbloqueada: true,
        snapshot: snapshotValido(), userID: "",
        baseURL: "https://api.exemplo.test", agora: base.addingTimeInterval(60))
    #expect(userIDVazio == .indisponivel)
    let urlVazia = CachePolicy.decidir(
        redeAcessivel: false, optIn: true, sessaoAutenticadaDesbloqueada: true,
        snapshot: snapshotValido(), userID: "u1", baseURL: "",
        agora: base.addingTimeInterval(60))
    #expect(urlVazia == .indisponivel)
    let semSnapshot = CachePolicy.decidir(
        redeAcessivel: false, optIn: true, sessaoAutenticadaDesbloqueada: true,
        snapshot: nil, userID: "u1", baseURL: "https://api.exemplo.test",
        agora: base.addingTimeInterval(60))
    #expect(semSnapshot == .indisponivel)
}