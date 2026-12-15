#if os(macOS)
import SwiftUI

/// Histórico entre dois fechamentos: saldos, PTAX por data, decomposição e fontes.
/// O conteúdo é colocado dentro de um ScrollView pelo chamador.
/// Usa dados fictícios de teste e separa parcelas apenas quando há evidência.
struct WeeklyHistoryResult: View {
    let history: WeeklyHistory
    @State private var currency = "BRL"

    var body: some View {
        let change = history.change(currency: currency)

        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Histórico de fechamentos")
                    .font(.headline)
                Picker("Moeda", selection: $currency) {
                    Text("BRL").tag("BRL")
                    Text("USD").tag("USD")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 200)
            }

            HStack(alignment: .top, spacing: 16) {
                closeCard("Antes", close: history.before)
                closeCard("Depois", close: history.after)
            }

            if history.flows != nil {
                WeeklyFlowsView(history: history, currency: currency)
            } else {
                decomposition(change)
            }
            if change != nil {
                WeeklyChangeAuditView(history: history, currency: currency).id(currency)
            }

            sourcesSection("Fontes do fechamento anterior", close: history.before)
            sourcesSection("Fontes do fechamento posterior", close: history.after)

            Text("Perfil de teste · Fontes e cotações fictícias.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 680, alignment: .leading)
    }

    private func closeCard(_ title: String, close: WeeklyHistory.Close) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            Text(Self.displayDate(close.date))
            Text("Versão \(close.version) · referência \(close.referenceVersion)")
                .font(.caption)
                .foregroundStyle(.secondary)
            LabeledContent("BRL", value: Money(close.brl).formatted("BRL"))
            LabeledContent("USD", value: Money(close.usd).formatted("USD"))
            Text(rateText(close.rate)).font(.callout)
            ForEach(Array(rateNotes(close).enumerated()), id: \.offset) { _, note in
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            if let version = close.rateVersion {
                Text("PTAX de venda · " + version).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func decomposition(_ change: ClosingChange?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Conferência do saldo em \(currency)")
                .font(.headline)
            if let change {
                LabeledContent("Antes", value: Money(change.before).formatted(currency))
                LabeledContent("Depois", value: Money(change.after).formatted(currency))
                LabeledContent("Variação", value: signed(change.change))
                LabeledContent("Movimento de saldo", value: signed(change.balance))
                LabeledContent("Câmbio", value: signed(change.fx))
                LabeledContent("Ajuste de centavos", value: signed(change.adjustment))
                Text("Movimentos à taxa final. Câmbio sobre o saldo inicial pela diferença entre as taxas. Em USD, usamos a taxa inversa. A variação inclui movimentações e não mede rentabilidade.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Decomposição indisponível em \(currency) para estes fechamentos.")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sourcesSection(_ title: String, close: WeeklyHistory.Close) -> some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            if close.sources.isEmpty {
                Text("Nenhuma fonte registrada.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(close.sources) { source in
                    sourceRow(source)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sourceRow(_ source: WeeklyHistory.Source) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(Self.kindName(source.kind) + " · " + source.id)
                Spacer(minLength: 8)
                Text(Money(source.kind == "debt" ? -source.amount : source.amount).formatted(source.currency))
                    .monospacedDigit()
            }
            Text("\(source.currency) · versão \(source.version) · em \(Self.displayDate(source.asOf)) · válida até \(Self.displayDate(source.validThrough))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func signed(_ value: Decimal) -> String {
        let text = Money(value).formatted(currency)
        return value > 0 ? "+" + text : text
    }

    private func rateText(_ rate: Decimal?) -> String {
        guard let rate else { return "PTAX não conferida" }
        return "PTAX conferida " + rate.formatted(.number.precision(.fractionLength(4...8)).locale(Self.locale))
    }

    private func rateNotes(_ close: WeeklyHistory.Close) -> [String] {
        var notes: [String] = []
        if let published = close.rateDate {
            notes.append("Publicada em \(Self.displayDate(published))")
        } else {
            notes.append("Publicação de \(Self.displayDate(close.expectedRateDate)) ausente ou sem confirmação.")
        }
        if close.expectedRateDate < close.date {
            notes.append("Dia sem publicação prevista. Vale a última publicação anterior.")
        }
        if let calendar = close.rateCalendar { notes.append("Calendário · \(calendar)") }
        return notes
    }

    private static let locale = Locale(identifier: "pt_BR")

    /// Converte yyyy-MM-dd em dd/MM/yyyy; mantém o texto original se não estiver nesse formato.
    private static func displayDate(_ iso: String) -> String {
        let parts = iso.split(separator: "-")
        guard parts.count == 3 else { return iso }
        return "\(parts[2])/\(parts[1])/\(parts[0])"
    }

    private static func kindName(_ kind: String) -> String {
        switch kind {
        case "asset": return "Ativo"
        case "debt": return "Dívida"
        case "portfolio": return "Carteira"
        default: return kind
        }
    }
}
#endif
