#if os(macOS)
import SwiftUI

/// Fechamento autenticado temporário. Saldos e valores são digitados à mão; nada é preenchido
/// automaticamente e nada é gravado.
struct LedgerProofPanel: View {
    let ledger: WealthLedger
    let repository: FinanceRepository

    @Environment(\.dismiss) private var dismiss
    private var asOf: String { ledger.asOf ?? "" }
    @Binding var balances: [String: String]
    @State private var valuations: [String: String] = [:]
    @State private var currencies: [String: String] = [:]
    @State private var included: Set<String> = []
    @State private var liabilitiesConfirmed = false
    @State private var quote: PTAX?
    @State private var quoteNote: String?
    @State private var loadingQuote = false
    @State private var comparing = false


    private var holdings: [WealthLedger.Holding] { ledger.holdings ?? [] }

    /// Lacunas do formulário. Enquanto houver alguma, nenhum resultado é mostrado.
    private var gaps: [String] {
        var list: [String] = []
        if ledger.coverageReady != true { list.append("Cobertura incompleta.") }
        for account in ledger.accounts {
            guard let balance = LedgerProof.amount(balances[account.id] ?? "") else {
                list.append("Informe o saldo de \(account.name).")
                continue
            }
            if balance != account.closing.value {
                list.append("\(account.name) · diferença de \(Money(balance - account.closing.value).formatted(account.currency))")
            }
        }
        for holding in holdings where !included.contains(holding.id) {
            if currencies[holding.id] == nil { list.append("Escolha a moeda de \(holding.name).") }
            if let value = LedgerProof.amount(valuations[holding.id] ?? ""), value >= 0 { continue }
            list.append("Confira o valor de mercado de \(holding.name).")
        }
        if !liabilitiesConfirmed { list.append("Confirme que os passivos estão completos.") }
        return list
    }

    /// A PTAX só é usada quando a data é exatamente a do razão.
    private var usableQuote: PTAX? {
        guard let quote, LedgerProof.valid(quote, on: asOf) else { return nil }
        return quote
    }

    private var proof: LedgerProof? {
        guard gaps.isEmpty else { return nil }
        // Posições já incluídas no saldo da corretora não entram em valuations.
        return LedgerProof.close(ledger,
            balances: balances,
            valuations: valuations.filter { !included.contains($0.key) },
            currencies: currencies,
            included: included,
            liabilitiesConfirmed: liabilitiesConfirmed,
            quote: usableQuote)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Form {
                Section("Data do fechamento") {
                    Text("Extratos de \(CivilDate.display(asOf) ?? asOf) · use vírgula e dois decimais. Informe dívidas com sinal negativo.")
                }
                Section("Saldos finais por conta") {
                    ForEach(ledger.accounts) { account in
                        TextField("\(account.name) (\(account.currency))", text: field($balances, account.id))
                    }
                }
                if !holdings.isEmpty {
                    Section("Posições") {
                    ForEach(holdings) { holding in
                        Picker(holding.name, selection: Binding(get: { currencies[holding.id] }, set: { currencies[holding.id] = $0 })) {
                            Text("Escolha").tag(nil as String?)
                            Text("BRL").tag("BRL" as String?)
                            Text("USD").tag("USD" as String?)
                        }
                        if let id = holding.brokerageId,
                           let account = ledger.accounts.first(where: { $0.id == id && $0.kind == "INVESTMENT" }) {
                            Toggle("O saldo de \(account.name) já inclui \(holding.name)", isOn: isIncluded(holding.id))
                        }
                        if !included.contains(holding.id) {
                            TextField("Valor de mercado na data", text: field($valuations, holding.id))
                        }
                    }
                    }
                }
                Section("Passivos") {
                    Toggle("Confirmo que todas as posições e dívidas estão representadas neste fechamento", isOn: $liabilitiesConfirmed)
                }
                Section("PTAX") {
                    Button(loadingQuote ? "Consultando…" : "Consultar PTAX") { Task { await fetchQuote() } }
                        .disabled(loadingQuote)
                    if let usableQuote {
                        LabeledContent("PTAX venda", value: "US$ 1 = R$ \(usableQuote.rate.value)")
                    }
                    if usableQuote == nil { Text("Sem PTAX desta data, os saldos permanecem por moeda.").font(.caption) }
                    if let quoteNote { Text(quoteNote).foregroundStyle(.secondary) }
                }
                if let proof {
                    Section("Resultado") {
                        LabeledContent("Nativo BRL", value: Money(proof.brl).formatted("BRL"))
                        LabeledContent("Nativo USD", value: Money(proof.usd).formatted("USD"))
                        if let value = proof.inBRL { LabeledContent("Convertido em BRL", value: Money(value).formatted("BRL")) }
                        if let value = proof.inUSD { LabeledContent("Convertido em USD", value: Money(value).formatted("USD")) }
                        Button("Simular com fechamento anterior…") { comparing = true }
                            .sheet(isPresented: $comparing) {
                                PriorClosingPanel(ledger: ledger, repository: repository, currencies: currencies,
                                                  included: included, current: ClosingPoint(date: asOf, brl: proof.brl,
                                                  usd: proof.usd, rate: usableQuote?.rate.value))
                            }
                    }
                } else if !gaps.isEmpty {
                    Section("Lacunas") {
                        ForEach(Array(gaps.enumerated()), id: \.offset) { Text($0.element) }
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Text("Dados apenas em memória. Nada é gravado.").foregroundStyle(.secondary)
                Spacer()
                Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding()
        .frame(minWidth: 560, minHeight: 520)
    }

    private func field(_ store: Binding<[String: String]>, _ key: String) -> Binding<String> {
        Binding(get: { store.wrappedValue[key] ?? "" }, set: { store.wrappedValue[key] = $0 })
    }

    private func isIncluded(_ id: String) -> Binding<Bool> {
        Binding(get: { included.contains(id) }, set: { on in
            if on { included.insert(id) } else { included.remove(id) }
        })
    }

    @MainActor
    private func fetchQuote() async {
        quote = nil
        loadingQuote = true
        defer { loadingQuote = false }
        do {
            let fetched = try await repository.quote()
            quote = fetched
            quoteNote = LedgerProof.valid(fetched, on: asOf) ? nil : "Cotação inválida ou de outra data."
        } catch {
            quoteNote = "Não foi possível consultar a PTAX."
        }
    }
}
#endif
