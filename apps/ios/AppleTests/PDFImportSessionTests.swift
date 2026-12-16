import Foundation
import Testing
@testable import Dinheiro

#if os(macOS)
private let batch = String(repeating: "a", count: 64)
private let pdfDraft = BankImportDraft(source: "santander-pdf-test", accountId: "checking", currency: "BRL", rows: [
    .init(sourceId: "first", date: "2026-05-12", description: "Livro", amount: "-4.50"),
    .init(sourceId: "second", date: "2026-05-13", description: "Venda", amount: "6.00")
], pdfVersion: String(repeating: "b", count: 64))
private let imported = BankImportOutcome(status: "imported", transactionId: "tx-1")
private let duplicate = BankImportOutcome(status: "duplicate", transactionId: "tx-2")
private let fresh = BankImportOutcome(status: "new", transactionId: nil)

@MainActor private final class PDFImportSession {
    var requests: [URLRequest] = []
    var response: BankImportResult?
    var status = 200
    var lockDuringRequest = false
    lazy var store = SessionStore(transport: { [weak self] request in
        guard let self else { throw APIError.expired }
        return try await self.send(request)
    }, authenticate: { true })

    func connect() async throws -> FinanceRepository {
        try await store.signIn(URL(string: "https://demo.invalid/api")!, "test@example.invalid", "synthetic")
        return try #require(FinanceRepository(session: store))
    }

    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = try #require(request.url)
        if url.lastPathComponent == "login" {
            return (Data(#"{"status":"success","data":{"accessToken":"synthetic"}}"#.utf8),
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        requests.append(request)
        if url.path == "/api/transactions/import/\(batch)" {
            #expect(request.httpMethod == "GET")
            #expect(request.httpBody == nil)
            #expect(url.query == nil)
        } else {
            #expect(request.httpMethod == "POST")
        }
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic")
        if lockDuringRequest { store.lock() }
        guard let response else { throw URLError(.timedOut) }
        struct Reply: Encodable {
            let status = "success"
            let data: BankImportResult
        }
        return (try JSONEncoder().encode(Reply(data: response)),
                HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor @Test func pdfImportUsesBoundBatchAndManualReversalRetry() async throws {
    let session = PDFImportSession()
    let repository = try await session.connect()
    session.response = .init(batchId: batch, confirmed: false, rows: [fresh, duplicate])
    let preview = try await repository.previewImport(pdfDraft)
    session.response = .init(batchId: batch, confirmed: true, rows: [imported, duplicate], reversed: false)
    let receipt = try await repository.confirmImport(pdfDraft, batchId: preview.batchId)
    #expect(receipt.reversed == false)
    await repository.acknowledgeImport(receipt.batchId)

    session.response = nil
    do {
        _ = try await repository.reversePDFImport(pdfDraft, receipt: receipt)
        Issue.record("Timeout ignorado")
    } catch APIError.unavailable {}
    #expect(session.requests.count == 3)
    session.response = .init(batchId: batch, confirmed: true, rows: receipt.rows, reversed: true)
    let reversal = try await repository.reversePDFImport(pdfDraft, receipt: receipt)
    #expect(reversal.reversed == true)
    #expect(session.requests.map { $0.url?.path } == [
        "/api/transactions/import/preview", "/api/transactions/import",
        "/api/transactions/import/reverse", "/api/transactions/import/reverse"
    ])
    struct Body: Decodable { let draft: BankImportDraft; let batchId: String }
    for request in session.requests.dropFirst() {
        let body = try JSONDecoder().decode(Body.self, from: #require(request.httpBody))
        #expect(body.draft == pdfDraft)
        #expect(body.batchId == batch)
    }
    session.status = 401
    do {
        _ = try await repository.reversePDFImport(pdfDraft, receipt: receipt)
        Issue.record("Reversão sem autorização")
    } catch APIError.expired {}
    #expect(session.requests.count == 5)
}

@MainActor @Test func pdfReceiptChecksReversalAfterAcknowledgementWithoutPendingImport() async throws {
    let session = PDFImportSession()
    let repository = try await session.connect()
    session.response = .init(batchId: batch, confirmed: true, rows: [imported, duplicate])
    let receipt = try await repository.confirmImport(pdfDraft, batchId: batch)
    await repository.acknowledgeImport(receipt.batchId)
    let pending = try await repository.pendingImport()
    #expect(pending?.batchId == nil)

    session.response = .init(batchId: batch, confirmed: true, rows: receipt.rows, reversed: true)
    let result = try await repository.pdfReceipt(pdfDraft, batchId: batch)
    #expect(result.reversed == true)
    #expect(result.rows == receipt.rows)
    #expect(session.requests.map { $0.url?.path } == ["/api/transactions/import", "/api/transactions/import/\(batch)"])

    let invalid: [BankImportResult] = [
        .init(batchId: batch, confirmed: false, rows: []),
        .init(batchId: String(repeating: "c", count: 64), confirmed: true, rows: receipt.rows),
        .init(batchId: batch, confirmed: true, rows: [imported, imported]),
        .init(batchId: batch, confirmed: true, rows: [imported, .init(status: "duplicate", transactionId: "")])
    ]
    for response in invalid {
        session.response = response
        do {
            _ = try await repository.pdfReceipt(pdfDraft, batchId: batch)
            Issue.record("Consulta aceitou recibo inválido")
        } catch APIError.invalidResponse {}
    }
    session.response = receipt
    session.lockDuringRequest = true
    do {
        _ = try await repository.pdfReceipt(pdfDraft, batchId: batch)
        Issue.record("Recibo exibido após bloqueio")
    } catch APIError.expired {}
}

@MainActor @Test func pdfImportRejectsMalformedRequestsAndRevokedAccess() async throws {
    let session = PDFImportSession()
    let repository = try await session.connect()
    var missing = pdfDraft
    missing.pdfVersion = nil
    let csv = BankImportDraft(source: "csv", accountId: "checking", currency: "BRL", rows: pdfDraft.rows)
    do {
        _ = try await repository.previewImport(missing)
        Issue.record("Prévia sem versão")
    } catch APIError.invalidResponse {}
    for (draft, id) in [(missing, batch), (csv, batch), (pdfDraft, "invalid")] {
        do {
            let receipt = BankImportResult(batchId: id, confirmed: true, rows: [imported, duplicate])
            _ = try await repository.reversePDFImport(draft, receipt: receipt)
            Issue.record("Reversão inválida")
        } catch APIError.invalidResponse {}
        do {
            _ = try await repository.pdfReceipt(draft, batchId: id)
            Issue.record("Consulta de recibo inválida")
        } catch APIError.invalidResponse {}
    }
    let receipt = BankImportResult(batchId: batch, confirmed: true, rows: [imported, duplicate])
    let unusable: [BankImportResult] = [
        .init(batchId: batch, confirmed: false, rows: receipt.rows),
        .init(batchId: batch, confirmed: true, rows: receipt.rows, reversed: true)
    ]
    for invalid in unusable {
        do {
            _ = try await repository.reversePDFImport(pdfDraft, receipt: invalid)
            Issue.record("Reversão solicitada sem recibo vigente")
        } catch APIError.invalidResponse {}
    }
    #expect(session.requests.isEmpty)
    session.response = .init(batchId: batch, confirmed: true, rows: receipt.rows, reversed: true)
    session.lockDuringRequest = true
    for _ in 0..<2 {
        do {
            _ = try await repository.reversePDFImport(pdfDraft, receipt: receipt)
            Issue.record("Reversão exibida após bloqueio")
        } catch APIError.expired {}
    }
    #expect(session.requests.count == 1)
}

@MainActor @Test func pdfImportRejectsInvalidPreviewAndReversalReceipts() async throws {
    let session = PDFImportSession()
    let repository = try await session.connect()
    let previews: [BankImportResult] = [
        .init(batchId: batch, confirmed: false, rows: [fresh, duplicate], reversed: true),
        .init(batchId: batch, confirmed: false, rows: [imported, duplicate]),
        .init(batchId: batch, confirmed: false, rows: [duplicate, duplicate]),
        .init(batchId: batch, confirmed: false, rows: [fresh, .init(status: "new", transactionId: "tx")]),
        .init(batchId: "bad", confirmed: false, rows: [fresh, duplicate])
    ]
    for preview in previews {
        session.response = preview
        do {
            _ = try await repository.previewImport(pdfDraft)
            Issue.record("Prévia inválida aceita")
        } catch APIError.invalidResponse {}
    }
    let receipt = BankImportResult(batchId: batch, confirmed: true, rows: [imported, duplicate])
    let reversals: [BankImportResult] = [
        // Estruturalmente válidas, mas com ID, estado ou ordem diferentes do recibo original.
        .init(batchId: batch, confirmed: true, rows: [.init(status: "imported", transactionId: "tx-3"), duplicate], reversed: true),
        .init(batchId: batch, confirmed: true, rows: [imported, .init(status: "imported", transactionId: "tx-2")], reversed: true),
        .init(batchId: batch, confirmed: true, rows: [duplicate, imported], reversed: true),
        .init(batchId: batch, confirmed: true, rows: [imported, duplicate]),
        .init(batchId: batch, confirmed: false, rows: [imported, duplicate], reversed: true),
        .init(batchId: String(repeating: "f", count: 64), confirmed: true, rows: [imported, duplicate], reversed: true),
        .init(batchId: batch, confirmed: true, rows: [imported], reversed: true),
        .init(batchId: batch, confirmed: true, rows: [imported, imported], reversed: true),
        .init(batchId: batch, confirmed: true, rows: [imported, fresh], reversed: true),
        .init(batchId: batch, confirmed: true, rows: [imported, .init(status: "duplicate", transactionId: " ")], reversed: true),
        .init(batchId: batch, confirmed: true, rows: [duplicate, .init(status: "duplicate", transactionId: "tx")], reversed: true)
    ]
    for reversal in reversals {
        session.response = reversal
        do {
            _ = try await repository.reversePDFImport(pdfDraft, receipt: receipt)
            Issue.record("Comprovante de reversão inválido aceito")
        } catch APIError.invalidResponse {}
    }
}

@MainActor @Test func pdfImportResolvesUncertainConfirmationWithoutReplayingIt() async throws {
    for cancelled in [true, false] {
        let session = PDFImportSession()
        let repository = try await session.connect()
        let reversed = BankImportResult(batchId: batch, confirmed: true, rows: [imported, duplicate], reversed: true)
        session.response = cancelled ? nil : reversed
        do {
            _ = try await repository.confirmImport(pdfDraft, batchId: batch)
            Issue.record("Confirmação sem comprovante vigente")
        } catch let error as APIError {
            #expect(error == (cancelled ? .unavailable : .invalidResponse))
        }
        session.response = .init(batchId: batch, confirmed: false, rows: [fresh])
        do {
            _ = try await repository.importReceipt(batch)
            Issue.record("Cancelamento com linhas aceito")
        } catch APIError.invalidResponse {}
        let pending = try await repository.pendingImport()
        #expect(pending?.draft == pdfDraft)
        session.response = cancelled ? .init(batchId: batch, confirmed: false, rows: []) : reversed
        let result = try await repository.importReceipt(batch)
        #expect(result.confirmed == !cancelled)
        #expect((result.reversed == true) == !cancelled)
        #expect(session.requests.map { $0.url?.path } == [
            "/api/transactions/import", "/api/transactions/import/resolve", "/api/transactions/import/resolve"
        ])
    }
}
#endif
