#if os(macOS)
import AppKit
import CoreText
import Testing
@testable import Dinheiro

struct PDFCompletePipelineTests {
    private func statementPDF() throws -> Data {
        let pages = [
            """
            EXTRATO DE CONTA
            Agência: 0000 | Conta: exemplo
            Período: 01/01/2026 a 31/01/2026
            Nome: Exemplo
            Saldo inicial
            R$ 100,00
            Entradas
            R$ 5,10
            Saídas
            R$ 14,34
            Saldo final
            R$ 90,76
            Movimentos do período
            Data Descrição Valor Saldo
            20/01/2026 Livro -R$ 12,34 R$ 90,76
            19/01/2026 Tarifa -R$ 2,00 R$ 103,10
            1/2
            """,
            """
            Movimentos do período
            Data Descrição Valor Saldo
            18/01/2026 Venda R$ 5,10 R$ 105,10
            2/2
            """
        ]
        let data = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        var box = CGRect(x: 0, y: 0, width: 360, height: 650)
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        for page in pages {
            context.beginPDFPage(nil)
            for (index, line) in page.split(separator: "\n").enumerated() {
                let text = NSAttributedString(string: String(line), attributes: [.font: NSFont.systemFont(ofSize: 12)])
                context.textPosition = CGPoint(x: 16, y: 610 - index * 26)
                CTLineDraw(CTLineCreateWithAttributedString(text), context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    private func history() -> WealthLedger {
        let account = WealthLedger.Account(id: "checking", name: "Exemplo", kind: "CHECKING", currency: "BRL",
            opening: Money(100), closing: Money(98), expected: Money(98), difference: Money(0))
        let total = WealthLedger.Total(currency: "BRL", opening: Money(100), closing: Money(98), income: Money(0),
            expense: Money(2), internalTransfers: Money(0), cardPayments: Money(0), pendingCredits: Money(0),
            pendingDebits: Money(0), unsplitDebt: Money(0), purchases: Money(0), principal: Money(0),
            interest: Money(0), difference: Money(0))
        let fee = WealthLedger.Entry(id: "existing", date: "2026-01-19", description: "Tarifa", kind: "Saída",
            currency: "BRL", amount: Money(2), from: account.id, to: nil, interest: Money(0))
        return WealthLedger(asOf: "2026-01-31", coverageReady: true, holdings: [], accounts: [account], totals: [total],
            entries: [fee], issues: [], positions: [], availablePurchases: [], version: String(repeating: "a", count: 64))
    }

    @MainActor @Test func coversBothPagesAndConfirmsOnlyNewRowsInDocumentOrder() async throws {
        guard case .document(let document) = try LocalStatement.parse(statementPDF(), ext: "pdf") else {
            Issue.record("O leitor não reconheceu o PDF textual.")
            return
        }
        #expect(document.pages.map(\.ocr) == [false, false])
        let statement = try #require(document.statement)
        #expect(statement.rows.map(\.page) == [1, 1, 2])
        #expect(statement.closing == Decimal(9076) / 100)
        let review = SantanderReview(statement: statement)
        let ledger = history()
        let lines = try PDFReconciliation.compare(review: review, ledger: ledger, accountID: "checking")
        #expect(lines.map(\.status) == [.noMatch, .candidate, .noMatch])
        var decisions = try PDFDecisions(lines: lines)
        try decisions.set(.linked("existing"), for: 1)

        let first = "1;2026-01-20;-12.34;ID-LIVRO"
        let last = "3;2026-01-18;5.10;ID-VENDA"
        do {
            _ = try PDFCompleteImport.make(review: review, decisions: decisions, ledger: ledger,
                                       accountID: "checking", manifest: first)
            Issue.record("O lote omitiu a venda da segunda página.")
        } catch APIError.invalidResponse {}
        let draft = try PDFCompleteImport.make(review: review, decisions: decisions, ledger: ledger,
                                                accountID: "checking", manifest: first + "\n" + last)
        let expected = BankImportDraft(source: "santander-pdf-test", accountId: "checking", currency: "BRL", rows: [
            .init(sourceId: "ID-LIVRO", date: "2026-01-20", description: "Livro", amount: "-12.34"),
            .init(sourceId: "ID-VENDA", date: "2026-01-18", description: "Venda", amount: "5.10")
        ], pdfVersion: ledger.version)
        try #require(draft == expected)
        try await verifySession(draft)
    }

    @MainActor private func verifySession(_ draft: BankImportDraft) async throws {
        struct Confirmation: Decodable { let draft: BankImportDraft; let batchId: String }
        struct Reply: Encodable { let status = "success"; let data: BankImportResult }
        let batch = String(repeating: "b", count: 64)
        let store = SessionStore(transport: { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            #expect(request.httpMethod == "POST")
            if url.path == "/api/auth/login" {
                return (Data(#"{"status":"success","data":{"accessToken":"synthetic"}}"#.utf8), response)
            }
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic")
            let body = try #require(request.httpBody)
            let result: BankImportResult
            switch url.path {
            case "/api/transactions/import/preview":
                let sent = try JSONDecoder().decode(BankImportDraft.self, from: body)
                #expect(sent == draft)
                result = .init(batchId: batch, confirmed: false, rows: [
                    .init(status: "new", transactionId: nil), .init(status: "new", transactionId: nil)
                ])
            case "/api/transactions/import":
                let sent = try JSONDecoder().decode(Confirmation.self, from: body)
                #expect(sent.draft == draft)
                #expect(sent.batchId == batch)
                result = .init(batchId: batch, confirmed: true, rows: [
                    .init(status: "imported", transactionId: "tx-1"), .init(status: "imported", transactionId: "tx-2")
                ])
            default:
                throw APIError.invalidResponse
            }
            return (try JSONEncoder().encode(Reply(data: result)), response)
        }, authenticate: { true })
        try await store.signIn(URL(string: "https://demo.invalid/api")!, "test@example.invalid", "synthetic")
        let repository = try #require(FinanceRepository(session: store))
        let preview = try await repository.previewImport(draft)
        #expect(preview.rows.map(\.status) == ["new", "new"])
        let receipt = try await repository.confirmImport(draft, batchId: preview.batchId)
        #expect(receipt.confirmed)
        #expect(receipt.rows.map(\.transactionId) == ["tx-1", "tx-2"])
        await repository.acknowledgeImport(receipt.batchId)
    }
}
#endif
