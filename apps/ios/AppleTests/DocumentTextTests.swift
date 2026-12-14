#if os(macOS)
import AppKit
import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import Dinheiro

// Documentos sintéticos gerados em memória, com texto fictício. Nenhum arquivo real, rede ou upload.

private struct FixtureError: Error {}

private func limites(
    bytes: Int = 5 * 1024 * 1024,
    pixels: Int = 20_000_000,
    segundos: TimeInterval = 45,
    caracteres: Int = 50_000
) -> DocumentText.Limits {
    DocumentText.Limits(maxBytes: bytes, maxPixels: pixels, maxSeconds: segundos, maxCharacters: caracteres)
}

/// Erro lançado por `body`, ou nil quando não lança.
private func erro(_ body: () throws -> String) -> DocumentTextError? {
    do {
        _ = try body()
        return nil
    } catch {
        return error as? DocumentTextError
    }
}

private func desenha(_ texto: String, tamanho: CGFloat, em ponto: CGPoint, no contexto: CGContext) {
    let atributos: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: tamanho)]
    let linha = CTLineCreateWithAttributedString(NSAttributedString(string: texto, attributes: atributos))
    contexto.textPosition = ponto
    CTLineDraw(linha, contexto)
}

/// PDF de `paginas` páginas. Sem `texto`, cada página recebe só um retângulo (simula digitalização).
/// Com `senha`, o arquivo é cifrado com senha de usuário.
private func pdf(paginas: Int = 1, texto: String? = "Recibo sintetico 2026", senha: String? = nil) throws -> Data {
    let saida = NSMutableData()
    guard let consumidor = CGDataConsumer(data: saida as CFMutableData) else { throw FixtureError() }
    var caixa = CGRect(x: 0, y: 0, width: 612, height: 792)
    let auxiliar = senha.map { [kCGPDFContextOwnerPassword as String: "owner-demo", kCGPDFContextUserPassword as String: $0] as CFDictionary }
    guard let contexto = CGContext(consumer: consumidor, mediaBox: &caixa, auxiliar) else { throw FixtureError() }
    for _ in 0..<paginas {
        contexto.beginPDFPage(nil)
        if let texto {
            desenha(texto, tamanho: 36, em: CGPoint(x: 72, y: 700), no: contexto)
        } else {
            contexto.setFillColor(CGColor(gray: 0.5, alpha: 1))
            contexto.fill(CGRect(x: 72, y: 200, width: 400, height: 300))
        }
        contexto.endPDFPage()
    }
    contexto.closePDF()
    return saida as Data
}

