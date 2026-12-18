#if os(macOS)
import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Dinheiro

private final class LiquidityServer: @unchecked Sendable {
    private let lock = NSLock()
    private var storedRequests: [URLRequest] = []
    let body: String

    init(body: String) { self.body = body }

    func record(_ request: URLRequest) {
        lock.lock(); storedRequests.append(request); lock.unlock()
    }

    var requests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return storedRequests }
}

private let version = String(repeating: "a", count: 64)

/// R$ 100.000,00 líquidos − R$ 20.000,00 comprometidos = R$ 80.000,00.
/// Essenciais: 40.000,00 + 40.000,00 + 40.000,01 = 120.000,01 em 3 meses.
private func payload(ptax: String? = #"{"date":"2026-12-17","version":"ptax-1","rate":"5.00"}"#,
                     novemberComplete: Bool = true) -> String {
    """
    {"status":"success","data":{
      "version":"\(version)","asOf":"2026-12-17","currency":"BRL","coverageReady":true,"issues":[],
      "liquidAccounts":[
        {"id":"acc-1","name":"Conta Principal","kind":"CHECKING","currency":"BRL","balance":"60000.00"},
        {"id":"acc-2","name":"Poupança","kind":"SAVINGS","currency":"BRL","balance":"40000.00"}],
      "commitments":[
        {"id":"com-1","name":"Meta viagem","accountId":"acc-2","currency":"BRL","amount":"20000.00"}],
      "months":[
        {"month":"2026-09","complete":true,"entries":[
          {"id":"e-sep","date":"2026-09-10","description":"Aluguel","currency":"BRL","amount":"40000.00","kind":"essential"}]},
        {"month":"2026-10","complete":true,"entries":[
          {"id":"e-oct","date":"2026-10-10","description":"Aluguel","currency":"BRL","amount":"40000.00","kind":"essential"}]},
        {"month":"2026-11","complete":\(novemberComplete),"entries":[
          {"id":"e-nov","date":"2026-11-10","description":"Aluguel","currency":"BRL","amount":"40000.01","kind":"essential"}]}],
      "ptax":\(ptax ?? "null")}}
    """
}

