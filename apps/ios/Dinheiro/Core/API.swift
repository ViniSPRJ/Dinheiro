import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum APIError: LocalizedError, Equatable {
    case address, accountExists, registration, credentials, expired, forbidden, offline, unavailable, invalidResponse

    var errorDescription: String? {
        switch self {
        case .address: return "Use um endereço HTTPS válido terminado em /api."
        case .accountExists: return "Este e-mail já está cadastrado. Entre com a conta existente ou use outro e-mail."
        case .registration: return "Confira o e-mail e use uma senha de pelo menos 8 caracteres e até 72 bytes."
        case .credentials: return "Confira seu e-mail e sua senha."
        case .expired: return "Sessão expirada. Saia e entre novamente."
        case .forbidden: return "Acesso negado."
        case .invalidResponse: return "Resposta inválida do servidor."
        case .offline: return "Sem conexão com o servidor."
        case .unavailable: return "Não foi possível acessar o servidor. Confira o endereço e tente novamente."
        }
    }
}

final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

actor API {
    private struct Login: Encodable { let email, password: String }
    private struct Token: Decodable { let accessToken: String }

    // Cada instância pertence a uma única tentativa de login e nunca é reutilizada.
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    private let base: URL
    private let session: URLSession
    private let transport: Transport
    private var token: String?
    private var started = false
    private var closed = false
    private var revision = 0
    private var refreshAttempt = 0
    private var refreshing: Task<String, Error>?
    private let onExpiration: @Sendable () async -> Void

    init(address: String, configuration: URLSessionConfiguration = .ephemeral,
         transport: Transport? = nil, onExpiration: @escaping @Sendable () async -> Void = {}) throws {
        base = try ServerAddress.validate(address)
        let isolated = URLSessionConfiguration.ephemeral
        isolated.protocolClasses = configuration.protocolClasses
        isolated.urlCache = nil
        isolated.urlCredentialStorage = nil
        isolated.timeoutIntervalForRequest = 20
        let session = URLSession(configuration: isolated, delegate: NoRedirects(), delegateQueue: nil)
        self.session = session
        self.transport = transport ?? { try await session.data(for: $0) }
        self.onExpiration = onExpiration
    }

    deinit { session.invalidateAndCancel() }

    func login(email: String, password: String, registering: Bool = false) async throws {
        if registering && (password.count < 8 || password.utf8.count > 72) { throw APIError.registration }
        try Task.checkCancellation()
        guard !started, !closed else { throw APIError.expired }
        started = true
        let body = try JSONEncoder().encode(Login(email: email, password: password))
        let response: Token = try await request(registering ? "auth/signup" : "auth/login", body: body)
        guard !closed else { throw APIError.expired }
        guard !response.accessToken.isEmpty else { throw APIError.invalidResponse }
        token = response.accessToken
    }

    private func close() {
        closed = true
        token = nil
        refreshing?.cancel()
        refreshing = nil
    }

    func logout() async {
        guard !closed else { return }
        let previous = token
        close()
        if let previous {
            _ = try? await send("auth/logout", body: Data("{}".utf8), bearer: previous)
        }
        session.invalidateAndCancel()
    }

    private func expire() async {
        guard !closed else { return }
        close()
        session.invalidateAndCancel()
        await onExpiration()
    }

    func get<T: Decodable & Sendable>(_ path: String, page: Int? = nil, query: [URLQueryItem] = []) async throws -> T {
        guard let current = token, !closed else { throw APIError.expired }
        let initial = revision
        do {
            return try await request(path, page: page, query: query, bearer: current)
        } catch APIError.expired {
            try Task.checkCancellation()
            guard !closed else { throw APIError.expired }
            if revision == initial { try await renew(initial) }
            guard !closed, let renewed = token else { throw APIError.expired }
            do {
                return try await request(path, page: page, query: query, bearer: renewed)
            } catch APIError.expired {
                await expire()
                throw APIError.expired
            }
        }
    }

    /// Antes de reexibir dados, validar também a credencial renovável.
    func revalidateSession() async throws {
        try Task.checkCancellation()
        guard !closed, token != nil else { throw APIError.expired }
        try await renew(revision)
        try Task.checkCancellation()
        guard !closed else { throw APIError.expired }
    }

    private func renew(_ initial: Int) async throws {
        let task: Task<String, Error>
        if let refreshing {
            task = refreshing
        } else {
            refreshAttempt += 1
            task = Task {
                try Task.checkCancellation()
                let response: Token = try await self.request("auth/refresh-token", body: Data("{}".utf8))
                guard !response.accessToken.isEmpty else { throw APIError.invalidResponse }
                return response.accessToken
            }
            refreshing = task
        }
        let attempt = refreshAttempt
        do {
            let updated = try await task.value
            guard !closed else { throw APIError.expired }
            if revision == initial {
                token = updated
                revision += 1
                refreshing = nil
            }
        } catch {
            guard !closed else { throw APIError.expired }
            if attempt == refreshAttempt { refreshing = nil }
            if error as? APIError == .expired { await expire() }
            throw error
        }
    }

    private func request<T: Decodable>(_ path: String, page: Int? = nil, query: [URLQueryItem] = [],
                                       body: Data? = nil, bearer: String? = nil) async throws -> T {
        guard !closed else { throw APIError.expired }
        let bytes = try await send(path, page: page, query: query, body: body, bearer: bearer)
        guard !closed else { throw APIError.expired }
        try Task.checkCancellation()
        guard let envelope = try? JSONDecoder().decode(Envelope<T>.self, from: bytes),
              envelope.status == "success" else { throw APIError.invalidResponse }
        return envelope.data
    }

    private func send(_ path: String, page: Int? = nil, query: [URLQueryItem] = [], body: Data? = nil, bearer: String? = nil) async throws -> Data {
        var url = base.appendingPathComponent(path)
        if !query.isEmpty { url.append(queryItems: query) }
        if let page { url.append(queryItems: [URLQueryItem(name: "page", value: String(page))]) }
        var request = URLRequest(url: url)
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        let result: (Data, URLResponse)
        try Task.checkCancellation()
        do { result = try await transport(request) }
        catch {
            if closed { throw APIError.expired }
            try Task.checkCancellation()
            if body == nil, let network = error as? URLError,
               [.notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
                .cannotFindHost, .dnsLookupFailed].contains(network.code) {
                throw APIError.offline
            }
            throw APIError.unavailable
        }
        if closed && path != "auth/logout" { throw APIError.expired }
        try Task.checkCancellation()
        guard let http = result.1 as? HTTPURLResponse else { throw APIError.unavailable }
        switch http.statusCode {
        case 200...299: return result.0
        case 400 where path == "auth/signup": throw APIError.registration
        case 409 where path == "auth/signup": throw APIError.accountExists
        case 401: throw path == "auth/login" ? APIError.credentials : APIError.expired
        case 403: throw APIError.forbidden
        default: throw APIError.unavailable
        }
    }
}
