#if os(macOS)
import SwiftUI

/// Aportes, rendimento, gastos, câmbio e ajuste entre dois fechamentos, com evidências por lançamento.
/// Os saldos continuam visíveis mesmo quando a decomposição não puder ser verificada.
/// Usa dados fictícios de teste e não afirma rendimento positivo.
struct WeeklyFlowsView: View {
    let history: WeeklyHistory
    let currency: String

    var body: some View {
        let breakdown = history.breakdown(currency: currency)

        VStack(alignment: .leading, spacing: 20) {
            flowsSection(breakdown)
            evidenceSection
        }
        .frame(maxWidth: 680, alignment: .leading)
    }

    @ViewBuilder
    private func flowsSection(_ breakdown: WeeklyBreakdown?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Decomposição em \(currency)")
                .font(.headline)
            if let breakdown {
                line("Saldo inicial", Money(breakdown.change.before).formatted(currency))
                line("Saldo final", Money(breakdown.change.after).formatted(currency))
                Divider()
                line("Aportes", signed(breakdown.inflow))
                line(breakdown.earnings < 0 ? "Rendimento (perda)" : "Rendimento", signed(breakdown.earnings))
                line("Gastos subtraídos", "−" + Money(breakdown.spending).formatted(currency))
                line("Câmbio sobre o saldo inicial", signed(breakdown.change.fx))
                if history.hasExchange {
                    line("Efeito das conversões à PTAX final", signed(breakdown.exchange))
                }
                line("Ajuste de centavos", signed(breakdown.adjustment))
                Divider()
                line("Total da variação", signed(breakdown.change.change), emphasized: true)
                Text("Aportes, rendimentos e gastos usam a taxa final. O câmbio incide sobre o saldo inicial. O ajuste considera o arredondamento de cada parcela.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Decomposição indisponível em \(currency) para estes fechamentos. Os saldos continuam visíveis acima.")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var evidenceSection: some View {
        let flows = history.flows ?? []
        return DisclosureGroup("Evidências por lançamento (\(flows.count))") {
            if flows.isEmpty {
                Text("Nenhum lançamento disponível.")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(flows) { flow in
                            flowRow(flow)
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
        }
    }

    private func flowRow(_ flow: WeeklyFlow) -> some View {
        let isExchange = flow.kind == "exchange"
        return VStack(alignment: .leading, spacing: 2) {
            if isExchange {
                Text(Self.kindName(flow.kind))
                exchangeLegs(flow)
                exchangeNotes(flow)
            } else {
                HStack {
                    Text(Self.kindName(flow.kind))
                    Spacer(minLength: 8)
                    Text(Money(flow.amount).formatted(flow.currency))
                        .monospacedDigit()
                }
                if let destination = flow.destinationId {
                    Text("De \(flow.sourceId) para \(destination) · sem efeito no total").font(.caption)
                }
            }
            Text("\(Self.displayDate(flow.date)) · \(flow.currency) · \(flow.id) · fonte \(flow.sourceId) · versão \(flow.version) · referência \(flow.referenceVersion)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// Pernas da conversão: origem e destino, na moeda de cada lado.
    private func exchangeLegs(_ flow: WeeklyFlow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            legLine("Origem", Money(flow.amount).formatted(flow.currency))
            if let amount = flow.destinationAmount, let destinationCurrency = flow.destinationCurrency {
                legLine("Destino · \(flow.destinationId ?? "—")", Money(amount).formatted(destinationCurrency))
            } else {
                legLine("Destino · \(flow.destinationId ?? "—")", "indisponível")
            }
        }
    }

    private func legLine(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .monospacedDigit()
        }
        .font(.caption)
    }

    /// Taxa efetiva, comparação com a PTAX do fechamento posterior e tarifa, sem presumir custo zero.
    private func exchangeNotes(_ flow: WeeklyFlow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(effectiveRateText(flow))
            Text(closeComparisonText(flow))
                .foregroundStyle(.secondary)
            Text(feeText(flow))
                .foregroundStyle(.secondary)
        }
        .font(.caption)
    }

    private func effectiveRateText(_ flow: WeeklyFlow) -> String {
        guard let effective = flow.effectiveRate else { return "Taxa efetiva indisponível." }
        return "Taxa efetiva sem tarifas (BRL/USD) · \(Self.rate(effective))"
    }

    private func closeComparisonText(_ flow: WeeklyFlow) -> String {
        let after = history.after
        guard let closeRate = after.rate else {
            return "PTAX esperada em \(Self.displayDate(after.expectedRateDate)) sem confirmação. Comparação indisponível."
        }
        var head = after.rateDate.map { "PTAX publicada em \(Self.displayDate($0))" }
            ?? "PTAX sem data de publicação informada"
        if let published = after.rateDate, published < after.date {
            head += " (anterior ao fechamento de \(Self.displayDate(after.date)))"
        }
        let base = "\(head) · \(Self.rate(closeRate)) BRL/USD. Referência do fechamento."
        guard let effective = flow.effectiveRate else { return base }
        let difference = effective - closeRate
        return base + " Diferença da taxa efetiva · " + (difference > 0 ? "+" : "") + Self.rate(difference) + " BRL/USD."
    }

    private func feeText(_ flow: WeeklyFlow) -> String {
        if let feeId = flow.feeId {
            return "Tarifa no lançamento \(feeId), já incluído em gastos."
        }
        return "Sem evidência de tarifa. O custo é desconhecido."
    }

    private func line(_ title: String, _ value: String, emphasized: Bool = false) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .monospacedDigit()
                .fontWeight(emphasized ? .semibold : .regular)
        }
        .accessibilityElement(children: .combine)
    }

    private func signed(_ value: Decimal) -> String {
        let text = Money(value).formatted(currency)
        return value > 0 ? "+" + text : text
    }

    /// Converte yyyy-MM-dd em dd/MM/yyyy; mantém o texto original se não estiver nesse formato.
    private static func displayDate(_ iso: String) -> String {
        let parts = iso.split(separator: "-")
        guard parts.count == 3 else { return iso }
        return "\(parts[2])/\(parts[1])/\(parts[0])"
    }

    private static let locale = Locale(identifier: "pt_BR")

    private static func rate(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(4...8)).locale(locale))
    }

    private static func kindName(_ kind: String) -> String {
        switch kind {
        case "exchange": return "Conversão de moeda"
        case "transfer": return "Transferência interna"
        case "inflow": return "Aporte"
        case "earnings": return "Rendimento"
        case "spending": return "Gasto"
        default: return kind
        }
    }
}
#endif
