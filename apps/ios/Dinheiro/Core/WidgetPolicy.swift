import Foundation

/// Projeção mínima para widget (G02): somente o instante da leitura e o
/// saldo com moeda permitida. Nenhum texto livre, descrição de transação,
/// identificador ou credencial faz parte da projeção.
struct WidgetProjection: Equatable {
    /// Instante (UTC) da leitura do snapshot.
    let instante: Date
    /// Saldo agregado.
    let saldo: Decimal
    /// Moeda permitida: apenas "BRL" ou "USD".
    let moeda: String
}

/// Snapshot marcado usado como fonte da projeção do widget. Não carrega
/// descrições nem itens individuais — apenas agregados.
struct WidgetSnapshot: Equatable {
    var userID: String
    var baseURL: String
    var createdAt: Date
    var saldo: Decimal
    var moeda: String
}

/// Política pura de privacidade do widget (G02), com relógio `Date`
/// injetado. Valores ocultos por padrão: a projeção só existe quando todas
/// as condições de privacidade são satisfeitas.
///
/// Ocultar (retorna `nil`) quando:
/// - opt-in ausente;
/// - dispositivo bloqueado;
/// - sessão ausente;
/// - identidade de usuário ou servidor divergente (ou vazia);
/// - snapshot com data futura ou idade >= 24h;
/// - moeda fora de BRL/USD.
///
/// Sem efeito colateral: não acessa rede, não persiste e não cria
/// extensão real de widget.
enum WidgetPolicy {
    /// Idade máxima do snapshot: estritamente menor que 24 horas.
    static let maxSnapshotAge: TimeInterval = 24 * 60 * 60
    /// Moedas autorizadas na projeção.
    static let moedasPermitidas: Set<String> = ["BRL", "USD"]

    /// `nil` significa widget oculto (valores nunca expostos por padrão).
    static func projetar(
        optIn: Bool,
        dispositivoBloqueado: Bool,
        sessaoAtiva: Bool,
        snapshot: WidgetSnapshot?,
        userID: String,
        baseURL: String,
        agora: Date
    ) -> WidgetProjection? {
        guard optIn, !dispositivoBloqueado, sessaoAtiva else { return nil }
        guard let snapshot = snapshot else { return nil }

        // Identidade exata e não vazia, por usuário e servidor.
        guard !userID.isEmpty, !baseURL.isEmpty else { return nil }
        guard snapshot.userID == userID, snapshot.baseURL == baseURL else {
            return nil
        }

        // Idade válida: >= 0 (data futura oculta) e < 24h.
        let idade = agora.timeIntervalSince(snapshot.createdAt)
        guard idade >= 0, idade < maxSnapshotAge else { return nil }

        // Moeda restrita.
        guard moedasPermitidas.contains(snapshot.moeda) else { return nil }

        return WidgetProjection(
            instante: snapshot.createdAt, saldo: snapshot.saldo,
            moeda: snapshot.moeda)
    }
}