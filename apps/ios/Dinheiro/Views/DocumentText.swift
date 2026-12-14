#if os(macOS)
import Foundation
import ImageIO
import PDFKit
import Vision

/// Erros da prévia textual. Só descrevem o motivo da recusa; nenhum dado do documento vai junto.
enum DocumentTextError: Error, Equatable {
    case unsupportedExtension
    case signatureMismatch
    case fileTooLarge
    case undecodableDocument
    case protectedPDF
    case tooManyPages
    case scannedPDFWithoutText
    case undecodableImage
    case imageTooLarge
    case noRecognizedText
    case textTooLong
    case timeLimitExceeded
}

extension DocumentTextError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .unsupportedExtension:
            return "Formato não suportado. Use PDF, PNG ou JPEG."
        case .signatureMismatch:
            return "O conteúdo do arquivo não corresponde à extensão informada."
        case .fileTooLarge:
            return "O arquivo passa do limite de 5 MiB."
        case .undecodableDocument:
            return "Não foi possível abrir o PDF."
        case .protectedPDF:
            return "PDF protegido por senha não é lido nesta prévia."
        case .tooManyPages:
            return "O PDF deve ter exatamente 1 página."
        case .scannedPDFWithoutText:
            return "PDF sem texto selecionável (provavelmente digitalizado). Não é aceito nesta prévia."
        case .undecodableImage:
            return "Não foi possível ler a imagem."
        case .imageTooLarge:
            return "A imagem passa do limite de pixels."
        case .noRecognizedText:
            return "Nenhum texto foi reconhecido na imagem."
        case .textTooLong:
            return "O texto extraído passa do limite de caracteres."
        case .timeLimitExceeded:
            return "A leitura excedeu o tempo limite."
        }
    }
}

/// Prévia textual de um documento local: PDF de 1 página com camada de texto, ou PNG/JPEG por OCR.
///
/// Só devolve texto. Não cria lançamento, não grava nada e não usa rede; tudo fica na memória
/// deste Mac. A leitura OCR é síncrona: chame fora da thread principal.
enum DocumentText {
    struct Limits: Equatable, Sendable {
        let maxBytes: Int
        let maxPixels: Int
        let maxSeconds: TimeInterval
        let maxCharacters: Int

        static let standard = Limits(
            maxBytes: 5 * 1024 * 1024,
            maxPixels: 20_000_000,
            maxSeconds: 45,
            maxCharacters: 50_000
        )
    }

    private enum Format {
        case pdf
        case png
        case jpeg
    }

    static func extract(_ data: Data, extension ext: String) throws -> String {
        try extract(data, extension: ext, limits: .standard)
    }

    static func extract(_ data: Data, extension ext: String, limits: Limits) throws -> String {
        let format = try format(forExtension: ext)
        guard data.count <= limits.maxBytes else { throw DocumentTextError.fileTooLarge }
        guard hasSignature(data, format) else { throw DocumentTextError.signatureMismatch }

        let started = Date()
        switch format {
        case .pdf:
            return try extractPDF(data, limits: limits, started: started)
        case .png, .jpeg:
            return try extractImage(data, limits: limits, started: started)
        }
    }

    // MARK: - Formato e assinatura

    private static func format(forExtension ext: String) throws -> Format {
        var key = ext.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if key.hasPrefix(".") {
            key.removeFirst()
        }
        switch key {
        case "pdf":
            return .pdf
        case "png":
            return .png
        case "jpg", "jpeg":
            return .jpeg
        default:
            throw DocumentTextError.unsupportedExtension
        }
    }

    private static func hasSignature(_ data: Data, _ format: Format) -> Bool {
        switch format {
        case .pdf:
            // O cabeçalho "%PDF-" pode vir depois de até 1024 bytes de lixo inicial.
            return data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil
        case .png:
            return data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        case .jpeg:
            return data.starts(with: [0xFF, 0xD8, 0xFF])
        }
    }

    // MARK: - PDF

    private static func extractPDF(_ data: Data, limits: Limits, started: Date) throws -> String {
        guard let document = PDFDocument(data: data) else {
            throw DocumentTextError.undecodableDocument
        }
        guard !document.isEncrypted, !document.isLocked else {
            throw DocumentTextError.protectedPDF
        }
        switch document.pageCount {
        case 0:
            throw DocumentTextError.undecodableDocument
        case 1:
            break
        default:
            throw DocumentTextError.tooManyPages
        }
        guard let page = document.page(at: 0) else {
            throw DocumentTextError.undecodableDocument
        }

        let text = (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // Sem camada de texto é PDF digitalizado: recusado, sem OCR de PDF nesta prévia.
        guard !text.isEmpty else {
            throw DocumentTextError.scannedPDFWithoutText
        }
        try checkTime(since: started, limits: limits)
        return try checkedLength(text, limits: limits)
    }

    // MARK: - Imagem (OCR local)

    private static func extractImage(_ data: Data, limits: Limits, started: Date) throws -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
              width > 0,
              height > 0
        else {
            throw DocumentTextError.undecodableImage
        }

        // O limite de pixels é checado pelos metadados, antes de decodificar a imagem inteira.
        let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow, pixels <= limits.maxPixels else {
            throw DocumentTextError.imageTooLarge
        }
        try checkTime(since: started, limits: limits)

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["pt-BR", "en-US"]
        do {
            try VNImageRequestHandler(data: data, options: [:]).perform([request])
        } catch {
            throw DocumentTextError.undecodableImage
        }
        try checkTime(since: started, limits: limits)

        let observations = request.results ?? []
        let lines = observations.compactMap { $0.topCandidates(1).first?.string }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw DocumentTextError.noRecognizedText
        }
        return try checkedLength(text, limits: limits)
    }

    // MARK: - Limites

    /// Vision não é interrompido pelo código: o tempo é conferido antes e depois de cada etapa.
    /// Uma leitura lenta termina e só então é recusada.
    private static func checkTime(since started: Date, limits: Limits) throws {
        guard Date().timeIntervalSince(started) <= limits.maxSeconds else {
            throw DocumentTextError.timeLimitExceeded
        }
    }

    private static func checkedLength(_ text: String, limits: Limits) throws -> String {
        guard text.count <= limits.maxCharacters else {
            throw DocumentTextError.textTooLong
        }
        return text
    }
}
#endif
