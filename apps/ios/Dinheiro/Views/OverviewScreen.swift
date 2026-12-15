import SwiftUI

/// Visão geral do mês: cartões de patrimônio, saldo, receitas e despesas,
/// período do servidor e gráfico de fluxo mensal.
///
/// Cada parte (cartões e gráfico) carrega de forma independente: a falha do
/// gráfico preserva os cartões, e cada parte tem seu próprio "Tentar novamente".
struct OverviewScreen: View {
    let dashboard: @Sendable () async throws -> CurrencyDashboard
    let flow: @Sendable () async throws -> CurrencyFlow
    @Environment(\.displayFX) private var fx

    // Uma tentativa por ciclo para cada parte; .task(id:) reinicia no retry.
    @State private var cardsAttempt = 0
    @State private var chartAttempt = 0
    @State private var cardsPhase: CardsPhase = .loading
    @State private var chartPhase: ChartPhase = .loading

    private enum CardsPhase {
        case loading
        case loaded(CurrencyDashboard)
        case empty
        case failure(String)
    }

    private enum ChartPhase {
        case loading
        case loaded(CurrencyFlow)
        case empty
        case failure(String)
    }

    var body: some View {
        ScrollView {
            #if os(macOS)
            VStack(alignment: .leading, spacing: 23) {
                cardsSection
                chartSection
                if case .loaded(let dto) = cardsPhase {
                    Divider()
                    breakdown(dto)
                    Divider()
                    Text("Moeda de exibição · \(fx.code)   ·   " + (fx.rate.map {
                        "PTAX de referência · " + $0.formatted(.number.precision(.fractionLength(4...6)).locale(Locale(identifier: "pt_BR"))) + " BRL/USD"
                    } ?? "Sem cotação de referência"))
                    .font(.callout).foregroundStyle(.secondary)
                }
            }
            .tint(Color(hex: 0xAAA5FF))
            .frame(maxWidth: 1100, alignment: .leading)
            .padding(32)
            .frame(maxWidth: .infinity)
            #else
            VStack(alignment: .leading, spacing: 16) {
                cardsSection
                chartSection
            }
            .padding(16)
            #endif
        }
        #if os(macOS)
        .background(Color(hex: 0x191A24))
        #else
        .background(Color.bg)
        #endif
        .environment(\.colorScheme, .dark)
        .navigationTitle("Visão geral")
        .task(id: cardsAttempt) { await loadCards() }
        .task(id: chartAttempt) { await loadChart() }
        .refreshable {
            cardsAttempt += 1
            chartAttempt += 1
        }
    }

    // MARK: - Carregamento independente

    private func loadCards() async {
        if isCardsFailure || isCardsBlank { cardsPhase = .loading }
        do {
            try Task.checkCancellation()
            let dto = try await dashboard()
            try Task.checkCancellation()
            cardsPhase = .loaded(dto)
        } catch is CancellationError {
            // Ciclo cancelado (troca de tentativa/saída): manter estado.
        } catch {
            guard !Task.isCancelled else { return }
            cardsPhase = .failure("Não foi possível carregar o resumo do mês.")
        }
    }

    private func loadChart() async {
        if isChartFailure || isChartBlank { chartPhase = .loading }
        do {
            try Task.checkCancellation()
            let dto = try await flow()
            try Task.checkCancellation()
            chartPhase = dto.months.isEmpty ? .empty : .loaded(dto)
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            chartPhase = .failure("Não foi possível carregar o fluxo de caixa.")
        }
    }

    private var isCardsFailure: Bool {
        if case .failure = cardsPhase { return true } else { return false }
    }

    private var isCardsBlank: Bool {
        if case .empty = cardsPhase { return true } else { return false }
    }

    private var isChartFailure: Bool {
        if case .failure = chartPhase { return true } else { return false }
    }

    private var isChartBlank: Bool {
        if case .empty = chartPhase { return true } else { return false }
    }

    // MARK: - Cartões

