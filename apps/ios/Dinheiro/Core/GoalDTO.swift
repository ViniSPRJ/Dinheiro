import Foundation

/// GET goals. A API limita percentComplete a 100 mesmo quando o valor já excede a meta.
struct GoalDTO: Decodable, Sendable {
    let goals: [Goal]

    struct Goal: Decodable, Identifiable, Sendable {
        let id: String
        let name: String
        let targetAmount: Money
        let currentAmount: Money
        let targetDate: String
        let percentComplete: Decimal
        /// Moeda de origem declarada pelo servidor. Ausente, nula ou fora de BRL/USD vira nil.
        let currency: Currency?

        enum Currency: String, Sendable, Equatable {
            case brl = "BRL"
            case usd = "USD"
        }

        /// Situação do prazo em relação a um dia civil de referência injetado.
        enum DeadlineState: Sendable, Equatable {
            /// Saldo atual alcança a meta positiva. Vale antes de qualquer comparação de data.
            case reachedByBalance
            /// Venceu: a referência é posterior ao prazo e a meta não foi atingida.
            case overdue
            /// Prazo igual à referência e meta não atingida.
            case dueToday
            /// Prazo ainda futuro em relação à referência.
            case upcoming
            /// targetDate não é uma data civil válida.
            case invalidDate
        }

        init(
            id: String,
            name: String,
            targetAmount: Money,
            currentAmount: Money,
            targetDate: String,
            percentComplete: Decimal,
            currency: Currency? = nil
        ) {
            self.id = id
            self.name = name
            self.targetAmount = targetAmount
            self.currentAmount = currentAmount
            self.targetDate = targetDate
            self.percentComplete = percentComplete
            self.currency = currency
        }

        private enum CodingKeys: String, CodingKey {
            case id, name, targetAmount, currentAmount, targetDate, percentComplete, currency
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            name = try container.decode(String.self, forKey: .name)
            targetAmount = try container.decode(Money.self, forKey: .targetAmount)
            currentAmount = try container.decode(Money.self, forKey: .currentAmount)
            targetDate = try container.decode(String.self, forKey: .targetDate)
            percentComplete = try container.decode(Decimal.self, forKey: .percentComplete)
            // Moeda desconhecida ou com tipo errado não pode derrubar a lista inteira.
            currency = (try? container.decodeIfPresent(String.self, forKey: .currency))
                .flatMap { Currency(rawValue: $0) }
        }

        var deadline: String? { CivilDate.display(targetDate) }
        var surpassed: Bool { currentAmount.value > targetAmount.value }

        /// Estado do prazo. O saldo decide primeiro, com a comparação exata de Money.
        /// O percentual arredondado nunca participa. Meta zero ou negativa não conta como atingida.
        func deadlineState(on referenceDay: CivilDay) -> DeadlineState {
            if targetAmount.value > 0, currentAmount.value >= targetAmount.value {
                return .reachedByBalance
            }
            guard let deadline = CivilDay(serverDate: targetDate) else { return .invalidDate }
            if referenceDay < deadline { return .upcoming }
            if referenceDay == deadline { return .dueToday }
            return .overdue
        }
    }
}
