import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum APIError: LocalizedError {
    case address, credentials, expired, unavailable

    var errorDescription: String? {
        switch self {
        case .address: return "Use um endereço HTTPS válido terminado em /api."
        case .credentials: return "Confira seu e-mail e sua senha."
        case .expired: return "Sessão expirada. Saia e entre novamente."
        case .unavailable: return "Não foi possível acessar o servidor. Confira o endereço e tente novamente."
        }
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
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

    private let base: URL
    private let session: URLSession
    private var token: String?
    private var refreshing: Task<String, Error>?

    init(address: String, configuration: URLSessionConfiguration = .ephemeral) throws {
        guard let url = URL(string: address), let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.lastPathComponent == "api" else { throw APIError.address }
        var allowed = url.scheme == "https"
        #if DEBUG
        allowed = allowed || (url.scheme == "http" && ["localhost", "127.0.0.1"].contains(host))
        #endif
        guard allowed else { throw APIError.address }
        base = url
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 20
        session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func login(email: String, password: String) async throws {
        let body = try JSONEncoder().encode(Login(email: email, password: password))
        let response: Token = try await request("auth/login", body: body)
        token = response.accessToken
    }

    func logout() async {
        let previous = token
        token = nil
        refreshing?.cancel()
        _ = try? await send("auth/logout", body: Data("{}".utf8), bearer: previous)
        session.invalidateAndCancel()
    }

    func get<T: Decodable>(_ path: String, page: Int? = nil) async throws -> T {
        guard let current = token else { throw APIError.expired }
        do {
            return try await request(path, page: page, bearer: current)
        } catch APIError.expired {
            if token == current {
                if refreshing == nil {
                    refreshing = Task {
                        let response: Token = try await request("auth/refresh-token", body: Data("{}".utf8))
                        return response.accessToken
                    }
                }
                defer { refreshing = nil }
                guard let task = refreshing else { throw APIError.expired }
                let updated = try await task.value
                guard token != nil else { throw APIError.expired }
                token = updated
            }
            guard let renewed = token else { throw APIError.expired }
            return try await request(path, page: page, bearer: renewed)
        }
    }

    private func request<T: Decodable>(_ path: String, page: Int? = nil,
                                       body: Data? = nil, bearer: String? = nil) async throws -> T {
        let bytes = try await send(path, page: page, body: body, bearer: bearer)
        return try JSONDecoder().decode(Envelope<T>.self, from: bytes).data
    }

    private func send(_ path: String, page: Int? = nil, body: Data? = nil, bearer: String? = nil) async throws -> Data {
        var url = base.appendingPathComponent(path)
        if let page { url.append(queryItems: [URLQueryItem(name: "page", value: String(page))]) }
        var request = URLRequest(url: url)
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        let (bytes, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.unavailable }
        if http.statusCode == 401 { throw path == "auth/login" ? APIError.credentials : APIError.expired }
        guard (200...299).contains(http.statusCode) else { throw APIError.unavailable }
        return bytes
    }
}
