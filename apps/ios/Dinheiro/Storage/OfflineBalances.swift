import Foundation
import CryptoKit
import Combine

/// Uma instância por janela. O identificador da sessão substitui qualquer dado pessoal.
@MainActor
final class OfflineBalances: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var warning: String?
    private var directory: URL?
    private var store: SnapshotStore?
    private var scope: (id: String, server: String)?
    private var unlocked = false

    func begin(id: UUID, server: URL) {
        end()
        scope = (id.uuidString, server.absoluteString)
        unlocked = true
    }

    func setUnlocked(_ value: Bool) { unlocked = value }

    func enable() {
        guard unlocked, scope != nil, !enabled else { return }
        do {
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("Dinheiro-" + UUID().uuidString, isDirectory: true)
            directory = folder
            store = try SnapshotStore(directory: folder, key: SymmetricKey(size: .bits256))
            warning = nil
            enabled = true
        } catch { fail() }
    }

    func save(_ balances: [String: Decimal], at now: Date = Date()) {
        guard enabled, unlocked, let store, let scope else { return }
        guard balances.keys.allSatisfy({ ["BRL", "USD"].contains($0) }) else { fail(); return }
        do {
            let bytes = try JSONEncoder().encode(balances)
            let item = CacheSnapshot(userID: scope.id, baseURL: scope.server, createdAt: now,
                                     payload: bytes, authFailed: false)
            try store.save(item, optIn: true, sessaoAutenticadaDesbloqueada: true, agora: now)
        } catch { fail() }
    }

    func read(at now: Date = Date()) -> (Date, [String: Decimal])? {
        guard enabled, unlocked, let store, let scope,
              let item = try? store.read(userID: scope.id, baseURL: scope.server,
                                        optIn: true, sessaoAutenticadaDesbloqueada: true, agora: now),
              let balances = try? JSONDecoder().decode([String: Decimal].self, from: item.payload)
        else { return nil }
        return (item.createdAt, balances)
    }

    func disable() {
        enabled = false
        warning = nil
        if let scope { try? store?.remove(userID: scope.id, baseURL: scope.server) }
        store = nil
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
    }

    private func fail() {
        disable()
        warning = "Não foi possível manter a cópia offline."
    }

    func end() {
        disable()
        unlocked = false
        scope = nil
    }
}
