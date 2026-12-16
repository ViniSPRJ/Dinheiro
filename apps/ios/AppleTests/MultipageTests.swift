#if os(macOS)
import AppKit
import CoreGraphics
import CoreText
import ImageIO
import Testing
@testable import Dinheiro

struct MultipageTests {
    private func pdf(pages: Int, contents: [String]? = nil) throws -> Data {
        let data = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        var box = CGRect(x: 0, y: 0, width: 360, height: 650)
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        for number in 1...pages {
            context.beginPDFPage(nil)
            let lines = (contents?[number - 1] ?? "Extrato exemplo \(number)").split(separator: "\n")
            for (i, line) in lines.enumerated() {
                let label = NSAttributedString(string: String(line), attributes: [.font: NSFont.systemFont(ofSize: 12)])
                context.textPosition = CGPoint(x: 16, y: 610 - i * 26)
                CTLineDraw(CTLineCreateWithAttributedString(label), context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    @Test func preservesTextAndImagesInPageOrder() throws {
        let data = try pdf(pages: 3)
        guard case let .document(document) = try LocalStatement.parse(data, ext: "pdf") else {
            Issue.record("O leitor não devolveu o documento de três páginas.")
            return
        }
        #expect(!document.isReceiptFixture)
        try #require(document.pages.count == 3)
        for (index, page) in document.pages.enumerated() {
            #expect(page.text.trimmingCharacters(in: .whitespacesAndNewlines) == "Extrato exemplo \(index + 1)")
            #expect(!page.ocr)
            let source = try #require(CGImageSourceCreateWithData(page.png as CFData, nil))
            #expect(CGImageSourceGetType(source) as String? == "public.png")
            #expect(CGImageSourceCreateImageAtIndex(source, 0, nil) != nil)
        }
        #expect(Set(document.pages.map(\.png)).count == 3)
    }

    @Test func reconcilesNativePagesThroughIsolatedReader() async throws {
        let contents = [
            """
            EXTRATO DE CONTA
            Agência: 0000 | Conta: exemplo
            Período: 01/01/2026 a 31/01/2026
            Nome: Exemplo
            Saldo inicial
            R$ 10,00
            Entradas
            R$ 5,00
            Saídas
            R$ 2,00
            Saldo final
            R$ 13,00
            Movimentos do período
            Data Descrição Valor Saldo
            03/01/2026 Compra -R$ 2,00 R$ 13,00
            1/2
            """,
            """
            Movimentos do período
            Data Descrição Valor Saldo
            02/01/2026 Depósito R$ 5,00 R$ 15,00
            2/2
            """
        ]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        try pdf(pages: 2, contents: contents).write(to: file)
        guard case .document(let doc) = try await LocalStatement.read(file) else {
            Issue.record("Falha na prévia isolada")
            return
        }
        let result = try #require(doc.statement)
        #expect(result.closing == 13)
        #expect(result.rows.map(\.page) == [1, 2])
        var mixed = doc.pages
        mixed[1] = .init(text: mixed[1].text, png: mixed[1].png, ocr: true)
        let uncertain = LocalStatement.Document(pages: mixed, isReceiptFixture: true)
        #expect(uncertain.statement == nil)
        #expect(!uncertain.isReceiptFixture)
    }

    @Test func acceptsAllTwelvePages() throws {
        let data = try pdf(pages: 12)
        guard case let .document(document) = try LocalStatement.parse(data, ext: "pdf") else {
            Issue.record("O limite de doze páginas deve ser inclusivo.")
            return
        }
        #expect(document.pages.count == 12)
        #expect(document.pages.last?.text.contains("Extrato exemplo 12") == true)
    }

    @Test func rejectsThirteenPagesWithoutReturningAPartialPreview() throws {
        let data = try pdf(pages: 13)
        #expect(throws: DocumentTextError.tooManyPages) { try LocalStatement.parse(data, ext: "pdf") }
    }

    @Test func rejectsCorruptedPDFWithValidSignature() {
        let data = Data("%PDF-1.7\nsem estrutura\n%%EOF".utf8)
        #expect(throws: DocumentRasterError.undecodableDocument) { try LocalStatement.parse(data, ext: "pdf") }
    }
}
#endif
