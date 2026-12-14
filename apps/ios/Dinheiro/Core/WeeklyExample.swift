import Foundation

/// Standalone January fixture. No repository, clock or persisted state.
struct WeeklyExample {
    enum Issue { case none, missingRate, missingPrices }
    var fortnight = false
    var currency = "BRL"
    var issue = Issue.none

    struct Flow {
        let date, label: String
        let amount: Decimal
    }

    var flows: [Flow] {
        var rows = [Flow(date: "2026-01-26", label: "Recebimento", amount: 150),
                    Flow(date: "2026-01-28", label: "Mercado", amount: -50)]
        if fortnight { rows.insert(Flow(date: "2026-01-20", label: "Serviço", amount: 40), at: 0) }
        return rows
    }

    // One brokerage statement contains both currency balances.
    let brokerageUSD: Decimal = 100
    let knownBrokerageBRL: Decimal = 120
    var openingAccountBRL: Decimal { fortnight ? 640 : 680 }
    let closingAccountBRL: Decimal = 780

    var start: ClosingPoint {
        ClosingPoint(date: fortnight ? "2026-01-16" : "2026-01-23",
                     brl: openingAccountBRL + knownBrokerageBRL, usd: brokerageUSD, rate: fortnight ? 49 / Decimal(10) : 5)
    }
    var end: ClosingPoint {
        ClosingPoint(date: "2026-01-30", brl: closingAccountBRL + knownBrokerageBRL, usd: brokerageUSD,
                     rate: issue == .missingRate ? nil : 52 / Decimal(10))
    }
    var missingPositions: [String] { issue == .missingPrices ? ["Fundo A", "Fundo B"] : [] }
    var breakdown: WeeklyBreakdown? {
        guard sources.allSatisfy({ $0.reason == nil }) else { return nil }
        return WeeklyBreakdown.make(start, end, currency: currency,
            inflow: flows.reduce(0) { $0 + max(0, $1.amount) }, earnings: 0,
            spending: flows.reduce(0) { $0 - min(0, $1.amount) })
    }

    struct Source: Identifiable {
        let id, depends: String
        let reason: String?
    }
    var sources: [Source] {
        [Source(id: "Conta em reais", depends: "Fluxos e reserva da viagem", reason: nil),
         Source(id: "Corretora em BRL e USD", depends: "Saldos nas duas moedas, posições e patrimônio",
                reason: missingPositions.isEmpty ? nil : "Sem preço para " + missingPositions.joined(separator: " e ")),
         Source(id: "PTAX de venda simulada", depends: "Conversão e efeito cambial",
                reason: end.rate == nil ? "Falta a cotação final" : nil)]
    }
    var coverage: String { "\(sources.filter { $0.reason == nil }.count)/\(sources.count)" }
}
