import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Dados sintéticos. Nenhuma chamada de rede: o transporte é injetado e roteirizado por caminho.
private let loginBody = #"{"status":"success","data":{"accessToken":"synthetic-access"}}"#
private let renewedBody = #"{"status":"success","data":{"accessToken":"synthetic-renewed"}}"#
private let accountsBody = #"{"status":"success","data":{"accounts":[{"id":"a1","name":"Conta sintética","institution":null,"currency":"BRL","currentBalance":"125.50","isActive":true,"isArchived":false}]}}"#

/// Respostas roteirizadas. Cada lista é consumida em ordem; quando acaba, responde sucesso.
private actor ScriptedServer {
    enum Outcome: Sendable {
        case ok
        case offline
        case status(Int)
    }

    private var accounts: [Outcome]
    private var refreshes: [Outcome]

    init(accounts: [Outcome], refreshes: [Outcome] = []) {
        self.accounts = accounts
        self.refreshes = refreshes
    }

    func respond(_ request: URLRequest) throws -> (Data, URLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        switch url.lastPathComponent {
        case "accounts":
            let outcome = Self.pop(&accounts)
            return try reply(url, outcome, body: accountsBody)
        case "refresh-token":
            let outcome = Self.pop(&refreshes)
            return try reply(url, outcome, body: renewedBody)
        case "login":
            return try reply(url, .ok, body: loginBody)
        default:
            return try reply(url, .ok, body: #"{"status":"success","data":{}}"#)
        }
    }

    private static func pop(_ list: inout [Outcome]) -> Outcome {
        list.isEmpty ? .ok : list.removeFirst()
    }

    private func reply(_ url: URL, _ outcome: Outcome, body: String) throws -> (Data, URLResponse) {
        switch outcome {
        case .offline:
            throw URLError(.notConnectedToInternet)
        case .status(let code):
            return (Data(), HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!)
        case .ok:
            return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }
}

@MainActor
private func signedInStore(_ server: ScriptedServer) async throws -> SessionStore {
    let store = SessionStore(transport: { request in try await server.respond(request) },
                             authenticate: { true })
    try await store.signIn(URL(string: "https://demo.invalid/api")!, "sample@example.invalid", "synthetic")
    return store
}

/// Verifica que a operação falha com o erro esperado e nenhum outro.
@MainActor
private func expectFailure(_ expected: APIError, _ operation: () async throws -> Void) async {
    do {
        try await operation()
        Issue.record("Esperava \(expected), mas a operação foi concluída")
    } catch let error as APIError where error == expected {
    } catch {
        Issue.record("Erro inesperado: \(error)")
    }
}

// Perda temporária de conexão: a sessão continua e as contas voltam na mesma sessão.
@MainActor @Test func temporaryLossKeepsSessionAndAccountsRecoverInSameSession() async throws {
    let server = ScriptedServer(accounts: [.offline, .ok])
    let store = try await signedInStore(server)
    let repo = try #require(FinanceRepository(session: store))

    await expectFailure(.offline) { _ = try await repo.accounts() }
    #expect(store.phase == .signedIn)
    #expect(store.client != nil)
    #expect(store.notice == nil)

    let recovered = try await repo.accounts()
    #expect(recovered.accounts.map(\.id) == ["a1"])
    #expect(store.phase == .signedIn)
}

// Queda durante a renovação não é expiração: a sessão fica, e uma renovação posterior recupera as contas.
@MainActor @Test func renewalLossIsTemporaryAndLaterRenewalRecovers() async throws {
    let server = ScriptedServer(accounts: [.status(401), .status(401), .ok], refreshes: [.offline, .ok])
    let store = try await signedInStore(server)
    let repo = try #require(FinanceRepository(session: store))

    await expectFailure(.unavailable) { _ = try await repo.accounts() }
    #expect(store.phase == .signedIn)
    #expect(store.client != nil)
    #expect(store.notice == nil)

    let recovered = try await repo.accounts()
    #expect(recovered.accounts.map(\.id) == ["a1"])
    #expect(store.phase == .signedIn)
}

// Expiração definitiva: 401 nas contas e 401 na renovação encerram a sessão e removem o acesso ao repositório.
@MainActor @Test func unauthorizedAccountsWithFailedRenewalExpiresSession() async throws {
    let server = ScriptedServer(accounts: [.status(401)], refreshes: [.status(401)])
    let store = try await signedInStore(server)
    let repo = try #require(FinanceRepository(session: store))

    await expectFailure(.expired) { _ = try await repo.accounts() }
    #expect(store.phase == .signedOut)
    #expect(store.client == nil)
    #expect(store.notice == "Sessão expirada. Entre novamente.")
    #expect(FinanceRepository(session: store) == nil)
}

@MainActor @Test func serverErrorsMustNotEnableOfflineBalances() async throws {
    let server = ScriptedServer(accounts: [.status(429), .status(500), .status(403)])
    let store = try await signedInStore(server)
    let repo = try #require(FinanceRepository(session: store))
    await expectFailure(.unavailable) { _ = try await repo.accounts() }
    await expectFailure(.unavailable) { _ = try await repo.accounts() }
    await expectFailure(.forbidden) { _ = try await repo.accounts() }
}

@MainActor @Test func historicalPTAXUsesAuthenticatedCivilPathAndExpiresOnLock() async throws {
    let store = SessionStore(transport: { request in
        let url = try #require(request.url)
        let body: String
        if url.lastPathComponent == "login" {
            body = loginBody
        } else {
            #expect(url.path == "/api/analytics/ptax/2024-03-02")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-access")
            body = #"{"status":"success","data":{"start":"2024-03-02","end":"2024-03-02","observations":[],"previous":{"date":"2024-03-01","rate":"4.9596"}}}"#
        }
        return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    })
    try await store.signIn(URL(string: "https://demo.invalid/api")!, "sample@example.invalid", "synthetic")
    let repository = try #require(FinanceRepository(session: store))
    let selected = try #require(ISO8601DateFormatter().date(from: "2024-03-03T02:30:00Z"))
    let quote = try await repository.historicalQuote(on: selected)
    #expect(quote?.date == "2024-03-01")
    #expect(quote?.rate.value == Decimal(49596) / 10000)
    store.lock()
    await expectFailure(.expired) { _ = try await repository.historicalQuote(on: selected) }
}

@MainActor @Test func planningIncludesCompletedGoalsWithoutAssumingCurrency() async throws {
    let store = SessionStore(transport: { request in
        let url = try #require(request.url)
        let body: String
        if url.lastPathComponent == "login" {
            body = loginBody
        } else {
            #expect(url.path == "/api/goals")
            #expect(url.query == "includeCompleted=true")
            body = #"{"status":"success","data":{"goals":[{"id":"g","name":"Viagem","targetAmount":100,"currentAmount":100,"targetDate":"2026-01-20T00:00:00.000Z","percentComplete":100,"isCompleted":true}]}}"#
        }
        return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    })
    try await store.signIn(URL(string: "https://demo.invalid/api")!, "sample@example.invalid", "synthetic")
    let repository = try #require(FinanceRepository(session: store))
    let goals = try await repository.goals()
    let goal = try #require(goals.goals.first)
    let today = try #require(CivilDay(serverDate: "2026-02-01"))
    #expect(goal.deadlineState(on: today) == .reachedByBalance)
    #expect(goal.currency == nil)
}
