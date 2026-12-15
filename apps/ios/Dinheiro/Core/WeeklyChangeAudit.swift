import Foundation

/// Conferência temporária de parcelas já arredondadas, sempre sistema menos referência.
struct WeeklyChangeAudit {
    struct Reference: Equatable {
        var start = ""
        var end = ""
        var currency = ""
        var balance = ""
        var inflow = ""
        var earnings = ""
        var spending = ""
        var exchange = ""
        var fx = ""
        var adjustment = ""
        var change = ""
    }

    struct Row: Identifiable {
        let id: String
        let actual: Decimal
        let reference: Decimal
        var delta: Decimal { actual - reference }
    }

    enum Problem: LocalizedError, Equatable {
        case confirmation, scope, unavailable, format, inconsistent

        var errorDescription: String? {
            switch self {
            case .confirmation: "Confirme a origem independente dos dados fictícios."
            case .scope: "Confira as duas datas e a moeda da referência."
            case .unavailable: "Comparação indisponível. Confira as fontes e as cotações dos dois fechamentos."
            case .format: "Preencha todos os valores com vírgula e duas casas decimais, sem separador de milhar."
            case .inconsistent: "A soma das parcelas, descontados os gastos, precisa ser igual à variação da referência."
            }
        }
    }

    let rows: [Row]
    var matches: Bool { rows.allSatisfy { $0.delta == 0 } }

    init(history: WeeklyHistory, currency: String, reference: Reference, confirmed: Bool) throws {
        guard confirmed else { throw Problem.confirmation }
        guard reference.start == history.before.date, reference.end == history.after.date,
              reference.currency == currency else { throw Problem.scope }
        let actual: ClosingChange
        let actualAdjustment: Decimal
        var movement: Decimal
        var components: [Row]
        if history.flows != nil {
            guard let detail = history.breakdown(currency: currency) else { throw Problem.unavailable }
            guard let inflow = Self.amount(reference.inflow), inflow >= 0,
                  let earnings = Self.amount(reference.earnings),
                  let spending = Self.amount(reference.spending), spending >= 0 else { throw Problem.format }
            actual = detail.change
            actualAdjustment = detail.adjustment
            movement = inflow + earnings - spending
            components = [
                Row(id: "Aportes", actual: detail.inflow, reference: inflow),
                Row(id: "Rendimento", actual: detail.earnings, reference: earnings),
                Row(id: "Gastos", actual: detail.spending, reference: spending)
            ]
            if history.hasExchange {
                guard let exchange = Self.amount(reference.exchange) else { throw Problem.format }
                movement += exchange
                components.append(Row(id: "Efeito das conversões", actual: detail.exchange, reference: exchange))
            }
        } else {
            guard let aggregate = history.change(currency: currency) else { throw Problem.unavailable }
            guard let balance = Self.amount(reference.balance) else { throw Problem.format }
            actual = aggregate
            actualAdjustment = aggregate.adjustment
            movement = balance
            components = [Row(id: "Movimento de saldo", actual: aggregate.balance, reference: balance)]
        }
        guard let fx = Self.amount(reference.fx), let adjustment = Self.amount(reference.adjustment),
              let change = Self.amount(reference.change) else { throw Problem.format }
        guard movement + fx + adjustment == change else { throw Problem.inconsistent }

        rows = components + [
            Row(id: "Câmbio", actual: actual.fx, reference: fx),
            Row(id: "Ajuste de centavos", actual: actualAdjustment, reference: adjustment),
            Row(id: "Variação total", actual: actual.change, reference: change)
        ]
    }

    // Mesmo limite em módulo de ClosingChange, inclusive para os consolidados de 14 dígitos.
    private static func amount(_ text: String) -> Decimal? {
        guard text.wholeMatch(of: /-?[0-9]{1,14},[0-9]{2}/) != nil,
              let value = Decimal(string: text.replacing(",", with: "."), locale: Locale(identifier: "en_US_POSIX")),
              abs(value) < Decimal(1 << 46) else { return nil }
        return value
    }
}
