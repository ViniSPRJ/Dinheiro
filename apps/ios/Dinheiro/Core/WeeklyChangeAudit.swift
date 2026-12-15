import Foundation

/// Conferência temporária de parcelas já arredondadas, sempre sistema menos referência.
struct WeeklyChangeAudit {
    struct Reference: Equatable {
        var start = ""
        var end = ""
        var currency = ""
        var balance = ""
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
            case .format: "Preencha os quatro valores com vírgula e duas casas decimais, sem separador de milhar."
            case .inconsistent: "A soma do movimento de saldo, câmbio e ajuste precisa ser igual à variação da referência."
            }
        }
    }

    let rows: [Row]
    var matches: Bool { rows.allSatisfy { $0.delta == 0 } }

    init(history: WeeklyHistory, currency: String, reference: Reference, confirmed: Bool) throws {
        guard confirmed else { throw Problem.confirmation }
        guard reference.start == history.before.date, reference.end == history.after.date,
              reference.currency == currency else { throw Problem.scope }
        guard let actual = history.change(currency: currency) else { throw Problem.unavailable }
        guard let balance = Self.amount(reference.balance), let fx = Self.amount(reference.fx),
              let adjustment = Self.amount(reference.adjustment), let change = Self.amount(reference.change)
        else { throw Problem.format }
        guard balance + fx + adjustment == change else { throw Problem.inconsistent }

        rows = [
            Row(id: "Movimento de saldo", actual: actual.balance, reference: balance),
            Row(id: "Câmbio", actual: actual.fx, reference: fx),
            Row(id: "Ajuste de centavos", actual: actual.adjustment, reference: adjustment),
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
