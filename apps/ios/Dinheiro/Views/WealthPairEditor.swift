#if os(macOS)
import SwiftUI

/// Pareamento manual de uma saída com uma entrada. Só em memória: nada é salvo.
struct WealthPairEditor: View {
    let ledger: WealthLedger
    let onApply: (WealthPair) -> Void

    @State private var showing = false

    var body: some View {
        Button("Parear manualmente") { showing = true }
            .sheet(isPresented: $showing) {
                PairSheet(ledger: ledger, onApply: onApply)
            }
    }
}

private struct PairSheet: View {
    let ledger: WealthLedger
    let onApply: (WealthPair) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var debitID: String?
    @State private var creditID: String?
    @State private var interestText = ""
    @State private var confirmed = false

    // Saída: from preenchido e to vazio. Entrada: o oposto. Nada é inferido.
    private var debits: [WealthLedger.Entry] { ledger.entries.filter { $0.from != nil && $0.to == nil && $0.kind != "Compra de investimento" } }
    private var credits: [WealthLedger.Entry] { ledger.entries.filter { $0.from == nil && $0.to != nil } }
    private var debit: WealthLedger.Entry? { debits.first { $0.id == debitID } }
    private var credit: WealthLedger.Entry? { credits.first { $0.id == creditID } }

    private var difference: Decimal? {
        guard let debit, let credit else { return nil }
        return debit.amount.value - credit.amount.value
    }

    private func account(_ id: String?) -> WealthLedger.Account? {
        ledger.accounts.first { $0.id == id }
    }

    /// Motivo para não parear, ou nil quando o par é válido.
    private var problem: String? {
        guard let debit, let credit, let difference else { return "Escolha uma saída e uma entrada." }
        guard debit.currency == credit.currency else { return "As moedas são diferentes." }
        guard debit.date == credit.date else { return "As datas são diferentes." }
        guard debit.from != credit.to else { return "As contas precisam ser diferentes." }
        if difference == 0 { return nil }
        guard difference > 0, account(credit.to)?.kind == "LOAN" else {
            return "Valores diferentes só são aceitos com entrada em empréstimo e saída maior."
        }
        guard interestText.wholeMatch(of: /[0-9]{1,13},[0-9]{2}/) != nil,
              Decimal(string: interestText.replacing(",", with: "."), locale: Locale(identifier: "en_US_POSIX")) == difference else {
            return "Digite os juros exatos, como 12,34."
        }
        return nil
    }

    /// Juros canônicos: ponto decimal e dois dígitos.
    private var interest: String? {
        guard problem == nil, let debit, let credit else { return nil }
        return debit.amount.value == credit.amount.value ? "0.00" : interestText.replacing(",", with: ".")
    }

    private func label(_ entry: WealthLedger.Entry) -> String {
        "\(account(entry.from ?? entry.to)?.name ?? "—") · \(entry.date) · \(entry.description) · \(entry.amount.formatted(entry.currency))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Form {
                Picker("Saída (débito)", selection: $debitID) {
                    Text("Escolha").tag(nil as String?)
                    ForEach(debits) { Text(label($0)).tag($0.id as String?) }
                }
                Picker("Entrada (crédito)", selection: $creditID) {
                    Text("Escolha").tag(nil as String?)
                    ForEach(credits) { Text(label($0)).tag($0.id as String?) }
                }
                if let debit, let credit, let difference {
                    Section("Composição") {
                        LabeledContent("Conta de saída", value: account(debit.from)?.name ?? "—")
                        LabeledContent("Conta de entrada", value: account(credit.to)?.name ?? "—")
                        LabeledContent("Valor de saída", value: debit.amount.formatted(debit.currency))
                        LabeledContent("Valor de entrada", value: credit.amount.formatted(credit.currency))
                        LabeledContent("Data", value: debit.date)
                        LabeledContent("Descrição", value: debit.description)
                        LabeledContent("Diferença", value: Money(difference).formatted(debit.currency))
                        if difference > 0 {
                            TextField("Juros exatos (ex.: 12,34)", text: $interestText)
                                .accessibilityLabel("Juros exatos")
                        }
                        Toggle("Confirmo que esta composição está correta", isOn: $confirmed)
                    }
                }
            }
            .formStyle(.grouped)
            .onChange(of: "\(debitID ?? "")|\(creditID ?? "")|\(interestText)") { _, _ in confirmed = false }

            Text("Somente movimentos realizados em contas ativas. Pendentes e futuros ficam fora da lista.").font(.caption)
            if let problem { Text(problem).foregroundStyle(.secondary) }
            HStack {
                Text("Pareamento apenas nesta sessão. Nada é salvo.").foregroundStyle(.secondary)
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Parear") {
                    if let interest, let debit, let credit {
                        onApply(WealthPair(debitId: debit.id, creditId: credit.id, interest: interest))
                        dismiss()
                    }
                }
                .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                .disabled(problem != nil || !confirmed)
            }
        }
        .padding()
        .frame(width: 590, height: 500)
    }
}
#endif
