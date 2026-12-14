#if os(macOS)
import SwiftUI

/// Pareamento manual de uma compra de investimento com uma saída existente. Só em sessão.
struct WealthPurchaseEditor: View {
    let ledger: WealthLedger
    let onApply: (WealthPurchase) -> Void

    @State private var showing = false

    var body: some View {
        Button("Parear compra manualmente") { showing = true }
            .sheet(isPresented: $showing) {
                PurchaseSheet(ledger: ledger, onApply: onApply)
            }
    }
}

private struct PurchaseSheet: View {
    let ledger: WealthLedger
    let onApply: (WealthPurchase) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var positionID: String?
    @State private var debitID: String?
    @State private var confirmed = false

    private var position: WealthLedger.Position? {
        ledger.availablePurchases.first { $0.id == positionID }
    }

    /// Saídas com mesma conta, data, moeda e valor do custo. Nada é escolhido automaticamente.
    private var candidates: [WealthLedger.Entry] {
        guard let position else { return [] }
        return ledger.entries.filter {
            $0.from != nil && $0.to == nil && $0.kind != "Compra de investimento"
                && $0.from == position.accountId && $0.date == position.date
                && $0.currency == position.currency && $0.amount.value == position.cost.value
        }
    }

    private var debit: WealthLedger.Entry? {
        candidates.first { $0.id == debitID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Form {
                Picker("Compra", selection: $positionID) {
                    Text("Escolha").tag(nil as String?)
                    ForEach(ledger.availablePurchases, id: \.id) { purchase in
                        Text("\(purchase.date) · \(purchase.name) · \(purchase.cost.formatted(purchase.currency))").tag(purchase.id as String?)
                    }
                }
                .onChange(of: positionID) { _, _ in debitID = nil; confirmed = false }
                Picker("Saída", selection: $debitID) {
                    Text("Escolha").tag(nil as String?)
                    ForEach(candidates) { entry in
                        Text("\(entry.date) · \(entry.description) · \(entry.amount.formatted(entry.currency))").tag(entry.id as String?)
                    }
                }
                .disabled(position == nil)
                .onChange(of: debitID) { _, _ in confirmed = false }
                if position != nil, candidates.isEmpty {
                    Text("Nenhuma saída compatível com esta compra.").foregroundStyle(.secondary)
                }
                if let position, let debit {
                    Section("Composição") {
                        LabeledContent("Compra", value: position.name)
                        LabeledContent("Conta", value: ledger.accounts.first { $0.id == position.accountId }?.name ?? position.accountId)
                        LabeledContent("Data", value: position.date)
                        LabeledContent("Valor da saída", value: debit.amount.formatted(debit.currency))
                        LabeledContent("Custo da compra", value: position.cost.formatted(position.currency))
                        Text("Custo é o valor pago na compra, não a cotação atual. Não atualiza preço.").font(.callout).foregroundStyle(.secondary)
                        Toggle("Confirmo que esta saída corresponde a esta compra", isOn: $confirmed)
                    }
                }
            }
            HStack {
                Text("Pareamento apenas nesta sessão. Nada é salvo.").foregroundStyle(.secondary)
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Parear") {
                    if let position, let debit { onApply(WealthPurchase(debitId: debit.id, positionId: position.id)); dismiss() }
                }
                .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                .disabled(position == nil || debit == nil || !confirmed)
            }
        }
        .padding()
        .frame(minWidth: 520)
    }
}
#endif
