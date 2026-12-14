#if os(macOS)
import SwiftUI

struct PriorClosingPanel: View {
    let ledger: WealthLedger
    let repository: FinanceRepository
    let currencies: [String: String]
    let included: Set<String>
    let current: ClosingPoint
    @Environment(\.dismiss) private var dismiss
    @State private var day = Date.now
    @State private var balances: [String: String] = [:]
    @State private var valuations: [String: String] = [:]
    @State private var confirmed = false
    @State private var results: [ClosingPoint] = []
    @State private var loading = false
    @State private var request: Task<Void, Never>?

    private var prior: PriorClosing {
        PriorClosing(date: PTAXHistory.key(for: day), balances: balances,
                     valuations: valuations, confirmed: confirmed)
    }

    var body: some View {
        VStack(alignment: .leading) {
            Text("Simulação de patrimônio").font(.title2.bold())
            Text("A base anterior é manual. O app não verifica quais fontes existiam na data inicial. Só o saldo final foi conferido com o razão.")
                .foregroundStyle(.secondary)
            if results.isEmpty {
                Form {
                    Section("Extratos anteriores") {
                        DatePicker("Data em São Paulo", selection: $day, displayedComponents: .date)
                            .environment(\.timeZone, CivilDate.saoPaulo.timeZone)
                            .environment(\.locale, Locale(identifier: "pt_BR"))
                        if prior.date >= current.date || prior.date < "1994-07-01" {
                            Text("Escolha uma data desde 01/07/1994 e anterior a \(CivilDate.display(current.date) ?? current.date).")
                        }
                        Text("Use vírgula e dois decimais. Informe dívidas com sinal negativo.")
                        ForEach(ledger.accounts) { account in
                            TextField("\(account.name) (\(account.currency))", text: field($balances, account.id))
                        }
                    }
                    if let holdings = ledger.holdings, !holdings.isEmpty {
                        Section("Posições na data anterior") {
                            ForEach(holdings) { holding in
                                if included.contains(holding.id) {
                                    Text("\(holding.name) já incluída no saldo da corretora.")
                                } else {
                                    TextField("\(holding.name) (\(currencies[holding.id] ?? ""))",
                                              text: field($valuations, holding.id))
                                }
                            }
                        }
                    }
                    Toggle("Conferi os extratos das duas datas. As contas, dívidas, moedas e posições incluídas nos saldos são as mesmas.", isOn: $confirmed)
                }
                .formStyle(.grouped)
                .disabled(loading)
                .onChange(of: day) { confirmed = false; balances = [:]; valuations = [:] }
                .onChange(of: balances) { confirmed = false }
                .onChange(of: valuations) { confirmed = false }
            } else {
                ClosingComparison(points: results)
            }
            HStack {
                Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if results.isEmpty {
                    Button(loading ? "Consultando PTAX…" : "Consultar PTAX e simular") {
                        loading = true
                        request = Task { await compare() }
                    }
                    .disabled(loading || prior.point(ledger: ledger, currencies: currencies, included: included, quote: nil) == nil)
                } else {
                    Button("Revisar e consultar novamente") { results = [] }
                }
            }
        }
        .padding()
        .frame(minWidth: 590, minHeight: 570)
        .onAppear {
            if let end = ISO8601DateFormatter().date(from: current.date + "T12:00:00Z"),
               let previous = CivilDate.saoPaulo.date(byAdding: .day, value: -1, to: end) { day = previous }
        }
        .onDisappear { request?.cancel() }
    }

    private func field(_ values: Binding<[String: String]>, _ id: String) -> Binding<String> {
        Binding(get: { values.wrappedValue[id] ?? "" }, set: { values.wrappedValue[id] = $0 })
    }

    @MainActor
    private func compare() async {
        defer { loading = false }
        let quote = try? await repository.historicalQuote(on: day)
        guard !Task.isCancelled, let previous = prior.point(ledger: ledger, currencies: currencies,
                                                            included: included, quote: quote) else { return }
        var end = current
        if current.rate == nil,
           let date = ISO8601DateFormatter().date(from: current.date + "T12:00:00Z"),
           let fetched = try? await repository.historicalQuote(on: date),
           LedgerProof.valid(fetched, on: current.date) {
            end = ClosingPoint(date: current.date, brl: current.brl, usd: current.usd, rate: fetched.rate.value)
        }
        guard !Task.isCancelled else { return }
        results = [previous, end]
    }
}
#endif
