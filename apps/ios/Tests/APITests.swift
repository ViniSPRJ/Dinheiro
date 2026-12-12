import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private struct Payload: Decodable, Sendable { let marker: Int }

private actor FakeServer {
    enum Mode { case lateUnauthorized, transient, concurrent, unauthorized, forbidden, serverError, refreshFailure, holdRefresh, holdResult, badEnvelope, redirect }
    let mode: Mode
    private(set) var logins = 0
    private(set) var refreshes = 0
    private(set) var queries = 0
    private(set) var expirations = 0
    private var held: CheckedContinuation<Void, Never>?
    init(_ mode: Mode) { self.mode = mode }

    func client() throws -> API {
        try API(address: "https://demo.invalid/api", transport: { try await self.respond($0) },
                onExpiration: { await self.expired() })
    }
    private func expired() { expirations += 1 }
    func resume() { held?.resume(); held = nil }
    func waitForRequest() async throws {
        for _ in 0..<500 {
            if held != nil { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw APIError.unavailable
    }
    func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try #require(request.url)
        let auth = request.value(forHTTPHeaderField: "Authorization")
        func reply(_ code: Int, _ data: String = "{}") -> (Data, URLResponse) {
            (Data(data.utf8), HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!)
        }
        switch url.path {
        case "/api/auth/login":
            logins += 1
            #expect(request.httpMethod == "POST")
            return reply(200, #"{"status":"success","data":{"accessToken":"first"}}"#)
        case "/api/auth/logout":
            #expect(auth != nil)
            throw URLError(.notConnectedToInternet)
        case "/api/auth/refresh-token":
            #expect(auth == nil)
            refreshes += 1
            if mode == .holdRefresh { await withCheckedContinuation { held = $0 } }
            if mode == .transient && refreshes == 1 { return reply(500) }
            if mode == .refreshFailure { return reply(401) }
            return reply(200, #"{"status":"success","data":{"accessToken":"second"}}"#)
        default:
            queries += 1
            #expect(request.httpMethod == "GET")
            switch mode {
            case .lateUnauthorized:
                await withCheckedContinuation { held = $0 }
                return reply(401)
            case .transient:
                if auth == "Bearer first" { return reply(401) }
            case .concurrent:
                if auth == "Bearer first" {
                    if queries == 1 { await withCheckedContinuation { held = $0 } }
                    else { resume() }
                    return reply(401)
                }
                #expect(auth == "Bearer second")
            case .unauthorized, .holdRefresh, .refreshFailure: return reply(401)
            case .forbidden: return reply(403)
            case .serverError: return reply(500)
            case .redirect: return reply(302)
            case .badEnvelope: return reply(200, #"{"status":"error","data":{"marker":1}}"#)
            case .holdResult: await withCheckedContinuation { held = $0 }
            }
            return reply(200, #"{"status":"success","data":{"marker":7}}"#)
        }
    }
}

private func signedIn(_ server: FakeServer) async throws -> API {
    let client = try await server.client()
    try await client.login(email: "demo@example.invalid", password: "synthetic")
    return client
}

@Test(.timeLimit(.minutes(1))) func simultaneousUnauthorizedRequestsShareRefresh() async throws {
    let server = FakeServer(.concurrent)
    let api = try await signedIn(server)
    async let a: Payload = api.get("a")
    async let b: Payload = api.get("b")
    let results = try await (a, b)
    #expect(results.0.marker == 7 && results.1.marker == 7)
    #expect(await server.refreshes == 1)
    #expect(await server.queries == 4)
}

@Test func unauthorizedRetryOrRevokedCookieEndsSession() async throws {
    for mode in [FakeServer.Mode.unauthorized, .refreshFailure] {
        let server = FakeServer(mode)
        let api = try await signedIn(server)
        for _ in 0..<2 {
            await #expect(throws: APIError.expired) { try await api.get("x") as Payload }
        }
        #expect(await server.expirations == 1)
        #expect(await server.refreshes == 1)
        #expect(await server.queries == (mode == .unauthorized ? 2 : 1))
    }
}

@Test func errorsDoNotTriggerRefresh() async throws {
    let cases: [(FakeServer.Mode, APIError)] = [(.forbidden, .forbidden), (.serverError, .unavailable),
        (.badEnvelope, .invalidResponse), (.redirect, .unavailable)]
    for (mode, expected) in cases {
        let server = FakeServer(mode)
        let api = try await signedIn(server)
        await #expect(throws: expected) { try await api.get("x") as Payload }
        #expect(await server.refreshes == 0)
        #expect(await server.expirations == 0)
    }
}

@Test func offlineLogoutDiscardsLateRefreshAndLateResults() async throws {
    for mode in [FakeServer.Mode.holdRefresh, .holdResult] {
        let server = FakeServer(mode)
        let api = try await signedIn(server)
        let pending = Task { try await api.get("x") as Payload }
        try await server.waitForRequest()
        await api.logout()
        await server.resume()
        await #expect(throws: APIError.expired) { try await pending.value }
        await #expect(throws: APIError.expired) { try await api.get("x") as Payload }
        #expect(await server.queries == 1)
    }
}

@Test func transientRenewalFailureAllowsRetry() async throws {
    let server = FakeServer(.transient)
    let api = try await signedIn(server)
    await #expect(throws: APIError.unavailable) { try await api.get("x") as Payload }
    #expect(await server.expirations == 0)
    let value: Payload = try await api.get("x")
    #expect(value.marker == 7)
    #expect(await server.refreshes == 2)
}

@Test func cancelledLoginNeverReachesTransport() async throws {
    let server = FakeServer(.concurrent)
    let api = try await server.client()
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        try await api.login(email: "demo@example.invalid", password: "synthetic")
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(await server.logins == 0)
}

@Test func delegateRejectsRedirection() async throws {
    let url = try #require(URL(string: "https://demo.invalid/api"))
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    let task = session.dataTask(with: url)
    let response = try #require(HTTPURLResponse(url: url, statusCode: 307, httpVersion: nil, headerFields: nil))
    let next: URLRequest? = await withCheckedContinuation { continuation in
        NoRedirects().urlSession(session, task: task, willPerformHTTPRedirection: response,
                                 newRequest: URLRequest(url: url)) { continuation.resume(returning: $0) }
    }
    #expect(next == nil)
}

@Test func cancelledReadDoesNotStartRefresh() async throws {
    let server = FakeServer(.lateUnauthorized)
    let api = try await signedIn(server)
    let pending = Task { try await api.get("x") as Payload }
    try await server.waitForRequest()
    pending.cancel()
    await server.resume()
    await #expect(throws: CancellationError.self) { try await pending.value }
    #expect(await server.refreshes == 0)
    #expect(await server.expirations == 0)
}
