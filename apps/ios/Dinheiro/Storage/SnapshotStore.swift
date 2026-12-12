import CryptoKit
import Foundation
import SwiftData

/// Só o identificador opaco e o texto cifrado chegam ao arquivo SwiftData.
@Model
final class ProtectedSnapshot {
    @Attribute(.unique) var scope: String
    var sealed: Data

    init(scope: String, sealed: Data) {
        self.scope = scope
        self.sealed = sealed
    }
}

/// Uma instância por chave de sessão. O chamador fornece um diretório dedicado
/// e descarta a chave no encerramento. Não há busca nem gravação de chaves aqui.
@MainActor
final class SnapshotStore {
    enum Failure: Error { case invalidConfiguration, unauthorized, corrupt }

    private struct Envelope: Codable {
        let version: Int
        let createdAt: Date
        let expiresAt: Date
        let payload: Data
    }

    private let container: ModelContainer
    private let key: SymmetricKey
    private let indexKey: SymmetricKey

    init(directory: URL, key: SymmetricKey) throws {
        guard directory.isFileURL, key.bitCount == 256 else { throw Failure.invalidConfiguration }
        var folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let config = ModelConfiguration(url: folder.appendingPathComponent("Snapshots.store"),
                                        cloudKitDatabase: .none)
        container = try ModelContainer(for: ProtectedSnapshot.self, configurations: config)
        self.key = key
        indexKey = HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("Dinheiro.snapshot.index".utf8),
                                          outputByteCount: 32)
    }

    func save(_ snapshot: CacheSnapshot, optIn: Bool, sessaoAutenticadaDesbloqueada: Bool,
              agora: Date) throws {
        guard case .snapshot = CachePolicy.decidir(
            redeAcessivel: false, optIn: optIn, sessaoAutenticadaDesbloqueada: sessaoAutenticadaDesbloqueada,
            snapshot: snapshot, userID: snapshot.userID, baseURL: snapshot.baseURL, agora: agora
        ) else { throw Failure.unauthorized }
        let scope = try scopeID(userID: snapshot.userID, baseURL: snapshot.baseURL)
        let envelope = Envelope(version: 1, createdAt: snapshot.createdAt,
                                expiresAt: snapshot.createdAt.addingTimeInterval(CachePolicy.maxSnapshotAge),
                                payload: snapshot.payload)
        let bytes = try JSONEncoder().encode(envelope)
        guard let sealed = try AES.GCM.seal(bytes, using: key, authenticating: Data(scope.utf8)).combined else {
            throw Failure.corrupt
        }
        let context = ModelContext(container)
        if let item = try record(scope, in: context) {
            item.sealed = sealed
        } else {
            context.insert(ProtectedSnapshot(scope: scope, sealed: sealed))
        }
        try context.save()
    }

    func read(userID: String, baseURL: String, optIn: Bool, sessaoAutenticadaDesbloqueada: Bool,
              agora: Date) throws -> CacheSnapshot? {
        guard optIn, sessaoAutenticadaDesbloqueada else { return nil }
        let scope = try scopeID(userID: userID, baseURL: baseURL)
        let context = ModelContext(container)
        guard let item = try record(scope, in: context) else { return nil }
        let envelope: Envelope
        do {
            let box = try AES.GCM.SealedBox(combined: item.sealed)
            let bytes = try AES.GCM.open(box, using: key, authenticating: Data(scope.utf8))
            envelope = try JSONDecoder().decode(Envelope.self, from: bytes)
        } catch {
            throw Failure.corrupt
        }
        guard envelope.version == 1,
              envelope.expiresAt == envelope.createdAt.addingTimeInterval(CachePolicy.maxSnapshotAge),
              agora < envelope.expiresAt else { return nil }
        let snapshot = CacheSnapshot(userID: userID, baseURL: baseURL, createdAt: envelope.createdAt,
                                     payload: envelope.payload, authFailed: false)
        guard case .snapshot = CachePolicy.decidir(
            redeAcessivel: false, optIn: optIn, sessaoAutenticadaDesbloqueada: sessaoAutenticadaDesbloqueada,
            snapshot: snapshot, userID: userID, baseURL: baseURL, agora: agora
        ) else { return nil }
        return snapshot
    }

    func remove(userID: String, baseURL: String) throws {
        let scope = try scopeID(userID: userID, baseURL: baseURL)
        let context = ModelContext(container)
        guard let item = try record(scope, in: context) else { return }
        context.delete(item)
        try context.save()
    }

    private func record(_ scope: String, in context: ModelContext) throws -> ProtectedSnapshot? {
        let query = FetchDescriptor<ProtectedSnapshot>(predicate: #Predicate { $0.scope == scope })
        let rows = try context.fetch(query)
        guard rows.count <= 1 else { throw Failure.corrupt }
        return rows.first
    }

    private func scopeID(userID: String, baseURL: String) throws -> String {
        guard !userID.isEmpty, !baseURL.isEmpty else { throw Failure.unauthorized }
        // Codificação inequívoca, sem concatenar campos com separadores.
        let bytes = try JSONEncoder().encode([userID, baseURL])
        return Data(HMAC<SHA256>.authenticationCode(for: bytes, using: indexKey)).base64EncodedString()
    }
}
