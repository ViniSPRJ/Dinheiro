import SwiftUI

/// Formulário simulado de lançamento. Não lê nem grava dados reais e não usa rede.
/// As contas são fictícias. O envio vai somente ao callback injetado, na confirmação.
struct EntryForm: View {
    struct Account: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
        let currency: String

        var core: EntryDraft.Account { EntryDraft.Account(id: id, currency: currency) }
    }

    static let fictitiousAccounts: [Account] = [
        Account(id: "sint-brl", name: "Conta corrente sintética (BRL)", currency: "BRL"),
        Account(id: "sint-brl-2", name: "Reserva sintética (BRL)", currency: "BRL"),
        Account(id: "sint-usd", name: "Conta dólar sintética (USD)", currency: "USD"),
    ]

    /// Padrão de simulação: aguarda e confirma, sem gravar nada.
    static let simulatedSubmit: EntryService.Submit = { _ in
        try await Task.sleep(for: .milliseconds(800))
    }

    @Environment(\.dismiss) private var dismiss
    @StateObject private var service: EntryService

    @State private var kind: EntryDraft.Kind = .expense
    @State private var date = ""
    @State private var amount = ""
    @State private var summary = ""
    @State private var accountID = EntryForm.fictitiousAccounts[0].id
    @State private var destinationID = EntryForm.fictitiousAccounts[1].id
    @State private var problems: [EntryDraft.Problem] = []
    @State private var review: EntryDraft.Valid?

    init(submit: @escaping EntryService.Submit = EntryForm.simulatedSubmit) {
        _service = StateObject(wrappedValue: EntryService(submit: submit))
    }

    private var account: Account {
        Self.fictitiousAccounts.first { $0.id == accountID } ?? Self.fictitiousAccounts[0]
    }

    private var destination: Account? {
        kind == .transfer ? Self.fictitiousAccounts.first { $0.id == destinationID } : nil
    }

    private var draft: EntryDraft {
        EntryDraft(kind: kind, date: date, amountText: amount, description: summary,
                   account: account.core, destination: destination?.core)
    }

    var body: some View {
        NavigationStack {
            Form {
                banner
                if let review {
                    reviewSection(review)
                } else {
                    editSection
                }
            }
            .navigationTitle("Novo lançamento simulado")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { dismiss() }
                        .disabled(service.phase == .submitting)
                }
            }
            .interactiveDismissDisabled(service.phase == .submitting)
        }
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Seções

    private var banner: some View {
        Label {
            Text("Esta simulação usa contas fictícias. Nenhum dado será gravado ou enviado.")
                .font(.footnote.weight(.semibold))
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .foregroundStyle(Color.warning)
        .accessibilityElement(children: .combine)
    }

    private var editSection: some View {
        Group {
            Section("Lançamento") {
                Picker("Tipo", selection: $kind) {
                    Text("Receita").tag(EntryDraft.Kind.income)
                    Text("Despesa").tag(EntryDraft.Kind.expense)
                    Text("Transferência").tag(EntryDraft.Kind.transfer)
                }
                .pickerStyle(.segmented)
                TextField("Data (AAAA-MM-DD)", text: $date)
                    .accessibilityLabel("Data no formato AAAA-MM-DD")
                TextField("Valor (ex.: 1.234,56)", text: $amount)
                    .accessibilityLabel("Valor em reais ou dólares, no formato pt-BR")
                TextField("Descrição", text: $summary)
            }

            Section(kind == .transfer ? "Origem" : "Conta") {
                Picker("Conta", selection: $accountID) {
                    ForEach(Self.fictitiousAccounts) { option in
                        Text(option.name).tag(option.id)
                    }
                }
            }

            if kind == .transfer {
                Section("Destino") {
                    Picker("Conta de destino", selection: $destinationID) {
                        ForEach(Self.fictitiousAccounts) { option in
                            Text(option.name).tag(option.id)
                        }
                    }
                }
            }

            if !problems.isEmpty {
                Section {
                    ForEach(problems.indices, id: \.self) { index in
                        Text(Self.message(for: problems[index]))
                            .font(.footnote)
                            .foregroundStyle(Color.danger)
                    }
                }
            }

            Section {
                Button("Revisar") { revise() }
                    .disabled(service.phase == .submitting)
            }
        }
    }

    private func reviewSection(_ valid: EntryDraft.Valid) -> some View {
        Group {
            Section("Revisão") {
                LabeledContent("Tipo", value: Self.kindLabel(valid.kind))
                LabeledContent("Data", value: CivilDate.display(valid.date) ?? valid.date)
                LabeledContent("Valor", value: valid.amount.formatted(
                    .currency(code: valid.account.currency).locale(Locale(identifier: "pt_BR"))))
                LabeledContent("Descrição", value: valid.description)
                LabeledContent(valid.kind == .transfer ? "Origem" : "Conta", value: account.name)
                if let destination, valid.kind == .transfer {
                    LabeledContent("Destino", value: destination.name)
                }
            }

            Section {
                statusView
            }

            Section {
                Button("Confirmar simulação") {
                    service.send(valid)
                }
                .disabled(!service.canSend)
                .accessibilityHint("Envia somente ao simulador. Nada é gravado.")

                Button("Voltar e editar") { review = nil }
                    .disabled(!service.canSend)
            }
        }
    }

    @ViewBuilder private var statusView: some View {
        switch service.phase {
        case .idle:
            Text("Nada foi enviado ainda.")
                .foregroundStyle(Color.muted)
        case .submitting:
            HStack(spacing: 8) {
                ProgressView()
                Text("Simulando envio…")
            }
        case .confirmed:
            Text("Simulação concluída. Nada foi gravado.")
                .foregroundStyle(Color.success)
        case .notApplied(let message):
            Text("Não aplicado. \(message) Você pode revisar e tentar de novo; o rascunho foi mantido.")
                .foregroundStyle(Color.danger)
        case .uncertain:
            Text("Resultado incerto: a simulação não confirmou o desfecho. Novo envio bloqueado para evitar duplicidade. Confira o extrato antes de qualquer nova tentativa.")
                .foregroundStyle(Color.warning)
        }
    }

    // MARK: - Ações e textos

    private func revise() {
        switch draft.validated() {
        case .success(let valid):
            problems = []
            review = valid
        case .failure(let error):
            problems = error.problems
            review = nil
        }
    }

    private static func kindLabel(_ kind: EntryDraft.Kind) -> String {
        switch kind {
        case .income: return "Receita"
        case .expense: return "Despesa"
        case .transfer: return "Transferência"
        }
    }

    private static func message(for problem: EntryDraft.Problem) -> String {
        switch problem {
        case .date: return "Data inválida. Use AAAA-MM-DD, com data real."
        case .amount: return "Valor inválido. Use valor positivo com até duas casas, como 1.234,56."
        case .description: return "Descrição deve ter de 1 a 500 caracteres, sem espaços nas extremidades."
        case .account: return "Escolha uma conta em BRL ou USD."
        case .destination: return "Transferência exige conta de destino. Receita e despesa não têm destino."
        case .sameAccount: return "Origem e destino devem ser contas diferentes."
        case .currencyMismatch: return "Origem e destino devem ter a mesma moeda. Não há conversão."
        }
    }
}

#if DEBUG
#Preview("Formulário simulado") {
    EntryForm()
}

#Preview("Não aplicado") {
    EntryForm { _ in
        throw EntrySubmitError.notApplied("Sem saldo sintético suficiente.")
    }
}

#Preview("Resultado incerto") {
    EntryForm { _ in
        throw URLError(.timedOut)
    }
}
#endif
