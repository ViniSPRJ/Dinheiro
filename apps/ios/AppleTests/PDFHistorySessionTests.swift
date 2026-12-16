import Foundation
import Testing
@testable import Dinheiro

#if os(macOS)
private final class PDFHistoryRequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [URLRequest] = []

    func append(_ request: URLRequest) {
        lock.lock()
        stored.append(request)
        lock.unlock()
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

private func pdfHistoryPayload(version: String, asOf: String?) -> String {
    let asOfField = asOf.map { "\"asOf\":\"\($0)\"," } ?? ""
    return """
    {"status":"success","data":{
      \(asOfField)"version":"\(version)","coverageReady":true,
      "accounts":[{"id":"checking-synthetic","name":"Caixa sintética","kind":"CHECKING","currency":"BRL",
                   "opening":100,"closing":100,"expected":100,"difference":0}],
      "totals":[{"currency":"BRL","opening":100,"closing":100,"income":0,"expense":0,
                 "internalTransfers":0,"cardPayments":0,"pendingCredits":0,"pendingDebits":0,
                 "unsplitDebt":0,"purchases":0,"principal":0,"interest":0,"difference":0}],
      "entries":[],"positions":[],"issues":[],"availablePurchases":[]}}
    """
}

@MainActor @Test func pdfTestHistoryUsesReadOnlyEndpointAndHonorsSessionLock() async throws {
    let payload = pdfHistoryPayload(version: String(repeating: "b", count: 64), asOf: "2026-06-30")
    let requests = PDFHistoryRequestRecorder()
    let store = SessionStore(transport: { request in
        let url = try #require(request.url)
        if url.lastPathComponent == "login" {
            return (Data(#"{"status":"success","data":{"accessToken":"synthetic"}}"#.utf8),
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        requests.append(request)
        #expect(url.path == "/api/analytics/pdf-test-history")
        #expect(url.query == nil)
        #expect(request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic")
        return (Data(payload.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }, authenticate: { true })

    try await store.signIn(URL(string: "https://demo.invalid/api")!, "synthetic@example.invalid", "synthetic")
    let repository = try #require(FinanceRepository(session: store))
    let history = try await repository.pdfTestHistory()
    #expect(history.version == String(repeating: "b", count: 64))
    #expect(requests.requests.count == 1)

    store.lock()
    do {
        _ = try await repository.pdfTestHistory()
        Issue.record("A sessão bloqueada permitiu ler o histórico PDF")
    } catch APIError.expired {}
    #expect(requests.requests.count == 1)
}

@MainActor @Test func pdfTestHistoryRejectsMalformedVersionAndAsOfMetadata() async throws {
    let malformedMetadata: [(version: String, asOf: String)] = [
        ("", "2026-06-30"),
        (String(repeating: "b", count: 63), "2026-06-30"),
        (String(repeating: "b", count: 65), "2026-06-30"),
        (String(repeating: "B", count: 64), "2026-06-30"),
        (String(repeating: "z", count: 64), "2026-06-30"),
        (String(repeating: "b", count: 64), "2026-02-30"),
        (String(repeating: "b", count: 64), "06/30/2026"),
        (String(repeating: "b", count: 64), "2026-06-30T00:00:00.000Z")
    ]

    for (version, asOf) in malformedMetadata {
        let payload = pdfHistoryPayload(version: version, asOf: asOf)
        let requests = PDFHistoryRequestRecorder()
        let store = SessionStore(transport: { request in
            let url = try #require(request.url)
            if url.lastPathComponent == "login" {
                return (Data(#"{"status":"success","data":{"accessToken":"synthetic"}}"#.utf8),
                        HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            requests.append(request)
            #expect(url.path == "/api/analytics/pdf-test-history")
            #expect(url.query == nil)
            #expect(request.httpBody == nil)
            return (Data(payload.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }, authenticate: { true })

        try await store.signIn(URL(string: "https://demo.invalid/api")!, "synthetic@example.invalid", "synthetic")
        let repository = try #require(FinanceRepository(session: store))
        do {
            _ = try await repository.pdfTestHistory()
            Issue.record("O histórico aceitou metadados inválidos: version=\(version), asOf=\(asOf)")
        } catch let error as APIError {
            #expect(error == .invalidResponse)
        } catch {
            Issue.record("O histórico falhou pelo motivo incorreto: \(error)")
        }
        #expect(requests.requests.count == 1)
    }

    let missingAsOfPayload = pdfHistoryPayload(version: String(repeating: "b", count: 64), asOf: nil)
    let missingAsOfRequests = PDFHistoryRequestRecorder()
    let missingAsOfStore = SessionStore(transport: { request in
        let url = try #require(request.url)
        if url.lastPathComponent == "login" {
            return (Data(#"{"status":"success","data":{"accessToken":"synthetic"}}"#.utf8),
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        missingAsOfRequests.append(request)
        return (Data(missingAsOfPayload.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }, authenticate: { true })
    try await missingAsOfStore.signIn(URL(string: "https://demo.invalid/api")!, "synthetic@example.invalid", "synthetic")
    let missingAsOfRepository = try #require(FinanceRepository(session: missingAsOfStore))
    do {
        _ = try await missingAsOfRepository.pdfTestHistory()
        Issue.record("O histórico aceitou asOf ausente")
    } catch let error as APIError {
        #expect(error == .invalidResponse)
    } catch {
        Issue.record("A ausência de asOf falhou pelo motivo incorreto: \(error)")
    }
    #expect(missingAsOfRequests.requests.count == 1)
}

@MainActor @Test func pdfTestHistoryFailureDoesNotFallBackToAnotherEndpoint() async throws {
    let requests = PDFHistoryRequestRecorder()
    let store = SessionStore(transport: { request in
        let url = try #require(request.url)
        if url.lastPathComponent == "login" {
            return (Data(#"{"status":"success","data":{"accessToken":"synthetic"}}"#.utf8),
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        requests.append(request)
        #expect(url.path == "/api/analytics/pdf-test-history")
        #expect(url.query == nil)
        #expect(request.httpBody == nil)
        return (Data(#"{"status":"error","message":"synthetic failure"}"#.utf8),
                HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: nil)!)
    }, authenticate: { true })

    try await store.signIn(URL(string: "https://demo.invalid/api")!, "synthetic@example.invalid", "synthetic")
    let repository = try #require(FinanceRepository(session: store))
    do {
        _ = try await repository.pdfTestHistory()
        Issue.record("A falha do histórico PDF foi ignorada")
    } catch {}
    #expect(requests.requests.count == 1)
    #expect(try #require(requests.requests.first?.url?.path) == "/api/analytics/pdf-test-history")
}
#endif
