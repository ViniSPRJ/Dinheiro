import Foundation

/// Fonte escolhida pela política de leitura offline.
enum CacheSource: Equatable {
    /// Rede acessível: use a resposta da API.
    case rede
    /// Offline autorizado: dados do snapshot (payload binário marcado).
    case snapshot(data: Data, createdAt: Date)
    /// Sem permissão para leitura offline: indisponível.
    case indisponivel
}

/// Snapshot marcado conforme C01: isolado por usuário e servidor, com
/// data de criação e sinal de falha de autenticação. Persistência não é
/// responsabilidade desta política.
struct CacheSnapshot: Equatable {
    var userID: String
    var baseURL: String
    var createdAt: Date
    var payload: Data
    /// Um snapshot criado após falha de autenticação nunca é legível.
    var authFailed: Bool
}

/// Política pura de leitura offline (C02), com relógio `Date` injetado.
///
/// Regras do contrato C01:
/// - Rede acessível ⇒ sempre `rede`.
/// - Offline ⇒ `snapshot` somente se: opt-in ligado, sessão autenticada
///   desbloqueada, mesmo `userID` e mesma URL base (exatos e não vazios),
///   snapshot sem falha de autenticação e idade com `>= 0` e `< 24h`.
/// - Qualquer falha ⇒ `indisponivel`. Nunca há leitura após falha de
///   autenticação, mesmo com opt-in e sessão desbloqueada.
/// - Sem efeito colateral: não persiste, não acessa rede e não lê
///   fuso do processo.
enum CachePolicy {
    /// Idade máxima do snapshot: estritamente menor que 24 horas.
    static let maxSnapshotAge: TimeInterval = 24 * 60 * 60

    static func decidir(
        redeAcessivel: Bool,
        optIn: Bool,
        sessaoAutenticadaDesbloqueada: Bool,
        snapshot: CacheSnapshot?,
        userID: String,
        baseURL: String,
        agora: Date
    ) -> CacheSource {
        if redeAcessivel { return .rede }

        guard optIn, sessaoAutenticadaDesbloqueada else { return .indisponivel }
        guard let snapshot = snapshot else { return .indisponivel }
        guard !snapshot.authFailed else { return .indisponivel }

        // Isolamento por usuário e servidor: chaves exatas e não vazias.
        guard !userID.isEmpty, !baseURL.isEmpty else { return .indisponivel }
        guard snapshot.userID == userID, snapshot.baseURL == baseURL else {
            return .indisponivel
        }

        // Idade válida: >= 0 (relógio não regressa) e < 24h (limite vence).
        let idade = agora.timeIntervalSince(snapshot.createdAt)
        guard idade >= 0, idade < maxSnapshotAge else { return .indisponivel }

        return .snapshot(data: snapshot.payload, createdAt: snapshot.createdAt)
    }
}