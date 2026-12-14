#if os(macOS)
import SwiftUI

struct ReceiptReviewPanel: View {
    let preview: LocalStatement.Document
    let repository: FinanceRepository?
    @State private var draft: ReceiptReview
    @State private var ledger: WealthLedger?
    @State private var confirmed: WealthLedger.Entry?
    @State private var checked = false
    @State private var loading = false
    @State private var authenticated = false
    @State private var message: String?
    @State private var operation: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss

    init(preview: LocalStatement.Document, repository: FinanceRepository?) {
        self.preview = preview
        self.repository = repository
        _draft = State(initialValue: ReceiptReview(text: preview.text))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Conferir recibo").font(.title2.bold())
            Text(authenticated ? "Perfil de teste autenticado" : "Exemplo local · dados fictícios").font(.headline)
            Text("A imagem e o texto ficam no Mac. Fechar descarta a conferência.")
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading) {
                    Text("Original · página 1").font(.headline)
                    if let image = NSImage(data: preview.png) {
                        Image(nsImage: image).resizable().scaledToFit()
                            .accessibilityLabel("Recibo de exemplo")
                    }
                    Text(preview.ocr ? "OCR local" : "Texto do PDF").font(.headline)
                    ScrollView {
                        Text(preview.text).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(minHeight: 85)
                }.frame(width: 300)
                Form {
                    if let ledger {
                        if ledger.coverageReady != true {
                            Text("Histórico incompleto. Confira as pendências em Conciliação.")
                        } else if let confirmed {
                            Section("Conferido nesta prévia") {
                                Label(confirmed.description, systemImage: "checkmark.circle")
                                LabeledContent("Conta", value: accountName(ledger))
                                LabeledContent("Data", value: CivilDate.display(draft.date) ?? draft.date)
                                LabeledContent("Saída", value: confirmed.amount.formatted(draft.currency))
                                Text("Nenhum lançamento foi criado ou alterado.")
                                Button("Desfazer conferência") { self.confirmed = nil; checked = false }
                            }
                        } else {
                            Section("Compra · confira com o original") {
                                Picker("Conta", selection: $draft.accountID) {
                                    Text("Escolha").tag("")
                                    ForEach(ledger.accounts) { account in
                                        Text("\(account.name) · \(account.currency)").tag(account.id)
                                    }
                                }
                                TextField("Data", text: $draft.date, prompt: Text("AAAA-MM-DD"))
                                Picker("Moeda", selection: $draft.currency) {
                                    Text("Escolha").tag("")
                                    Text("BRL").tag("BRL")
                                    Text("USD").tag("USD")
                                }
                                TextField("Total pago", text: $draft.amount, prompt: Text("35,50"))
                                if ReceiptHint.total(preview.text) == nil {
                                    Text("Sem total inequívoco. Informe a moeda e o valor do original.")
                                }
                            }
                            if let matches = draft.matches(ledger) {
                                if matches.count == 1 {
                                    Toggle("Conferi o original, a conta e a descrição da compra", isOn: $checked)
                                }
                                ReceiptCandidates(entries: matches, currency: draft.currency) { entry in
                                    guard checked else { return }
                                    refresh(entry)
                                }.disabled(!checked && matches.count == 1)
                            } else {
                                Text("Escolha a conta e sua moeda. Use uma data válida até o fechamento e valor positivo com vírgula e dois decimais.")
                            }
                        }
                    }
                    if let message { Text(message).foregroundStyle(.secondary) }
                }.formStyle(.grouped).disabled(loading)
            }
            HStack {
                Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                if repository != nil {
                    Button(authenticated ? "Usar exemplo local" : "Usar perfil de teste autorizado") {
                        authenticated.toggle()
                        ledger = nil
                        draft = ReceiptReview(text: preview.text)
                        refresh(nil)
                    }.disabled(loading)
                }
                Button("Atualizar histórico") { refresh(nil) }.disabled(loading)
            }
        }
        .padding()
        .frame(minWidth: 780, minHeight: 540)
        .onChange(of: draft) { checked = false; confirmed = nil; message = nil }
        .onAppear { refresh(nil) }
        .onDisappear { operation?.cancel() }
    }

    private func accountName(_ ledger: WealthLedger) -> String {
        ledger.accounts.first(where: { $0.id == draft.accountID })?.name ?? ""
    }

    private func refresh(_ selected: WealthLedger.Entry?) {
        guard !loading else { return }
        let version = ledger?.version
        let original = draft
        confirmed = nil
        checked = false
        message = nil
        loading = true
        operation = Task {
            defer { loading = false }
            do {
                guard preview.isReceiptFixture else { throw APIError.forbidden }
                let latest: WealthLedger
                if authenticated {
                    guard let repository else { throw APIError.forbidden }
                    latest = try await repository.receiptTestHistory()
                } else {
                    latest = try ReceiptReview.example()
                }
                try Task.checkCancellation()
                ledger = latest
                if let selected, let version, original == draft {
                    confirmed = original.revalidated(selected, version: version, latest: latest)
                    if confirmed == nil { message = "O histórico mudou. Confira os dados novamente." }
                }
                if !latest.accounts.contains(where: { $0.id == draft.accountID }) { draft.accountID = "" }
            } catch {
                guard !Task.isCancelled else { return }
                ledger = nil
                message = "Histórico indisponível. Use o exemplo local ou um perfil de teste autorizado."
            }
        }
    }
}
#endif
