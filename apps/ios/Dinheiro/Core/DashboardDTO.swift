import Foundation

/// DTO do painel mensal (`GET /analytics/dashboard`).
///
/// Formato do servidor:
/// ```
/// {"summary":{"netWorth":100,"balance":40,"expenses":10,"income":50},
///  "period":{"start":"2026-01-01T00:00:00.000Z","end":"2026-01-14T00:00:00.000Z"}}
/// ```
/// Todos os campos monetários são obrigatórios; valor ausente ou inválido rejeita o payload.
struct DashboardDTO: Decodable, Sendable {
    let summary: Summary
    let period: Period

    struct Summary: Decodable, Sendable {
        let netWorth: Money
        let balance: Money
        let expenses: Money
        let income: Money
    }

    struct Period: Decodable, Sendable {
        let start: String
        let end: String

        private enum Keys: CodingKey { case start, end }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: Keys.self)
            start = try fields.decode(String.self, forKey: .start)
            end = try fields.decode(String.self, forKey: .end)
            guard let first = Self.instant(start), let last = Self.instant(end), first <= last else {
                throw DecodingError.dataCorruptedError(forKey: .end, in: fields, debugDescription: "Período inválido")
            }
        }

        private static func instant(_ text: String) -> Date? {
            guard text.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]{3})?Z/) != nil,
                  CivilDate.display(String(text.prefix(10))) != nil else { return nil }
            return try? Date.ISO8601FormatStyle(includingFractionalSeconds: text.contains(".")).parse(text)
        }
    }
}

/// DTO do fluxo mensal (`GET /analytics/cash-flow`).
///
/// Formato do servidor:
/// ```
/// {"cashFlow":[{"month":"2026-01","income":50,"expenses":10}]}
/// ```
///
/// Regras de modelagem:
/// - Ordena os pontos por `YYYY-MM` crescente e mantém até os seis meses mais recentes.
/// - Rejeita meses duplicados e meses inválidos, validando com `CivilDate.monthKey`.
/// - Não preenche mês ausente com zero: lacunas permanecem lacunas.
struct CashFlowDTO: Decodable, Sendable {
    let cashFlow: [Point]

    struct Point: Identifiable, Decodable, Sendable {
        let month: String
        let income: Money
        let expenses: Money

        var id: String { month }
    }

    private enum CodingKeys: String, CodingKey { case cashFlow }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let points = try container.decode([Point].self, forKey: .cashFlow)
        var seen = Set<String>()
        for point in points {
            guard CivilDate.monthKey(point.month) == point.month, seen.insert(point.month).inserted else {
                throw DecodingError.dataCorruptedError(forKey: .cashFlow, in: container,
                                                       debugDescription: "Mês inválido ou repetido")
            }
        }
        cashFlow = Array(points.sorted { $0.month < $1.month }.suffix(6))
    }
}
