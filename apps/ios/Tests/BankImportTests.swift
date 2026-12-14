import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: BankImportDraft.make(report:accountId:source:) converte um Report do
// StatementCSV em rascunho de importação — sourceId, data civil ISO
// (yyyy-MM-dd, sem fuso), descrição e valor com ponto e duas casas decimais,
// negativo para débito. Suposições registradas: lança para accountId vazio,
// linha aceita sem identificador, contas misturadas, linhas rejeitadas e
// relatórios acima de 200 linhas (200 ainda é aceito).
private let contas = ["A": "BRL", "C": "USD"]

@Test func rascunhoBRLPreservaOrdemESinal() throws {
    let report = try StatementCSV.preview("""
    origem;conta;data;descricao;moeda;valor
    x1;A;2026-12-01;Reembolso;BRL;20,00
    x2;A;2026-12-02;Livro;BRL;-12,50
    """, accounts: contas)
    let draft = try BankImportDraft.make(report: report, accountId: "real", source: "bank-a")
    #expect(draft.accountId == "real")
    #expect(draft.currency == "BRL")
    #expect(draft.rows.map(\.sourceId) == ["x1", "x2"])
    #expect(draft.rows.map(\.date) == ["2026-12-01", "2026-12-02"])
    #expect(draft.rows.map(\.description) == ["Reembolso", "Livro"])
    #expect(draft.rows.map(\.amount) == ["20.00", "-12.50"])
}

@Test func rascunhoUSDComPontoEDuasCasas() throws {
    let report = try StatementCSV.preview("""
    origem;conta;data;descricao;moeda;valor
    u1;C;2026-12-03;Assinatura;USD;1234,56
    u2;C;2026-12-04;Taxa;USD;-0,99
    """, accounts: contas)
    let draft = try BankImportDraft.make(report: report, accountId: "real", source: "bank-a")
    #expect(draft.currency == "USD")
    #expect(draft.rows.map(\.amount) == ["1234.56", "-0.99"])
}

@Test func linhaSemIdentificadorLanca() throws {
    let report = try StatementCSV.preview("""
    origem;conta;data;descricao;moeda;valor
    ;A;2026-12-01;Reembolso;BRL;20,00
    """, accounts: contas)
    #expect(report.rows.map(\.status) == [.accepted])
    #expect(throws: Error.self) { try BankImportDraft.make(report: report, accountId: "real", source: "bank-a") }
}

@Test func contaVaziaLanca() throws {
    let report = try StatementCSV.preview("""
    origem;conta;data;descricao;moeda;valor
    x1;A;2026-12-01;Reembolso;BRL;20,00
    """, accounts: contas)
    #expect(throws: Error.self) { try BankImportDraft.make(report: report, accountId: "", source: "bank-a") }
}

@Test func misturaDeContasLanca() throws {
    let report = try StatementCSV.preview("""
    origem;conta;data;descricao;moeda;valor
    x1;A;2026-12-01;Reembolso;BRL;20,00
    u1;C;2026-12-03;Assinatura;USD;9,99
    """, accounts: contas)
    #expect(report.rows.map(\.status) == [.accepted, .accepted])
    #expect(throws: Error.self) { try BankImportDraft.make(report: report, accountId: "real", source: "bank-a") }
}

@Test func linhaRejeitadaLanca() throws {
    let report = try StatementCSV.preview("""
    origem;conta;data;descricao;moeda;valor
    x1;A;2026-12-01;Reembolso;BRL;20,00
    x2;A;2026-02-29;Data invalida;BRL;-5,00
    """, accounts: contas)
    #expect(report.rows.map(\.status) == [.accepted, .rejected])
    #expect(throws: Error.self) { try BankImportDraft.make(report: report, accountId: "real", source: "bank-a") }
}

@Test func maisDeDuzentasLinhasLanca() throws {
    var lines = ["origem;conta;data;descricao;moeda;valor"]
    for i in 1...201 {
        lines.append("x\(i);A;2026-12-01;Compra \(i);BRL;\(i % 2 == 0 ? "-1,00" : "1,00")")
    }
    let report = try StatementCSV.preview(lines.joined(separator: "\n"), accounts: contas)
    #expect(report.rows.allSatisfy { $0.status == .accepted })
    #expect(throws: Error.self) { try BankImportDraft.make(report: report, accountId: "real", source: "bank-a") }
}

