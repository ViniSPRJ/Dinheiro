import Foundation

/// Um identificador novo por login vincula o cliente ao servidor e à conta.
/// O cookie HttpOnly rotativo fica na sessão efêmera de API. A retomada após
/// reiniciar exige outro login. Não exportar o cookie nem gravá-lo no Keychain.
@MainActor
final class SessionVault {
    private(set) var id: UUID?
    private(set) var locked = true
    private var attempt: UUID?
    private var client: API?

    var visible: API? { locked ? nil : client }

    func install(_ api: API, id: UUID) {
        discard()
        self.id = id
        client = api
        locked = false
    }

    func lock() {
        attempt = nil
        locked = true
    }

    func discard() {
        let previous = client
        lock()
        id = nil
        client = nil
        if let previous { Task { await previous.logout() } }
    }

    func unlock(authenticate: @MainActor () async -> Bool = AppLock.authenticate) async -> Bool {
        guard locked, attempt == nil, let client, let id else { return false }
        let key = UUID()
        attempt = key
        defer { if attempt == key { attempt = nil } }
        guard !Task.isCancelled, await authenticate(), !Task.isCancelled,
              self.id == id, attempt == key else { return false }
        // A autenticação do dispositivo não comprova a validade do acesso remoto.
        do {
            try await client.revalidateSession()
        } catch {
            if error as? APIError == .expired, self.id == id { discard() }
            return false
        }
        guard !Task.isCancelled, self.id == id, attempt == key else { return false }
        locked = false
        return true
    }
}
