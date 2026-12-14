#if os(macOS)
import SwiftUI

/// Candidatos a um comprovante, numa Section compacta. Sem estado: só há seleção quando existe
/// exatamente um candidato, e somente por botão explícito. Zero ou vários continuam pendentes.
struct ReceiptCandidates: View {
    let entries: [WealthLedger.Entry]
    let currency: String
    let onSelect: (WealthLedger.Entry) -> Void

    private var matches: [WealthLedger.Entry] {
        entries.filter { $0.currency == currency }
    }

    var body: some View {
        Section("Candidatos") {
            if matches.isEmpty {
                Text("Nenhum candidato. Pendente.").foregroundStyle(.secondary)
            } else {
                ForEach(matches.prefix(4)) { entry in
                    LabeledContent("\(entry.date) · \(entry.description)",
                                   value: "\(entry.kind) · \(entry.amount.formatted(currency))")
                }
                if matches.count > 4 {
                    Text("+\(matches.count - 4) não exibidos.").foregroundStyle(.secondary)
                }
                if matches.count == 1, let only = matches.first {
                    Button("Conferir este lançamento") { onSelect(only) }
                        .buttonStyle(.borderedProminent)
                } else {
                    Text("Pendente: \(matches.count) candidatos. Confira as despesas em Conciliação.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
#endif
