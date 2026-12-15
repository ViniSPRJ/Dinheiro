#if os(macOS)
import SwiftUI

/// Leitura do razão de saldos calculado pelo servidor. Somente leitura: não grava nem concilia.
/// Saldos são assinados por conta (cartão e dívida negativos) e nunca somados entre moedas.
struct WealthLedgerPanel: View {
    let repository: FinanceRepository

    private enum Phase { case loading, failed(String), loaded(WealthLedger) }
    private static let kinds = [
        "CHECKING": "Conta corrente", "SAVINGS": "Poupança", "CREDIT_CARD": "Cartão de crédito",
        "INVESTMENT": "Investimentos", "CRYPTO": "Cripto", "CASH": "Dinheiro", "LOAN": "Empréstimo",
        "PROPERTY": "Imóvel", "OTHER": "Outros",
    ]

    @Environment(\.dismiss) private var dismiss
    @State private var balances: [String: String] = [:]
    @State private var showingReference = false
    @State private var showingProof = false
    @State private var phase = Phase.loading
    @State private var purchases: [WealthPurchase] = []
    @State private var pairs: [WealthPair] = []
    @State private var version: String?
    @State private var attempt = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Conciliação patrimonial").font(.title2.bold())
                Text("Do saldo inicial até hoje. Dívidas em aberto aparecem com sinal negativo.")
                    .font(.callout).foregroundColor(.muted)
            }
            .accessibilityElement(children: .contain)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack {
                if case .loaded(let ledger) = phase {
                    WealthPairEditor(ledger: ledger) { pair in
                        pairs.append(pair)
                        version = ledger.version
                        phase = .loading
                        attempt += 1
                    }
                    .disabled(pairs.count >= 200)
                    if !pairs.isEmpty || !purchases.isEmpty {
                        Button("Limpar vínculos") { pairs = []; purchases = []; phase = .loading; attempt += 1 }
                    }
                    if !ledger.availablePurchases.isEmpty {
                        WealthPurchaseEditor(ledger: ledger) { link in
                            purchases.append(link)
                            version = ledger.version
                            phase = .loading
                            attempt += 1
                        }.disabled(purchases.count >= 200)
                    }
                }
                Spacer()
                Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(minWidth: 640, idealWidth: 720, minHeight: 520, idealHeight: 640)
        .background(Color.bg)
        .foregroundColor(.text)
        .task(id: attempt) { await load() }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading:
            ProgressView("Carregando razão…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                Label(message, systemImage: "exclamationmark.triangle").foregroundColor(.danger)
                if version != nil {
                    Text("Se o histórico mudou, recarregar descarta os vínculos temporários.")
                    Button("Tentar novamente") { phase = .loading; attempt += 1 }
                }
                Button("Recarregar sem pares") { pairs = []; purchases = []; version = nil; phase = .loading; attempt += 1 }
            }
        case .loaded(let ledger):
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    notices(ledger)
                    if ledger.coverageReady == true {
                        Button("Conferir planilha independente…") { showingReference = true }
                            .sheet(isPresented: $showingReference) {
                                ClosingReferencePanel(ledger: ledger) {
                                    try await repository.wealthLedger(version: ledger.version,
                                                                      pairs: pairs, purchases: purchases)
                                }
                            }
                        Button("Conferir patrimônio líquido…") { showingProof = true }
                            .buttonStyle(.borderedProminent)
                            .sheet(isPresented: $showingProof) {
                                LedgerProofPanel(ledger: ledger, repository: repository, balances: $balances)
                            }
                    } else {
                        Text("Fechamento indisponível. Verifique a cobertura das fontes e os movimentos pendentes.")
                            .foregroundColor(.muted)
                    }
                    section("Totais por moeda") { ForEach(ledger.totals, id: \.currency) { total($0) } }
                    section("Contas") { ForEach(ledger.accounts) { account($0) } }
                    section("Movimentos") { ForEach(ledger.entries) { entry($0, ledger) } }
                    if !ledger.positions.isEmpty {
                        section("Posições fora do total") {
                            Text("O custo é informativo e não entra no total das contas.").font(.caption).foregroundColor(.muted)
                            ForEach(Array(ledger.positions.enumerated()), id: \.offset) { Text("• " + $0.element) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private func notices(_ ledger: WealthLedger) -> some View {
        let differing = ledger.accounts.filter { $0.difference.value != 0 }.count
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(ledger.issues.enumerated()), id: \.offset) {
                Label($0.element, systemImage: "exclamationmark.triangle").foregroundColor(.warning)
            }
            if differing > 0 {
                Label("\(differing) \(differing == 1 ? "conta tem" : "contas têm") diferença entre saldo esperado e final.",
                      systemImage: "plusminus.circle").foregroundColor(.warning)
            }
            Text("Valores calculados pelo servidor a partir dos lançamentos registrados. Confira com o extrato do banco.")
                .font(.caption).foregroundColor(.muted)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ body: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            body()
        }
    }

    private func card<Content: View>(@ViewBuilder _ body: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4, content: body)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .contain)
    }

    private func line(_ label: String, _ money: Money, _ currency: String, alert: Bool = false) -> some View {
        HStack {
            Text(label).foregroundColor(.muted)
            Spacer()
            Text(money.formatted(currency)).monospacedDigit().foregroundColor(alert && money.value != 0 ? .warning : .text)
        }
        .font(.callout)
    }

    private func total(_ total: WealthLedger.Total) -> some View {
        let c = total.currency
        return card {
            Text(c).font(.subheadline.bold())
            line("Saldo inicial", total.opening, c)
            line("Entradas", total.income, c)
            line("Saídas, incluindo juros", total.expense, c)
            line("Compras de investimentos", total.purchases, c)
            line("Transferências internas", total.internalTransfers, c)
            line("Pagamentos de cartão", total.cardPayments, c)
            line("Principal de dívidas", total.principal, c)
            line("Juros de dívidas, incluídos nas saídas", total.interest, c)
            if total.unsplitDebt.value > 0 { line("Dívida sem composição", total.unsplitDebt, c, alert: true) }
            if total.pendingCredits.value > 0 { line("Entradas a conferir", total.pendingCredits, c, alert: true) }
            if total.pendingDebits.value > 0 { line("Saídas a conferir", total.pendingDebits, c, alert: true) }
            line("Saldo final", total.closing, c)
            line("Diferença", total.difference, c, alert: true)
        }
    }

    private func account(_ account: WealthLedger.Account) -> some View {
        let c = account.currency
        return card {
            HStack {
                Text(account.name).font(.subheadline.bold())
                Spacer()
                Text("\(Self.kinds[account.kind] ?? account.kind) · \(c)").font(.caption).foregroundColor(.muted)
            }
            line("Inicial", account.opening, c)
            line("Final", account.closing, c)
            line("Esperado pelos lançamentos", account.expected, c)
            line("Diferença", account.difference, c, alert: true)
            StatementProof(account: account, reference: Binding(get: { balances[account.id] ?? "" }, set: { balances[account.id] = $0 }))
        }
    }

    private func entry(_ entry: WealthLedger.Entry, _ ledger: WealthLedger) -> some View {
        card {
            HStack {
                Text(entry.date).monospacedDigit().foregroundColor(.muted)
                Text(entry.description).lineLimit(1)
                Spacer()
                Text(entry.amount.formatted(entry.currency)).monospacedDigit()
            }
            .font(.callout)
            Text("\(entry.kind) · de \(name(entry.from, ledger)) para \(name(entry.to, ledger))")
                .font(.caption).foregroundColor(.muted)
            if entry.interest.value != 0 {
                Text("Juros: \(entry.interest.formatted(entry.currency))").font(.caption).foregroundColor(.muted)
            }
        }
    }

    private func name(_ id: String?, _ ledger: WealthLedger) -> String {
        guard let id else { return "—" }
        return ledger.accounts.first { $0.id == id }?.name ?? "conta fora da lista"
    }

    private func load() async {
        do {
            let ledger = try await repository.wealthLedger(version: version, pairs: pairs, purchases: purchases)
            try Task.checkCancellation()
            if version != ledger.version { balances = [:] }
            version = ledger.version
            phase = .loaded(ledger)
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed((error as? LocalizedError)?.errorDescription ?? "Não foi possível carregar o razão de saldos.")
        }
    }
}
private struct StatementProof: View {
    let account: WealthLedger.Account
    @Binding var reference: String
    var body: some View {
        HStack {
            TextField("Saldo final no extrato", text: $reference, prompt: Text("Extrato · 0,00"))
                .textFieldStyle(.roundedBorder)
                .frame(width: 170)
            if let amount = LedgerProof.amount(reference) {
                let delta = amount - account.closing.value
                Text(delta == 0 ? "Confere com o saldo informado" : "Extrato menos sistema · " + Money(delta).formatted(account.currency))
                    .foregroundStyle(delta == 0 ? Color.success : Color.warning)
            } else {
                Text("Com sinal e vírgula, sem milhar. Só nesta tela.").foregroundStyle(Color.muted)
            }
        }.font(.caption)
    }
}
#endif