/// Imagem PNG ou JPEG com fundo branco e, se houver, texto grande em preto.
private func imagem(tipo: String, texto: String?, largura: Int = 1200, altura: Int = 300) throws -> Data {
    guard let contexto = CGContext(
        data: nil,
        width: largura,
        height: altura,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { throw FixtureError() }
    contexto.setFillColor(CGColor(gray: 1, alpha: 1))
    contexto.fill(CGRect(x: 0, y: 0, width: largura, height: altura))
    if let texto {
        desenha(texto, tamanho: 96, em: CGPoint(x: 40, y: 90), no: contexto)
    }
    guard let cgImage = contexto.makeImage() else { throw FixtureError() }
    let saida = NSMutableData()
    guard let destino = CGImageDestinationCreateWithData(saida as CFMutableData, tipo as CFString, 1, nil) else {
        throw FixtureError()
    }
    CGImageDestinationAddImage(destino, cgImage, nil)
    guard CGImageDestinationFinalize(destino) else { throw FixtureError() }
    return saida as Data
}

@Test func limitesPadraoSaoOsDoEnunciado() {
    #expect(DocumentText.Limits.standard == limites())
}

@Test func rejeitaExtensaoNaoSuportada() {
    let codigo = erro { try DocumentText.extract(Data(), extension: "txt") }
    #expect(codigo == DocumentTextError.unsupportedExtension)
}

@Test func aceitaExtensaoComCaixaEPontoInicial() throws {
    let texto = try DocumentText.extract(try pdf(), extension: " .PDF ")
    #expect(texto.contains("Recibo"))
}

@Test func rejeitaAssinaturaQueNaoCorrespondeAExtensao() throws {
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    let pngComoPDF = erro { try DocumentText.extract(png, extension: "pdf") }
    #expect(pngComoPDF == DocumentTextError.signatureMismatch)

    let pdfComoPNG = erro { try DocumentText.extract(try pdf(), extension: "png") }
    #expect(pdfComoPNG == DocumentTextError.signatureMismatch)
}

@Test func rejeitaArquivoAcimaDeCincoMiB() {
    var grande = Data("%PDF-".utf8)
    grande.append(Data(count: 5 * 1024 * 1024 + 1 - grande.count))
    let codigo = erro { try DocumentText.extract(grande, extension: "pdf") }
    #expect(codigo == DocumentTextError.fileTooLarge)
}

@Test func aceitaTamanhoNoLimiteSemRecusarPorTamanho() {
    var noLimite = Data("%PDF-".utf8)
    noLimite.append(Data(count: 5 * 1024 * 1024 - noLimite.count))
    let codigo = erro { try DocumentText.extract(noLimite, extension: "pdf") }
    #expect(codigo != DocumentTextError.fileTooLarge)
}

@Test func recusaPDFComMaisDeUmaPagina() throws {
    let codigo = erro { try DocumentText.extract(try pdf(paginas: 2), extension: "pdf") }
    #expect(codigo == DocumentTextError.tooManyPages)
}

@Test func recusaPDFDigitalizadoSemTexto() throws {
    let codigo = erro { try DocumentText.extract(try pdf(texto: nil), extension: "pdf") }
    #expect(codigo == DocumentTextError.scannedPDFWithoutText)
}

@Test func recusaPDFProtegidoPorSenha() throws {
    let codigo = erro { try DocumentText.extract(try pdf(senha: "senha-sintetica"), extension: "pdf") }
    #expect(codigo == DocumentTextError.protectedPDF)
}

@Test func recusaPDFQueNaoAbre() {
    let codigo = erro { try DocumentText.extract(Data("%PDF-1.4 sem estrutura".utf8), extension: "pdf") }
    #expect(codigo == DocumentTextError.undecodableDocument)
}

@Test func recusaPDFComTextoAcimaDoLimiteDeCaracteres() throws {
    let codigo = erro {
        try DocumentText.extract(try pdf(), extension: "pdf", limits: limites(caracteres: 5))
    }
    #expect(codigo == DocumentTextError.textTooLong)
}

@Test func reconhecePNGPorOCRLocal() throws {
    let png = try imagem(tipo: "public.png", texto: "RECIBO")
    let texto = try DocumentText.extract(png, extension: "png")
    #expect(texto.uppercased().contains("RECIBO"))
}

@Test func reconheceJPEGPorOCRLocal() throws {
    let jpeg = try imagem(tipo: "public.jpeg", texto: "RECIBO")
    let texto = try DocumentText.extract(jpeg, extension: "jpg")
    #expect(texto.uppercased().contains("RECIBO"))
}

@Test func imagemSemTextoRetornaNenhumTextoReconhecido() throws {
    let branca = try imagem(tipo: "public.png", texto: nil)
    let codigo = erro { try DocumentText.extract(branca, extension: "png") }
    #expect(codigo == DocumentTextError.noRecognizedText)
}

@Test func recusaImagemCorrompidaComAssinaturaValida() {
    let codigo = erro {
        try DocumentText.extract(Data([0xFF, 0xD8, 0xFF, 0x00, 0x01, 0x02]), extension: "jpeg")
    }
    #expect(codigo == DocumentTextError.undecodableImage)
}

@Test func recusaImagemAcimaDoLimiteDePixels() throws {
    let png = try imagem(tipo: "public.png", texto: "RECIBO")
    let codigo = erro {
        try DocumentText.extract(png, extension: "png", limits: limites(pixels: 100))
    }
    #expect(codigo == DocumentTextError.imageTooLarge)
}

@Test func recusaLeituraAcimaDoTempo() throws {
    // Limite negativo já vencido: qualquer leitura excede, sem depender da velocidade da máquina.
    let png = try imagem(tipo: "public.png", texto: "RECIBO")
    let codigo = erro {
        try DocumentText.extract(png, extension: "png", limits: limites(segundos: -1))
    }
    #expect(codigo == DocumentTextError.timeLimitExceeded)
}

@Test func previewReadsSelectedPDFAndHonorsDeadline() async throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
    try pdf().write(to: path)
    defer { try? FileManager.default.removeItem(at: path) }
    guard case let .document(text) = try await LocalStatement.read(path) else {
        Issue.record("PDF não reconhecido")
        return
    }
    #expect(text.text.contains("Recibo"))
    #expect(!text.ocr)
    #expect(NSImage(data: text.png) != nil)
    await #expect(throws: DocumentTextError.timeLimitExceeded) {
        try await LocalStatement.read(path, seconds: 0)
    }
}

@Test func isolatedReaderIgnoringTerminationIsStopped() async throws {
    let child = try LocalStatement.Reader(command: ["/bin/sh", "-c", "trap '' TERM; echo ready; exec /bin/sleep 4"],
                                          input: FileHandle(forReadingAtPath: "/dev/null")!)
    let ready = try child.output.fileHandleForReading.read(upToCount: 6)
    try #require(ready == Data("ready\n".utf8))
    child.stop()
    var status = child.finished()
    for _ in 0..<60 where status == nil {
        try await Task.sleep(for: .milliseconds(25))
        status = child.finished()
    }
    #expect(status == SIGKILL)
    child.stop()
}

@Test func previewScannedReceiptUsesLocalOCR() async throws {
    let png = try imagem(tipo: "public.png", texto: "TOTAL USD 12.50")
    let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 600, height: 150)
    let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    context.draw(image, in: box)
    context.endPDFPage()
    context.closePDF()
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
    try (data as Data).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    guard case let .document(output) = try await LocalStatement.read(url) else {
        Issue.record("Não foi possível revisar o recibo digitalizado")
        return
    }
    #expect(output.ocr)
    #expect(ReceiptHint.total(output.text) == "USD 12,50")
}

@Test func previewRejectsProtectedOrMultipageDocument() throws {
    let locked = try pdf(senha: "synthetic")
    let pages = try pdf(paginas: 2)
    #expect(throws: DocumentRasterError.encryptedPDF) { try DocumentRaster.png(locked, extension: "pdf") }
    #expect(throws: DocumentRasterError.multiplePages) { try DocumentRaster.png(pages, extension: "pdf") }
}
#endif
