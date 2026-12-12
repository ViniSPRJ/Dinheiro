import SwiftUI

/// Visão geral do mês: cartões de patrimônio, saldo, receitas e despesas,
/// período do servidor e gráfico de fluxo mensal.
///
/// Cada parte (cartões e gráfico) carrega de forma independente: a falha do
/// gráfico preserva os cartões, e cada parte tem seu próprio "Tentar novamente".
/// Os agregados vêm sem moeda do servidor (`currency == nil`): nesse caso o
/// total fica oculto com mensagem explicativa, sem expor somas.
struct OverviewScreen: View {
    let dashboard: @Sendable () async throws -> DashboardDTO
    let flow: @Sendable () async throws -> CashFlowDTO
    let currency: String?

    // Uma tentativa por ciclo para cada parte; .task(id:) reinicia no retry.
    @State private var cardsAttempt = 0
    @State private var chartAttempt = 0
    @State private var cardsPhase: CardsPhase = .loading
    @State private var chartPhase: ChartPhase = .loading

    private enum CardsPhase {
        case loading
        case loaded(DashboardDTO)
        case empty
        case failure(String)
    }

    private enum ChartPhase {
        case loading
        case loaded(CashFlowDTO)
        case empty
        case failure(String)
    }

    private static let periodFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "pt_BR")
        formatter.timeZone = TimeZone(identifier: "America/Sao_Paulo")
        formatter.dateFormat = "dd/MM/yyyy"
        return formatter
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                cardsSection
                chartSection
            }
            .padding(16)
        }
        .background(Color.bg)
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
            chartPhase = dto.cashFlow.isEmpty ? .empty : .loaded(dto)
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
            VStack(alignment: .leading, spacing: 12) {
                Text("Período: \(Self.rangeText(dto.period))")
                    .font(.caption)
                    .foregroundColor(.muted)
                if let code = currency, code.wholeMatch(of: /[A-Z]{3}/) != nil {
                    summaryCards(dto.summary, code: code)
                } else {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Total indisponível").font(.footnote).fontWeight(.semibold)
                            Text("O servidor não informa a moeda do resumo. Consulte os saldos separados por moeda em Contas.")
                                .font(.caption)
                                .foregroundColor(.muted)
                        }
                    } icon: {
                        Image(systemName: "questionmark.circle")
                    }
                    .foregroundColor(.warning)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private static func rangeText(_ period: DashboardDTO.Period) -> String {
        guard let start = try? Date.ISO8601FormatStyle(includingFractionalSeconds: period.start.contains(".")).parse(period.start),
              let end = try? Date.ISO8601FormatStyle(includingFractionalSeconds: period.end.contains(".")).parse(period.end) else {
            return "\(String(period.start.prefix(10))) a \(String(period.end.prefix(10)))"
        }
        return "\(periodFormatter.string(from: start)) a \(periodFormatter.string(from: end))"
    }

    private func summaryCards(_ summary: DashboardDTO.Summary, code: String) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 215), spacing: 12)], spacing: 12) {
            MetricCard(title: "Patrimônio", value: summary.netWorth.formatted(code))
            MetricCard(title: "Saldo do mês", value: summary.balance.formatted(code))
            MetricCard(title: "Receitas", value: summary.income.formatted(code))
            MetricCard(title: "Despesas", value: summary.expenses.formatted(code))
        }
    }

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
            MonthlyCashFlowChart(points: dto.cashFlow, currency: currency)
        }
    }
}

#if DEBUG
private actor ChartRetry {
    var first = true
    func fetch(_ data: String) throws -> CashFlowDTO {
        if first {
            first = false
            throw APIError.unavailable
        }
        return try JSONDecoder().decode(CashFlowDTO.self, from: Data(data.utf8))
    }
}

struct OverviewScreen_Previews: PreviewProvider {
    // Cargas sintéticas sem rede.
    private static func decodeDashboard(_ json: String) -> @Sendable () async throws -> DashboardDTO {
        let data = Data(json.utf8)
        return {
            guard let dto = try? JSONDecoder().decode(DashboardDTO.self, from: data) else {
                throw APIError.invalidResponse
            }
            return dto
        }
    }

    private static func decodeFlow(_ json: String) -> @Sendable () async throws -> CashFlowDTO {
        let data = Data(json.utf8)
        return {
            guard let dto = try? JSONDecoder().decode(CashFlowDTO.self, from: data) else {
                throw APIError.invalidResponse
            }
            return dto
        }
    }

    private static let dashboardJSON = """
    {"summary":{"netWorth":12500,"balance":430,"expenses":180,"income":950},
     "period":{"start":"2026-01-01T00:00:00.000Z","end":"2026-01-31T23:59:59.000Z"}}
    """

    private static let flowJSON = """
    {"cashFlow":[{"month":"2025-11","income":900,"expenses":300},
                 {"month":"2025-12","income":1000,"expenses":320},
                 {"month":"2026-01","income":950,"expenses":180}]}
    """

    static var previews: some View {
        let retry = ChartRetry()
        let sample = flowJSON
        Group {
            // Sucesso com moeda verificada: cartões completos (inclui patrimônio).
            OverviewScreen(dashboard: decodeDashboard(dashboardJSON),
                           flow: decodeFlow(flowJSON), currency: "BRL")
                .previewDisplayName("Completo — moeda BRL")

            // Moeda agregada ambígua: valores ocultos com motivo.
            OverviewScreen(dashboard: decodeDashboard(dashboardJSON),
                           flow: decodeFlow(flowJSON), currency: nil)
                .previewDisplayName("Moeda não informada — total oculto")

            // Zero difere de indisponível: saldo zerado aparece como número.
            OverviewScreen(
                dashboard: decodeDashboard(
                    """
                    {"summary":{"netWorth":0,"balance":0,"expenses":0,"income":0},
                     "period":{"start":"2026-02-01T00:00:00.000Z","end":"2026-02-28T23:59:59.000Z"}}
                    """
                ),
                flow: decodeFlow(
                    """
                    {"cashFlow":[{"month":"2026-02","income":0,"expenses":0}]}
                    """
                ),
                currency: "BRL"
            )
            .previewDisplayName("Valores zero")

            // Falha parcial: gráfico falha, cartões preservados.
            OverviewScreen(
                dashboard: decodeDashboard(dashboardJSON),
                flow: { throw APIError.unavailable },
                currency: "BRL"
            )
            .previewDisplayName("Falha do gráfico — cartões preservados")

            // Falha dos cartões: gráfico independente segue carregado.
            OverviewScreen(
                dashboard: { throw APIError.invalidResponse },
                flow: decodeFlow(flowJSON),
                currency: "BRL"
            )
            .previewDisplayName("Falha dos cartões — gráfico preservado")

            OverviewScreen(dashboard: decodeDashboard(dashboardJSON),
                           flow: { try await retry.fetch(sample) }, currency: "BRL")
                .previewDisplayName("Recuperação após tentativa")
        }
        .background(Color.bg)
    }
}
#endif
