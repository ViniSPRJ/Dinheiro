#if os(macOS)
import AppKit
import CoreGraphics
import CoreText
import Darwin
import Testing
@testable import Dinheiro

struct LocalIRPFDocumentTests {
    private func pdf(pages: Int, contents: [String]? = nil) throws -> Data {
        let data = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        var box = CGRect(x: 0, y: 0, width: 360, height: 650)
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        for number in 1...pages {
            context.beginPDFPage(nil)
            let text = contents?[number - 1] ?? "Declaração sintética \(number)"
            if !text.isEmpty {
                let label = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 12)])
                context.textPosition = CGPoint(x: 16, y: 610)
                CTLineDraw(CTLineCreateWithAttributedString(label), context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    private func temp(_ name: String, _ data: Data) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func isFailure(_ value: LocalIRPFDocument) -> Bool {
        if case .failure = value { return true }
        return false
    }

    @Test func readsSyntheticTextInProcessAndIsolated() async throws {
        let raw = "Rendimentos sintéticos\nBem: exemplo R$ 10,00\n"
        #expect(LocalIRPFDocument.parse(Data(raw.utf8), ext: "txt") == .text(raw))
        let url = try temp("declaracao.txt", Data(raw.utf8))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(try await LocalIRPFDocument.read(url) == .text(raw))
    }

    @Test func readsMultipageTextPDFInOrder() async throws {
        let data = try pdf(pages: 3)
        for result in [LocalIRPFDocument.parse(data, ext: "pdf"), try await isolated("d.pdf", data)] {
            guard case let .pdfPages(pages) = result else {
                Issue.record("Esperava PDF textual de três páginas, obteve \(result).")
                continue
            }
            try #require(pages.count == 3)
            for (index, page) in pages.enumerated() {
                #expect(page.trimmingCharacters(in: .whitespacesAndNewlines) == "Declaração sintética \(index + 1)")
            }
        }
    }

    private func isolated(_ name: String, _ data: Data) async throws -> LocalIRPFDocument {
        let url = try temp(name, data)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return try await LocalIRPFDocument.read(url)
    }

    @Test func rejectsInvalidText() {
        #expect(isFailure(LocalIRPFDocument.parse(Data("abc\0def".utf8), ext: "txt")))
        #expect(isFailure(LocalIRPFDocument.parse(Data(), ext: "txt")))
        #expect(isFailure(LocalIRPFDocument.parse(Data(repeating: 0x61, count: 262_145), ext: "txt")))
        #expect(isFailure(LocalIRPFDocument.parse(Data([0xFF, 0xFE, 0x41]), ext: "txt")))
        #expect(isFailure(LocalIRPFDocument.parse(Data("  \n ".utf8), ext: "txt")))
    }

    @Test func rejectsInvalidPDFs() throws {
        #expect(LocalIRPFDocument.parse(Data("não é pdf".utf8), ext: "pdf")
                == .failure("O conteúdo do arquivo não corresponde à extensão PDF."))
        #expect(LocalIRPFDocument.parse(try pdf(pages: 13), ext: "pdf")
                == .failure("O PDF deve ter de 1 a 12 páginas."))
        let blank = try pdf(pages: 2, contents: ["Texto", ""])
        #expect(LocalIRPFDocument.parse(blank, ext: "pdf")
                == .failure("PDF sem texto selecionável. Use apenas PDF textual ou TXT sintético."))
        #expect(isFailure(LocalIRPFDocument.parse(Data("x".utf8), ext: "doc")))
    }

    @Test func rejectsSymlinkAndUnsupportedExtension() async throws {
        let real = try temp("real.txt", Data("texto".utf8))
        let dir = real.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: dir) }
        let link = dir.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        await #expect(throws: Error.self) { try await LocalIRPFDocument.read(link) }
        let folder = dir.appendingPathComponent("pasta.txt")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        await #expect(throws: Error.self) { try await LocalIRPFDocument.read(folder) }
        let pipe = dir.appendingPathComponent("pipe.txt")
        #expect(mkfifo(pipe.path, 0o600) == 0)
        await #expect(throws: Error.self) { try await LocalIRPFDocument.read(pipe) }
        let csv = try temp("a.csv", Data("a;b".utf8))
        defer { try? FileManager.default.removeItem(at: csv.deletingLastPathComponent()) }
        await #expect(throws: DocumentTextError.unsupportedExtension) { try await LocalIRPFDocument.read(csv) }
    }
}
#endif
