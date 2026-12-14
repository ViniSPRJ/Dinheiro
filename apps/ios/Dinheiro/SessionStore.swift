import Foundation
import Combine

@MainActor
final class SessionStore: ObservableObject {
    enum Phase { case signedOut, signedIn, locked }
    @Published private(set) var phase: Phase = .signedOut
    @Published private(set) var unlocking = false
    @Published private(set) var notice: String?
    let offline = OfflineBalances()
    private let vault = SessionVault()
    private(set) var accessID = UUID()
    private var current: UUID?
    private var unlockTask: Task<Void, Never>?
    private let transport: API.Transport?

    private let authenticate: @MainActor () async -> Bool

    init(transport: API.Transport? = nil,
         authenticate: @escaping @MainActor () async -> Bool = AppLock.authenticate) {
        self.transport = transport
        self.authenticate = authenticate
    }

    var client: API? { vault.visible }
    var identity: UUID? { vault.id }

    func signIn(_ url: URL, _ email: String, _ password: String) async throws {
        try await connect(url, email, password, registering: false)
    }

    #if os(macOS)
    func signUp(_ url: URL, _ email: String, _ password: String) async throws {
        try await connect(url, email, password, registering: true)
    }
    #endif

    private func connect(_ url: URL, _ email: String, _ password: String, registering: Bool) async throws {
        try Task.checkCancellation()
        guard phase == .signedOut else { throw APIError.expired }
        notice = nil
        let id = UUID()
        current = id
        let api = try API(address: url.absoluteString, transport: transport) { [weak self] in
            await self?.expired(id)
        }
        try await api.login(email: email, password: password, registering: registering)
        guard !Task.isCancelled, current == id else {
            await api.logout()
            throw CancellationError()
        }
        offline.begin(id: id, server: url)
        vault.install(api, id: id)
        phase = .signedIn
    }

    func lock() {
        guard phase != .signedOut else {
            current = nil
            return
        }
        unlockTask?.cancel()
        unlockTask = nil
        unlocking = false
        accessID = UUID()
        offline.setUnlocked(false)
        vault.lock()
        phase = .locked
    }

    func unlock() {
        guard phase == .locked, let id = current, !unlocking else { return }
        notice = nil
        unlocking = true
        unlockTask = Task { [weak self, vault, authenticate] in
            let granted = await vault.unlock(authenticate: authenticate)
            guard let self, !Task.isCancelled, id == current else { return }
            unlocking = false
            unlockTask = nil
            if granted {
                offline.setUnlocked(true)
                phase = .signedIn
            } else if vault.id == nil {
                expired(id)
            } else {
                notice = "A sessão continua bloqueada. Tente novamente ou entre com outra conta."
            }
        }
    }

    func signOut() {
        offline.end()
        current = nil
        unlockTask?.cancel()
        unlockTask = nil
        unlocking = false
        accessID = UUID()
        vault.discard()
        notice = nil
        phase = .signedOut
    }

    private func expired(_ id: UUID) {
        guard id == current else { return }
        signOut()
        notice = "Sessão expirada. Entre novamente."
    }
}