    @ViewBuilder private var cardsSection: some View {
        switch cardsPhase {
        case .loading:
            LoadStateView(state: .loading)
                .frame(minHeight: 120)
        case .empty:
            LoadStateView(state: .empty("Nenhum resumo disponível para este mês."))
                .frame(minHeight: 120)
        case .failure(let message):
            LoadStateView(state: .failure(message, { cardsAttempt += 1 }))
                .frame(minHeight: 120)
        case .loaded(let dto):
            #if os(macOS)
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Saldo das contas").font(.system(size: 28, weight: .medium, design: .serif))
                    Spacer()
                    if let date = CivilDate.display(dto.today) {
                        Text("Mês até \(date)").foregroundStyle(.secondary)
                    }
                }
                if let total = dto.netWorth?.value(in: fx) {
                    Text(Money(total).formatted(fx.code))
                        .font(.system(size: 46, weight: .semibold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.45)
                } else {
                    Text("Subtotal indisponível").font(.title2)
                    Text("Confira as moedas de origem e a cotação.").foregroundStyle(.secondary)
                }
                if let pair = dto.netWorth {
                    DisclosureGroup("Contas ativas · Ver composição por moeda") {
                        LabeledContent("BRL", value: pair.BRL.formatted("BRL"))
                        LabeledContent("USD", value: pair.USD.formatted("USD"))
                    }.foregroundStyle(Color(hex: 0xB8B4FF))
                }
            }
            #else
            let income = dto.income?.value(in: fx)
            let expenses = dto.expenses?.value(in: fx)
            let balance = income.flatMap { i in expenses.map { i - $0 } }
            let wealth = dto.netWorth?.value(in: fx)
            VStack(alignment: .leading, spacing: 12) {
                if let date = CivilDate.display(dto.today) {
                    Text("Mês até \(date)").font(.caption).foregroundStyle(Color.muted)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 215), spacing: 12)], spacing: 12) {
                    metric("Patrimônio", wealth)
                    metric("Saldo do mês", balance)
                    metric("Receitas", income)
                    metric("Despesas", expenses)
                }
                if balance == nil || wealth == nil {
                    Text("Alguns totais dependem de moeda de origem e cotação disponíveis.")
                        .font(.footnote).foregroundStyle(Color.muted)
                }
            }
            #endif
        }
    }

    #if os(macOS)
    private func breakdown(_ dto: CurrencyDashboard) -> some View {
        let cash = OverviewCashSummary(income: dto.income?.value(in: fx),
                                       expenses: dto.expenses?.value(in: fx), currency: fx.code)
        let reserve = OverviewReserve(currency: fx.code).id(fx.code)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 24) {
                cash.frame(minWidth: 300)
                Divider()
                reserve.frame(minWidth: 300)
            }
            VStack(alignment: .leading, spacing: 24) {
                cash
                Divider()
                reserve
            }
        }
    }
    #else
    private func metric(_ title: String, _ amount: Decimal?) -> some View {
        MetricCard(title: title, value: amount.map { Money($0).formatted(fx.code) } ?? "Indisponível")
    }

    #endif

    // MARK: - Gráfico

    @ViewBuilder private var chartSection: some View {
        switch chartPhase {
        case .loading:
            LoadStateView(state: .loading)
                .frame(minHeight: 160)
        case .empty:
            LoadStateView(state: .empty("Nenhum mês disponível no fluxo de caixa."))
                .frame(minHeight: 160)
        case .failure(let message):
            // Falha do gráfico independente: os cartões acima permanecem intactos.
            LoadStateView(state: .failure(message, { chartAttempt += 1 }))
                .frame(minHeight: 160)
        case .loaded(let dto):
            if let points = dto.points(in: fx) {
                #if os(macOS)
                OverviewHistory(points: points, currency: fx.code)
                #else
                MonthlyCashFlowChart(points: points, currency: fx.code)
                #endif
            } else {
                Text("Fluxo indisponível. Confira a moeda de origem dos lançamentos e a cotação.")
                    .foregroundStyle(Color.muted)
            }
        }
    }
}

#if DEBUG
private actor ChartRetry {
    var first = true
    func fetch(_ data: String) throws -> CurrencyFlow {
        if first {
            first = false
            throw APIError.unavailable
        }
        return try JSONDecoder().decode(CurrencyFlow.self, from: Data(data.utf8))
    }
}

struct OverviewScreen_Previews: PreviewProvider {
    // Cargas sintéticas sem rede.
    private static func decodeDashboard(_ json: String) -> @Sendable () async throws -> CurrencyDashboard {
        let data = Data(json.utf8)
        return {
            guard let dto = try? JSONDecoder().decode(CurrencyDashboard.self, from: data) else {
                throw APIError.invalidResponse
            }
            return dto
        }
    }

    private static func decodeFlow(_ json: String) -> @Sendable () async throws -> CurrencyFlow {
        let data = Data(json.utf8)
        return {
            guard let dto = try? JSONDecoder().decode(CurrencyFlow.self, from: data) else {
                throw APIError.invalidResponse
            }
            return dto
        }
    }

    private static let dashboardJSON = """
    {"today":"2026-01-31","netWorth":{"BRL":"12500","USD":"20"},
     "expenses":{"BRL":"180","USD":"0"},"income":{"BRL":"950","USD":"0"}}
    """
    private static let flowJSON = """
    {"months":[{"month":"2026-01","income":{"BRL":"950","USD":"0"},"expenses":{"BRL":"180","USD":"0"}}]}
    """

    static var previews: some View {
        let retry = ChartRetry()
        Group {
            OverviewScreen(dashboard: decodeDashboard(dashboardJSON), flow: decodeFlow(flowJSON))
                .environment(\.displayFX, DisplayFX(code: "USD", rate: 5))
                .previewDisplayName("Convertido em USD")
            OverviewScreen(dashboard: decodeDashboard(dashboardJSON), flow: decodeFlow(flowJSON))
                .previewDisplayName("Sem câmbio")
            OverviewScreen(dashboard: decodeDashboard(dashboardJSON), flow: { throw APIError.unavailable })
                .previewDisplayName("Falha do gráfico")
            OverviewScreen(dashboard: { throw APIError.invalidResponse }, flow: decodeFlow(flowJSON))
                .previewDisplayName("Falha dos cartões")
            OverviewScreen(dashboard: decodeDashboard(dashboardJSON), flow: { try await retry.fetch(flowJSON) })
                .previewDisplayName("Recuperação após tentativa")
        }
        .background(Color.bg)
    }
}
#endif
