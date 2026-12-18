#if os(macOS)
import Darwin
import Foundation
import PDFKit

/// Leitor local isolado para declarações sintéticas do IRPF (`.txt` UTF-8 e `.pdf` textual).
/// Reaproveita a fronteira de `LocalStatement.Reader`: somente um descritor de arquivo em stdin,
/// nenhum caminho, ambiente ou credencial, timeout com SIGKILL e cancelamento cooperativo.
/// Nunca aplica OCR e nunca devolve leitura parcial.
enum LocalIRPFDocument: Codable, Sendable, Equatable {
    case text(String)
    case pdfPages([String])
    case failure(String)

    static let flag = "--dinheiro-read-irpf"
    static let maxTextBytes = 262_144
    static let maxPDFBytes = 5 * 1024 * 1024
    static let maxPDFPages = 12
    static let maxCharacters = 50_000

    private static func limit(_ ext: String) -> Int {
        ext == "pdf" ? maxPDFBytes : maxTextBytes
    }

    static func runReaderIfRequested() {
        let args = CommandLine.arguments
        guard args.count == 4, args[1] == flag else { return }
        let result: LocalIRPFDocument
        let ext = args[2]
        if !["txt", "pdf"].contains(ext) {
            result = .failure("Formato não suportado. Use TXT UTF-8 ou PDF textual.")
        } else if let size = Int(args[3]), size > 0, size <= limit(ext),
                  let bytes = try? FileHandle.standardInput.read(upToCount: size + 1), bytes.count == size {
            result = parse(bytes, ext: ext)
        } else {
            result = .failure("Tamanho de arquivo inválido ou leitura incompleta.")
        }
        guard let encoded = try? JSONEncoder().encode(result) else { exit(1) }
        FileHandle.standardOutput.write(encoded)
        exit(0)
    }

    static func read(_ url: URL, seconds: Double = 30) async throws -> LocalIRPFDocument {
        let scope = url.startAccessingSecurityScopedResource()
        defer { if scope { url.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        let ext = url.pathExtension.lowercased()
        guard url.isFileURL, ["txt", "pdf"].contains(ext) else { throw DocumentTextError.unsupportedExtension }
        // Abre sem seguir symlink e sem bloquear em FIFO; valida o mesmo descritor (sem TOCTOU).
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw StatementCSV.Problem.size }
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_size > 0 else {
            Darwin.close(fd)
            throw StatementCSV.Problem.size
        }
        guard st.st_size <= Int64(limit(ext)) else {
            Darwin.close(fd)
            throw ext == "pdf" ? DocumentTextError.fileTooLarge : StatementCSV.Problem.size
        }
        let flags = fcntl(fd, F_GETFL)
        if flags >= 0 { _ = fcntl(fd, F_SETFL, flags & ~O_NONBLOCK) }
        let size = Int(st.st_size)
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        guard let executable = Bundle.main.executableURL else { throw StatementCSV.Problem.unsupportedFormat }
        let reader = try LocalStatement.Reader(command: [executable.path, flag, ext, String(size)], input: file)
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        let timer = Task.detached {
            try await Task.sleep(until: deadline, clock: .continuous)
            reader.stop()
        }
        defer {
            timer.cancel()
            reader.stop()
        }
        let data = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try reader.output.fileHandleForReading.readToEnd()
        } onCancel: {
            reader.stop()
        }
        var status = reader.finished()
        while status == nil {
            try await Task.sleep(for: .milliseconds(5))
            status = reader.finished()
        }
        try Task.checkCancellation()
        guard ContinuousClock.now < deadline else { throw DocumentTextError.timeLimitExceeded }
        guard status == 0, let data else { throw StatementCSV.Problem.unsupportedFormat }
        return try JSONDecoder().decode(LocalIRPFDocument.self, from: data)
    }

    static func parse(_ data: Data, ext: String) -> LocalIRPFDocument {
        switch ext {
        case "txt": return parseText(data)
        case "pdf": return parsePDF(data)
        default: return .failure("Formato não suportado. Use TXT UTF-8 ou PDF textual.")
        }
    }

    private static func parseText(_ data: Data) -> LocalIRPFDocument {
        guard !data.isEmpty else { return .failure("O arquivo TXT está vazio.") }
        guard data.count <= maxTextBytes else { return .failure("O arquivo TXT passa do limite de 256 KiB.") }
        guard !data.contains(0) else { return .failure("O arquivo TXT contém bytes inválidos.") }
        guard let raw = String(data: data, encoding: .utf8) else {
            return .failure("O arquivo TXT não está em UTF-8 válido.")
        }
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure("O arquivo TXT não contém texto.")
        }
        guard raw.count <= maxCharacters else { return .failure("O texto passa do limite de 50.000 caracteres.") }
        return .text(raw)
    }

    private static func parsePDF(_ data: Data) -> LocalIRPFDocument {
        guard !data.isEmpty, data.count <= maxPDFBytes else {
            return .failure("O arquivo PDF passa do limite de 5 MiB ou está vazio.")
        }
        guard data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil else {
            return .failure("O conteúdo do arquivo não corresponde à extensão PDF.")
        }
        guard let document = PDFDocument(data: data) else { return .failure("Não foi possível abrir o PDF.") }
        guard !document.isEncrypted, !document.isLocked else {
            return .failure("PDF protegido por senha não é lido nesta prévia.")
        }
        let count = document.pageCount
        guard count >= 1, count <= maxPDFPages else { return .failure("O PDF deve ter de 1 a 12 páginas.") }
        var pages: [String] = []
        var characters = 0
        var utf8Bytes = 0
        for index in 0..<count {
            let text = (document.page(at: index)?.string ?? "")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failure("PDF sem texto selecionável. Use apenas PDF textual ou TXT sintético.")
            }
            guard !text.utf8.contains(0) else { return .failure("O PDF contém bytes inválidos.") }
            characters += text.count
            utf8Bytes += text.utf8.count
            guard characters <= maxCharacters, utf8Bytes <= maxTextBytes else {
                return .failure("O texto do PDF passa do limite permitido.")
            }
            pages.append(text)
        }
        return .pdfPages(pages)
    }
}
#endif
