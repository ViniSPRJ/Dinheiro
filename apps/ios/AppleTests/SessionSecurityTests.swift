import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

@MainActor
private func authenticatedClient(_ host: String = "demo.invalid", status: Int = 200) async throws -> API {
    let client = try API(address: "https://\(host)/api", transport: { request in
        let url = try #require(request.url)
        if url.lastPathComponent == "logout" { throw URLError(.notConnectedToInternet) }
        let refresh = url.lastPathComponent == "refresh-token"
        let login = url.lastPathComponent == "login" || refresh
        let body = login ? #"{"status":"success","data":{"accessToken":"sample"}}"# :
                           #"{"status":"success","data":{"accounts":[]}}"#
        let response = try #require(HTTPURLResponse(url: url, statusCode: refresh ? status : 200,
                                                    httpVersion: nil, headerFields: nil))
        return (Data(body.utf8), response)
    })
    try await client.login(email: "sample@example.invalid", password: "synthetic")
    return client
}

@MainActor @Test func cancelledAuthenticationKeepsDataHidden() async throws {
    let vault = SessionVault()
    let api = try await authenticatedClient()
    vault.install(api, id: UUID())
    vault.lock()
    let cancelled = await vault.unlock { false }
    #expect(!cancelled && vault.visible == nil)
    let confirmed = await vault.unlock { true }
    #expect(confirmed && vault.visible === api)
    vault.discard()
    let reopened = await vault.unlock { true }
    #expect(!reopened && vault.visible == nil)
}

@MainActor @Test func replacingServerInvalidatesUnlockInProgress() async throws {
    let vault = SessionVault()
    let first = try await authenticatedClient()
    let second = try await authenticatedClient("other.invalid")
    vault.install(first, id: UUID())
    vault.lock()
    let reopened = await vault.unlock {
        vault.install(second, id: UUID())
        vault.lock()
        return true
    }
    #expect(!reopened && vault.visible == nil)
    let current = await vault.unlock { true }
    #expect(current && vault.visible === second)
}

@MainActor @Test func revokedSessionRequiresNewLogin() async throws {
    let vault = SessionVault()
    let revoked = try await authenticatedClient(status: 401)
    vault.install(revoked, id: UUID())
    vault.lock()
    let reopened = await vault.unlock { true }
    #expect(!reopened && vault.id == nil && vault.visible == nil)
    let fresh = try await authenticatedClient()
    vault.install(fresh, id: UUID())
    #expect(vault.visible === fresh)
}

@Test @MainActor
func inaccessibleRepositoryAfterLockOrSignOut() async throws {
    for lock in [true, false] {
        let (started, signal) = AsyncStream.makeStream(of: Void.self)
        let (responses, resume) = AsyncStream.makeStream(of: Void.self)
        let store = SessionStore(transport: { request in
            let url = try #require(request.url)
            var body = #"{"status":"success","data":{"accessToken":"synthetic"}}"#
            if url.lastPathComponent == "accounts" {
                signal.yield()
                for await _ in responses { break }
                body = #"{"status":"success","data":{"accounts":[]}}"#
            }
            return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }, authenticate: { true })
        try await store.signIn(URL(string: "https://demo.invalid/api")!, "a@example.invalid", "synthetic")
        let repo = try #require(FinanceRepository(session: store))
        let pending = Task { try await repo.accounts() }
        for await _ in started { break }
        if lock { store.lock() } else { store.signOut() }
        resume.yield()
        do {
            _ = try await pending.value
            Issue.record("A resposta antiga foi aceita")
        } catch APIError.expired {} catch is CancellationError {}
        #expect(FinanceRepository(session: store) == nil)
    }
}
