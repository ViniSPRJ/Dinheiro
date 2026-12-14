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
    private(set) var pendingImport: (draft: BankImportDraft, batchId: String)?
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
        pendingImport = nil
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
        try await idempotent(path, page: page, query: query)
    }

    private func idempotent<T: Decodable & Sendable>(_ path: String, page: Int? = nil,
        query: [URLQueryItem] = [], body: Data? = nil) async throws -> T {
        guard let current = token, !closed else { throw APIError.expired }
        let initial = revision
        do {
            return try await request(path, page: page, query: query, body: body, bearer: current)
        } catch APIError.expired {
            try Task.checkCancellation()
            guard !closed else { throw APIError.expired }
            if revision == initial { try await renew(initial) }
            guard !closed, let renewed = token else { throw APIError.expired }
            do {
                return try await request(path, page: page, query: query, body: body, bearer: renewed)
            } catch APIError.expired {
                await expire()
                throw APIError.expired
            }
        }
    }

    func ledgerPreview(version: String, pairs: [WealthPair], purchases: [WealthPurchase]) async throws -> WealthLedger {
        struct Review: Encodable { let version: String; let pairs: [WealthPair]; let purchases: [WealthPurchase] }
        let body = try JSONEncoder().encode(Review(version: version, pairs: pairs, purchases: purchases))
        return try await idempotent("analytics/wealth-ledger/preview", body: body)
    }

    func createCheckingAccount(name: String, currency: String, opening: Decimal) async throws -> AccountsDTO.Account {
        struct NewAccount: Encodable {
            let name, currency: String
            let initialBalance: Decimal
            let onlyIfNoActive = true
            let type = "CHECKING"
        }
        struct Created: Decodable { let account: AccountsDTO.Account }
        guard let current = token, !closed else { throw APIError.expired }
        let body = try JSONEncoder().encode(NewAccount(name: name, currency: currency, initialBalance: opening))
        let created: Created = try await request("accounts", body: body, bearer: current)
        return created.account
    }

    // No automatic replay of writes, including after an expired access token.
    func bankImport(_ draft: BankImportDraft, batchId: String?) async throws -> BankImportResult {
        struct Confirmation: Encodable { let draft: BankImportDraft; let batchId: String }
        guard let current = token, !closed else { throw APIError.expired }
        guard pendingImport == nil else { throw ImportFailure.pending }
        let encoder = JSONEncoder()
        if let batchId {
            let body = try encoder.encode(Confirmation(draft: draft, batchId: batchId))
            try Task.checkCancellation()
            pendingImport = (draft, batchId)
            do {
                return try await request("transactions/import", body: body, bearer: current)
            } catch ImportFailure.rejected {
                pendingImport = nil
                throw ImportFailure.rejected
            }
        }
        return try await idempotent("transactions/import/preview", body: encoder.encode(draft))
    }

    enum ImportFailure: Error { case rejected, pending }

    func resolveImport(_ batchId: String) async throws -> BankImportResult {
        struct Resolution: Encodable { let draft: BankImportDraft; let batchId: String }
        guard !closed, let pendingImport,
              pendingImport.batchId == batchId else { throw APIError.expired }
        let body = try JSONEncoder().encode(Resolution(draft: pendingImport.draft, batchId: batchId))
        return try await idempotent("transactions/import/resolve", body: body)
    }

    func acknowledgeImport(_ batchId: String) {
        if pendingImport?.batchId == batchId { pendingImport = nil }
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
        if path == "transactions/import", [400, 401, 403, 404, 409].contains(http.statusCode) {
            throw ImportFailure.rejected
        }
        switch http.statusCode {
        case 200...299: return result.0
        case 400 where path == "auth/signup": throw APIError.registration
        case 409 where path == "auth/signup": throw APIError.accountExists
        case 409 where path == "goals/reserve-preview": throw APIError.invalidResponse
        case 401: throw path == "auth/login" ? APIError.credentials : APIError.expired
        case 403: throw APIError.forbidden
        default: throw APIError.unavailable
        }
    }
}
