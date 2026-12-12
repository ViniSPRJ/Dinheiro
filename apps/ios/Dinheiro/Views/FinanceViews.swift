import SwiftUI

private struct Remote<Value, Content: View>: View {
    let load: () async throws -> Value
    @ViewBuilder let content: (Value) -> Content
    @State private var value: Value?
    @State private var failure: String?
    @State private var refresh = UUID()

    var body: some View {
        VStack(spacing: 0) {
            if let failure {
                Text(failure).foregroundStyle(Color.danger).padding()
                Button("Tentar novamente") { refresh = UUID() }
            }
            if let value { content(value) }
            else if failure == nil { ProgressView("Carregando…") }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.bg)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button { refresh = UUID() } label: { Label("Atualizar", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("r", modifiers: .command)
            }
        }
        .task(id: refresh) {
            failure = nil
            do {
                let result = try await load()
                try Task.checkCancellation()
                value = result
            } catch {
                if !Task.isCancelled { failure = (error as? APIError ?? .unavailable).localizedDescription }
            }
        }
    }
}

struct Overview: View {
    let api: API

    private func fetch() async throws -> (Dashboard.Summary, CashFlow) {
        async let dashboard: Dashboard = api.get("analytics/dashboard")
        async let flow: CashFlow = api.get("analytics/cash-flow")
        return try await (dashboard.summary, flow)
    }

    var body: some View {
        Remote(load: fetch) { result in
            let summary = result.0
            ScrollView {
                VStack(spacing: 18) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 14)], spacing: 14) {
                        MetricCard(title: "Patrimônio líquido", value: summary.netWorth.formatted())
                        MetricCard(title: "Saldo do mês", value: summary.balance.formatted())
                        MetricCard(title: "Receitas do mês", value: summary.income.formatted())
                        MetricCard(title: "Despesas do mês", value: summary.expenses.formatted())
                    }
                    CashFlowChartView(data: Array(result.1.cashFlow.suffix(6)))
                }
                .padding()
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct AccountList: View {
    let api: API

    var body: some View {
        Remote(load: { try await api.get("accounts") as Accounts }) { data in
            List(data.accounts) { account in
                LabeledContent {
                    Text(account.currentBalance.formatted(account.currency)).monospacedDigit()
                } label: {
                    Text(account.name)
                    if let institution = account.institution { Text(institution).font(.caption) }
                }
            }
            .overlay { if data.accounts.isEmpty { Text("Nenhuma conta cadastrada.") } }
        }
    }
}

struct TransactionList: View {
    let api: API
    @State private var page = 1

    var body: some View {
        Remote(load: { try await api.get("transactions", page: page) as Transactions }) { data in
            List(data.transactions) { entry in
                LabeledContent {
                    Text(entry.amount.formatted()).monospacedDigit()
                        .foregroundStyle(entry.type == "EXPENSE" ? Color.danger : entry.type == "INCOME" ? Color.success : Color.text)
                } label: {
                    Text(entry.description)
                    let type = entry.type == "EXPENSE" ? "Despesa" : entry.type == "INCOME" ? "Receita" : "Transferência"
                    Text("\(entry.day) · \(type)").font(.caption)
                }
            }
            .overlay { if data.transactions.isEmpty { Text("Nenhuma transação.") } }
            if data.pagination.totalPages > 1 || page > 1 {
                HStack {
                    Button("Anterior") { page -= 1 }.disabled(page <= 1)
                    Text("\(page) de \(data.pagination.totalPages)").monospacedDigit()
                    Button("Próxima") { page += 1 }.disabled(page >= data.pagination.totalPages)
                }.padding()
            }
        }
        .id(page)
    }
}

struct Investments: View {
    let api: API

    private func fetch() async throws -> (Portfolio, Review?) {
        async let review: Review? = try? api.get("advisor/daily-review")
        async let portfolio: Portfolio = api.get("investments")
        return try await (portfolio, review)
    }

    var body: some View {
        Remote(load: fetch) { result in
            List {
                MetricCard(title: "Total investido", value: result.0.totalInvested.formatted())
                if let review = result.1 {
                    if review.enabled {
                        Section("Revisão diária") { Text(review.summary) }
                    }
                } else {
                    Text("Revisão diária indisponível.").foregroundStyle(.secondary)
                }
                Section("Valor investido por ativo") {
                    if result.0.investments.isEmpty { Text("Nenhum investimento cadastrado.") }
                    ForEach(result.0.investments) { position in
                        LabeledContent(position.ticker ?? position.name, value: position.totalInvested.formatted())
                    }
                }
            }
        }
    }
}
