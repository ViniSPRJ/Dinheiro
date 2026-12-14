#if os(macOS)
import Foundation
import CryptoKit

/// Only an open descriptor crosses into the short-lived reader. No path, session or credentials.
enum LocalStatement: Codable, Sendable {
    case table(String, String)
    struct Document: Codable, Sendable {
        let text: String
        let png: Data
        let ocr: Bool
        let isReceiptFixture: Bool
    }
    case document(Document)
    case failure(String)

    private static let flag = "--dinheiro-read-preview"
    private static func limit(_ ext: String) -> Int {
        ["csv", "ofx"].contains(ext) ? 262144 : 5 * 1024 * 1024
    }

    static func runReaderIfRequested() {
        let args = CommandLine.arguments
        guard args.count == 4, args[1] == flag else { return }
        let result: LocalStatement
        do {
            guard let size = Int(args[3]), size > 0, size <= limit(args[2]),
                  let bytes = try FileHandle.standardInput.read(upToCount: size + 1), bytes.count == size
            else { throw StatementCSV.Problem.size }
            result = try parse(bytes, ext: args[2])
        } catch let error as DocumentRasterError {
            switch error {
            case .encryptedPDF: result = .failure("PDF protegido. Escolha uma cópia sem senha.")
            case .multiplePages: result = .failure("Selecione uma única página ou imagem.")
            case .photoTooLarge, .extremeDimensions: result = .failure("As dimensões do documento excedem os limites.")
            default: result = .failure("Não foi possível gerar a imagem. Confira o arquivo e a extensão.")
            }
        } catch let error as StatementOFX.Problem {
            result = .failure(error.localizedDescription)
        } catch let error as DocumentTextError {
            result = .failure(error.localizedDescription)
        } catch {
            result = .failure("Use CSV UTF-8, OFX XML ou XLSX com uma aba visível, 3 a 12 colunas e sem fórmulas.")
        }
        guard let encoded = try? JSONEncoder().encode(result) else { exit(1) }
        FileHandle.standardOutput.write(encoded)
        exit(0)
    }

    // There is exactly one owner of waitpid. An exited child retains its PID until
    // reaped. Serialize cancellation and reaping so no signal can follow a reap.
    final class Reader: @unchecked Sendable {
        private let lock = NSLock()
        private var pid: pid_t = 0
        let output = Pipe()

        init(command: [String], input: FileHandle) throws {
            let bad = StatementCSV.Problem.unsupportedFormat
            guard let executable = command.first else { throw bad }
            var actions: posix_spawn_file_actions_t?
            var attributes: posix_spawnattr_t?
            guard posix_spawn_file_actions_init(&actions) == 0 else { throw bad }
            defer { posix_spawn_file_actions_destroy(&actions) }
            guard posix_spawnattr_init(&attributes) == 0 else { throw bad }
            defer { posix_spawnattr_destroy(&attributes) }
            guard posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)) == 0,
                  posix_spawn_file_actions_adddup2(&actions, input.fileDescriptor, STDIN_FILENO) == 0,
                  posix_spawn_file_actions_adddup2(&actions, output.fileHandleForWriting.fileDescriptor, STDOUT_FILENO) == 0,
                  posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0) == 0
            else { throw bad }
            var args = command.map { strdup($0) }
            defer { for arg in args { free(arg) } }
            guard !args.contains(where: { $0 == nil }) else { throw bad }
            args.append(nil)
            var environment: UnsafeMutablePointer<CChar>?
            guard posix_spawn(&pid, executable, &actions, &attributes, &args, &environment) == 0 else { throw bad }
            try? output.fileHandleForWriting.close()
        }

        func stop() {
            lock.withLock {
                guard pid > 0 else { return }
                var status: Int32 = 0
                let result = waitpid(pid, &status, WNOHANG)
                if result == 0 { kill(pid, SIGKILL) }
                else if result == pid || errno == ECHILD { pid = 0 }
            }
        }

        func finished() -> Int32? {
            lock.withLock {
                guard pid > 0 else { return -1 }
                var status: Int32 = 0
                let result = waitpid(pid, &status, WNOHANG)
                if result == 0 || (result < 0 && errno == EINTR) { return nil }
                pid = 0
                return result > 0 ? status : -1
            }
        }

        deinit {
            stop()
            if pid > 0 {
                while waitpid(pid, nil, 0) < 0 && errno == EINTR {}
            }
        }
    }

    static func read(_ url: URL, seconds: Double = 45) async throws -> LocalStatement {
        let scope = url.startAccessingSecurityScopedResource()
        defer { if scope { url.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        let ext = url.pathExtension.lowercased()
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard url.isFileURL, info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, size > 0, size <= limit(ext) else { throw StatementCSV.Problem.size }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let executable = Bundle.main.executableURL else { throw StatementCSV.Problem.unsupportedFormat }
        let reader = try Reader(command: [executable.path, flag, ext, String(size)], input: file)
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
        return try JSONDecoder().decode(LocalStatement.self, from: data)
    }

    private static func parse(_ data: Data, ext: String) throws -> LocalStatement {
        switch ext {
        case "csv", "ofx":
            guard let raw = String(data: data, encoding: .utf8), !raw.utf8.contains(0) else {
                throw StatementCSV.Problem.unsupportedFormat
            }
            return .table(try ext == "csv" ? raw : StatementOFX.csv(raw), ext.uppercased())
        case "xlsx":
            let csv = try StatementWorkbook.csv(data)
            let rows = csv.split(separator: "\n")
            let width = rows[0].split(separator: ";", omittingEmptySubsequences: false).count
            let last = Array("ABCDEFGHIJKL")[width - 1]
            return .table(csv, "XLSX · aba única · A1:\(last)\(rows.count)")
        case "pdf", "png", "jpg", "jpeg":
            let fixture = ext == "pdf" && SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() ==
                "09778796f95d171e23afbd625d3928b4783db54a40042b105a64efeee03fd639"
            let png = try DocumentRaster.png(data, extension: ext)
            if ext == "pdf" {
                do {
                    let text = try DocumentText.extract(data, extension: ext)
                    return .document(Document(text: text, png: png, ocr: false, isReceiptFixture: fixture))
                } catch DocumentTextError.scannedPDFWithoutText {
                    // Only an image-only page falls back to local OCR.
                }
            }
            let text = try DocumentText.extract(png, extension: "png",
                limits: .init(maxBytes: 16 * 1024 * 1024, maxPixels: 1800 * 1800,
                              maxSeconds: 45, maxCharacters: 50_000))
            return .document(Document(text: text, png: png, ocr: true, isReceiptFixture: fixture))
        default: throw StatementCSV.Problem.unsupportedFormat
        }
    }
}
#endif
