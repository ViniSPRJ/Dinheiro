#if os(macOS)
import Foundation
import Testing
@testable import Dinheiro

private let signupURL = URL(string: "https://demo.invalid/api")!

private actor SignupServer {
    let status: Int
    private(set) var requests: [String] = []

    init(status: Int) { self.status = status }

    func respond(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = try #require(request.url)
        requests.append("\(request.httpMethod ?? "") \(url.path)")
        let code = url.path == "/api/auth/login" ? 200 : status
        let response = try #require(HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil))
        if url.path == "/api/auth/signup" {
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let data = try #require(request.httpBody)
            let body = try JSONDecoder().decode([String: String].self, from: data)
            #expect(body == ["email": "new@example.invalid", "password": "Synthetic123!"])
        }
        let payload = code < 300
            ? #"{"status":"success","data":{"accessToken":"test-session"}}"#
            : #"{"status":"error","message":"Synthetic failure"}"#
        return (Data(payload.utf8), response)
    }
}

@MainActor @Test func signupInstallsSessionWithoutSecondLogin() async throws {
    let server = SignupServer(status: 201)
    let store = SessionStore(transport: { try await server.respond($0) })
    try await store.signUp(signupURL, "new@example.invalid", "Synthetic123!")
    #expect(store.phase == .signedIn)
    #expect(store.identity != nil)
    #expect(store.client != nil)
    let requests = await server.requests
    #expect(requests == ["POST /api/auth/signup"])
}

@MainActor @Test(arguments: [409, 500, 503])
func signupFailureNeverRetriesOrLogsIn(status: Int) async {
    let server = SignupServer(status: status)
    let store = SessionStore(transport: { try await server.respond($0) })
    do {
        try await store.signUp(signupURL, "new@example.invalid", "Synthetic123!")
        Issue.record("O cadastro deveria ter falhado")
    } catch let error as APIError {
        #expect(error == (status == 409 ? APIError.accountExists : APIError.unavailable))
    } catch {
        Issue.record("Erro inesperado no cadastro")
    }
    #expect(store.phase == .signedOut)
    #expect(store.identity == nil)
    #expect(store.client == nil)
    let requests = await server.requests
    #expect(requests == ["POST /api/auth/signup"])
}

@MainActor @Test func signupPreservesPreviousAuthenticatedSession() async throws {
    let server = SignupServer(status: 201)
    let store = SessionStore(transport: { try await server.respond($0) })
    try await store.signIn(signupURL, "previous@example.invalid", "Previous123!")
    let previous = try #require(store.client)
    let identity = try #require(store.identity)
    do {
        try await store.signUp(signupURL, "new@example.invalid", "Synthetic123!")
        Issue.record("O cadastro deveria exigir a saída da sessão ativa")
    } catch is APIError {}
    #expect(store.phase == .signedIn)
    #expect(store.identity == identity)
    #expect(store.client === previous)
    let requests = await server.requests
    #expect(requests == ["POST /api/auth/login"])
}
#endif