@Test func exatamenteDuzentasLinhasSaoAceitas() throws {
    var lines = ["origem;conta;data;descricao;moeda;valor"]
    for i in 1...200 {
        lines.append("x\(i);A;2026-12-01;Compra \(i);BRL;\(i % 2 == 0 ? "-1,00" : "1,00")")
    }
    let report = try StatementCSV.preview(lines.joined(separator: "\n"), accounts: contas)
    let draft = try BankImportDraft.make(report: report, accountId: "real", source: "bank-a")
    #expect(draft.rows.count == 200)
}
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@Test func importPendingIsSessionScopedAndNeverResentAutomatically() async throws {
    let batch = String(repeating: "a", count: 64)
    let api = try API(address: "https://demo.invalid/api", transport: { request in
        let url = try #require(request.url)
        let body: String
        if url.path == "/api/auth/login" {
            body = #"{"status":"success","data":{"accessToken":"sample"}}"#
        } else if url.lastPathComponent == "refresh-token" {
            body = #"{"status":"success","data":{"accessToken":"renewed"}}"#
        } else {
            let bearer = request.value(forHTTPHeaderField: "Authorization")
            if url.lastPathComponent == "resolve", bearer == "Bearer sample" {
                return (Data(), try #require(HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil)))
            }
            #expect(bearer == (url.lastPathComponent == "resolve" ? "Bearer renewed" : "Bearer sample"))
            #expect(request.httpMethod == "POST")
            if url.path == "/api/transactions/import" { throw URLError(.networkConnectionLost) }
            #expect(url.path == "/api/transactions/import/resolve")
            body = #"{"status":"success","data":{"batchId":"\#(batch)","confirmed":false,"rows":[]}}"#
        }
        return (Data(body.utf8), try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
    })
    try await api.login(email: "test@example.invalid", password: "synthetic")
    let report = try StatementCSV.preview("origem;conta;data;descricao;moeda;valor\nx1;A;2026-12-01;Café;BRL;-1,00", accounts: contas)
    let draft = try BankImportDraft.make(report: report, accountId: "test", source: "bank-a")
    #expect(throws: Error.self) { try BankImportDraft.make(report: report, accountId: "test", source: "") }
    do {
        _ = try await api.bankImport(draft, batchId: batch)
        Issue.record("Confirmação inesperada")
    } catch APIError.unavailable {}
    #expect(await api.pendingImport?.draft == draft)
    do {
        _ = try await api.bankImport(draft, batchId: nil)
        Issue.record("Outra prévia antes do recibo")
    } catch API.ImportFailure.pending {}
    let receipt = try await api.resolveImport(batch)
    #expect(!receipt.confirmed && receipt.rows.isEmpty)
    await api.acknowledgeImport("different")
    #expect(await api.pendingImport?.batchId == batch)
    await api.acknowledgeImport(receipt.batchId)
    #expect(await api.pendingImport == nil)
}

@Test func bankPreviewRenewsButConfirmationNeverRetries() async throws {
    actor Counter {
        var posts = 0
        func increment() { posts += 1 }
    }
    let counter = Counter()
    let api = try API(address: "https://demo.invalid/api", transport: { request in
        let url = try #require(request.url)
        func reply(_ status: Int, _ text: String = "") throws -> (Data, URLResponse) {
            (Data(text.utf8), try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)))
        }
        switch url.lastPathComponent {
        case "login": return try reply(200, #"{"status":"success","data":{"accessToken":"first"}}"#)
        case "refresh-token": return try reply(200, #"{"status":"success","data":{"accessToken":"second"}}"#)
        case "preview":
            if request.value(forHTTPHeaderField: "Authorization") == "Bearer first" { return try reply(401) }
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer second")
            return try reply(200, #"{"status":"success","data":{"batchId":"test","confirmed":false,"rows":[]}}"#)
        case "import":
            await counter.increment()
            return try reply(401)
        default: throw APIError.invalidResponse
        }
    })
    try await api.login(email: "sample@example.invalid", password: "synthetic")
    let draft = BankImportDraft(source: "bank-a", accountId: "test", currency: "BRL", rows: [])
    let preview = try await api.bankImport(draft, batchId: nil)
    do {
        _ = try await api.bankImport(draft, batchId: preview.batchId)
        Issue.record("Confirmação sem autenticação")
    } catch API.ImportFailure.rejected {}
    #expect(await counter.posts == 1)
    #expect(await api.pendingImport == nil)
}