@MainActor private func signedIn(_ server: LiquidityServer) async throws -> (SessionStore, FinanceRepository) {
    let store = SessionStore(transport: { request in
        let url = try #require(request.url)
        let ok = { (body: String) in
            (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        if url.lastPathComponent == "login" { return ok(#"{"status":"success","data":{"accessToken":"synthetic"}}"#) }
        if url.lastPathComponent == "logout" { return ok(#"{"status":"success","data":{}}"#) }
        server.record(request)
        #expect(request.httpMethod == "GET" || request.httpMethod == nil)
        #expect(request.httpBody == nil)
        #expect(url.path == "/api/analytics/liquidity-test-preview")
        return ok(server.body)
    }, authenticate: { true })
    try await store.signIn(URL(string: "https://demo.invalid/api")!, "synthetic@example.invalid", "synthetic")
    return (store, try #require(FinanceRepository(session: store)))
}

private func dec(_ text: String) -> Decimal { Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))! }

@MainActor struct LiquiditySessionTests {
    @Test func authenticatedSessionComputesExactCoverageAndRoundsBudgetUp() async throws {
        let server = LiquidityServer(body: payload())
        let (store, repository) = try await signedIn(server)
        defer { withExtendedLifetime(store) {} }

        let snapshot = try await repository.liquidityTestPreview()
        #expect(server.requests.count == 1)
        var review = try LiquidityReview(snapshot: snapshot, goalMonths: 6)
        let result = try review.evaluate()
        #expect(result.liquidCents == 10_000_000)
        #expect(result.committedCents == 2_000_000)
        #expect(result.availableCents == 8_000_000)
        #expect(result.totalEssentialCents == 12_000_001)
        // 120.000,01 ÷ 3 = 40.000,00333… → arredonda para cima ao centavo.
        #expect(result.monthlyBudgetCents == 4_000_001)
        let coverage = try #require(result.coverage)
        #expect(coverage.target == dec("240000.06"))
        #expect(coverage.gap == dec("160000.06"))
        #expect(coverage.months == dec("80000") / dec("40000.01"))
        #expect(coverage.progress < 1)

        // Meta de 1 mês: barra limitada a 100%, meses efetivos preservados.
        review.goalMonths = 1
        let capped = try #require(try review.evaluate().coverage)
        #expect(capped.progress == 1)
        #expect(capped.gap == 0)
        #expect(capped.months == dec("80000") / dec("40000.01"))
        #expect(capped.months > 1)
    }

    @Test func reclassificationChangesAverageInMemoryAndResetRestores() async throws {
        let server = LiquidityServer(body: payload())
        let (store, repository) = try await signedIn(server)
        defer { withExtendedLifetime(store) {} }
        var review = try LiquidityReview(snapshot: try await repository.liquidityTestPreview())
        let before = try review.evaluate()
        #expect(review.hasOverrides == false)

        try review.reclassify(entryID: "e-nov", to: .nonEssential)
        #expect(review.hasOverrides)
        let changed = try review.evaluate()
        #expect(changed.totalEssentialCents == 8_000_000)
        #expect(changed.monthlyBudgetCents == 2_666_667)
        #expect(changed.monthSummaries.last?.nonEssentialCents == 4_000_001)

        review.resetClassifications()
        #expect(review.hasOverrides == false)
        #expect(try review.evaluate() == before)
        // Nada além da leitura inicial foi enviado ao servidor.
        #expect(server.requests.count == 1)
    }

    @Test func missingPTAXBlocksConversionButKeepsIndependentBRLCalculation() async throws {
        let server = LiquidityServer(body: payload(ptax: nil))
        let (store, repository) = try await signedIn(server)
        defer { withExtendedLifetime(store) {} }
        let review = try LiquidityReview(snapshot: try await repository.liquidityTestPreview())
        #expect(review.snapshot.ptax == nil)
        #expect(review.convert(1, to: "USD") == nil)
        #expect(review.convert(1, to: "BRL") == 1)
        let result = try review.evaluate()
        #expect(result.currency == "BRL")
        #expect(result.coverage != nil)
        #expect(result.blockingReasons.isEmpty)

        // Com PTAX válido a conversão existe.
        let withRate = LiquidityServer(body: payload())
        let (other, otherRepository) = try await signedIn(withRate)
        defer { withExtendedLifetime(other) {} }
        let converted = try LiquidityReview(snapshot: try await otherRepository.liquidityTestPreview())
        #expect(converted.convert(100, to: "USD") == 20)
    }

    @Test func incompleteMonthOrZeroEssentialAverageSuspendsDiagnosis() async throws {
        let server = LiquidityServer(body: payload(novemberComplete: false))
        let (store, repository) = try await signedIn(server)
        defer { withExtendedLifetime(store) {} }
        let incomplete = try LiquidityReview(snapshot: try await repository.liquidityTestPreview())
        let suspended = try incomplete.evaluate()
        #expect(suspended.coverage == nil)
        #expect(suspended.monthlyBudgetCents == nil)
        #expect(suspended.blockingReasons.contains("Histórico incompleto em 2026-11."))

        let full = LiquidityServer(body: payload())
        let (other, otherRepository) = try await signedIn(full)
        defer { withExtendedLifetime(other) {} }
        var review = try LiquidityReview(snapshot: try await otherRepository.liquidityTestPreview())
        for id in ["e-sep", "e-oct", "e-nov"] { try review.reclassify(entryID: id, to: .internalTransfer) }
        let zero = try review.evaluate()
        #expect(zero.coverage == nil)
        #expect(zero.blockingReasons == ["Média de despesas essenciais igual a zero."])
    }

    @Test func forbiddenStatusSurfacesAsForbiddenError() async throws {
        let store = SessionStore(transport: { request in
            let url = try #require(request.url)
            let status = url.lastPathComponent == "login" || url.lastPathComponent == "logout" ? 200 : 403
            let body = status == 200 ? #"{"status":"success","data":{"accessToken":"synthetic"}}"# : "{}"
            #expect(status == 200 || url.path == "/api/analytics/liquidity-test-preview")
            return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }, authenticate: { true })
        try await store.signIn(URL(string: "https://demo.invalid/api")!, "synthetic@example.invalid", "synthetic")
        let repository = try #require(FinanceRepository(session: store))
        do {
            _ = try await repository.liquidityTestPreview()
            Issue.record("HTTP 403 foi aceito")
        } catch APIError.forbidden {}
    }

    @Test func lockedOrSignedOutSessionBlocksLiquidityRead() async throws {
        let server = LiquidityServer(body: payload())
        let (store, repository) = try await signedIn(server)
        _ = try await repository.liquidityTestPreview()
        #expect(server.requests.count == 1)

        store.lock()
        do {
            _ = try await repository.liquidityTestPreview()
            Issue.record("A sessão bloqueada permitiu ler a liquidez")
        } catch APIError.expired {}
        #expect(server.requests.count == 1)

        let (other, otherRepository) = try await signedIn(server)
        other.signOut()
        do {
            _ = try await otherRepository.liquidityTestPreview()
            Issue.record("A sessão encerrada permitiu ler a liquidez")
        } catch APIError.expired {}
        #expect(server.requests.count == 1)
    }

    @Test func viewsRenderInHostingView() async throws {
        let server = LiquidityServer(body: payload())
        let (store, repository) = try await signedIn(server)
        defer { withExtendedLifetime(store) {} }
        let load: @Sendable () async throws -> LiquiditySnapshot = { try await repository.liquidityTestPreview() }

        let preview = NSHostingView(rootView: ReservePreview(loadAuthenticated: load))
        preview.frame = NSRect(x: 0, y: 0, width: 680, height: 640)
        preview.layoutSubtreeIfNeeded()
        #expect(preview.fittingSize.width > 0)

        let authenticated = NSHostingView(rootView: LiquidityAuthenticatedView(load: load, accent: .indigo))
        authenticated.frame = NSRect(x: 0, y: 0, width: 680, height: 640)
        authenticated.layoutSubtreeIfNeeded()
        #expect(authenticated.fittingSize.height > 0)

        // Compatibilidade: a demonstração isolada continua sem carregador.
        let demo = NSHostingView(rootView: ReservePreview())
        demo.frame = NSRect(x: 0, y: 0, width: 620, height: 600)
        demo.layoutSubtreeIfNeeded()
        #expect(demo.fittingSize.width > 0)
    }

    @Test func errorMessagesAreClearAndLocalized() {
        #expect(LiquidityAuthenticatedView.message(for: APIError.expired) == "Sessão expirada ou bloqueada. Entre novamente.")
        #expect(LiquidityAuthenticatedView.message(for: APIError.forbidden) == "Acesso de teste da Liquidez não habilitado para esta sessão.")
        #expect(LiquidityAuthenticatedView.message(for: APIError.invalidResponse) == "Os dados de liquidez não passaram na conferência de integridade.")
        #expect(LiquidityAuthenticatedView.message(for: CancellationError()) == "Consulta cancelada.")
        #expect(LiquidityAuthenticatedView.message(for: APIError.offline) == "Não foi possível consultar a liquidez de teste.")
    }
}
#endif
