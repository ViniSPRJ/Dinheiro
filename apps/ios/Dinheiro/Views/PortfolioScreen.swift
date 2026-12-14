import SwiftUI

/// Carteira e revisão diária. São dois carregamentos independentes, com retry próprio.
/// Falha na revisão não afeta o capital investido. Não há ação de execução financeira.
struct PortfolioScreen: View {
    /// A moeda da conta atual não comprova a moeda de aquisição.
    typealias LoadPortfolio = @Sendable () async throws -> PortfolioDTO
    typealias LoadReview = @Sendable () async throws -> ReviewDTO

    @Environment(\.displayFX) private var fx
    let load: LoadPortfolio
    let review: LoadReview
    let details: InvestmentDetails?

    @State private var portfolio: FetchState<PortfolioDTO> = .loading
    @State private var reviewState: FetchState<ReviewDTO> = .loading
    @State private var portfolioAttempt = 0
    @State private var reviewAttempt = 0

    init(load: @escaping LoadPortfolio, review: @escaping LoadReview, details: InvestmentDetails? = nil) {
        self.details = details
        self.load = load
        self.review = review
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                capitalSection
                reviewSection
                details
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Color.bg)
        .foregroundStyle(Color.text)
        .task(id: portfolioAttempt) {
            await loadPortfolio()
        }
        .task(id: reviewAttempt) {
            await loadReview()
        }
    }

    // MARK: - Capital investido

    @ViewBuilder private var capitalSection: some View {
        switch portfolio {
        case .loading:
            LoadStateView(state: .loading)
                .frame(minHeight: 160)
        case .failed(let message):
            LoadStateView(state: .failure(message, { portfolioAttempt += 1 }))
                .frame(minHeight: 160)
        case .ready(let data):
            capitalContent(data)
        }
    }

    private func capitalContent(_ data: PortfolioDTO) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Capital investido")
                .font(.headline)
            Text("Custo de aquisição informado por posição.")
                .font(.footnote)
                .foregroundStyle(Color.muted)
            if data.investments.isEmpty {
                Text("Nenhuma posição registrada.")
            } else if let total = data.cost(in: fx) {
                Text(Money(total).formatted(fx.code)).font(.title2.bold()).monospacedDigit()
            } else {
                Text("Total indisponível. Falta moeda de aquisição ou cotação.")
            }
            ForEach(data.investments) { position in
                positionRow(position)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func positionRow(_ position: PortfolioDTO.Position) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(position.name)
                    .font(.body.weight(.semibold))
                if let ticker = position.ticker {
                    Text(ticker)
                        .font(.footnote)
                        .foregroundStyle(Color.muted)
                }
            }
            Spacer(minLength: 8)
            Group {
                if let code = position.acquisitionCurrency, ["BRL", "USD"].contains(code) {
                    Text(fx.formatted(position.totalInvested.value, from: code))
                } else {
                    Text(position.totalInvested.value.formatted(.number.locale(Locale(identifier: "pt_BR")).precision(.fractionLength(2))) + " · Moeda não informada")
                }
            }
            .font(.body.monospacedDigit())
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Avaliação diária

    @ViewBuilder private var reviewSection: some View {
        switch reviewState {
        case .loading:
            reviewCard {
                LoadStateView(state: .loading)
                    .frame(minHeight: 120)
            }
        case .failed(let message):
            reviewCard {
                LoadStateView(state: .failure(message, { reviewAttempt += 1 }))
                    .frame(minHeight: 120)
            }
        case .ready(let dto):
            reviewCardFor(dto.state)
        }
    }

    /// Revisão desativada não mostra bloco nenhum.
    @ViewBuilder private func reviewCardFor(_ state: ReviewDTO.State) -> some View {
        if case .disabled = state {
            EmptyView()
        } else {
            reviewCard {
                reviewBody(state)
            }
        }
    }

    private func reviewCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Avaliação diária")
                .font(.headline)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private func reviewBody(_ state: ReviewDTO.State) -> some View {
        switch state {
        case .disabled:
            EmptyView()
        case .noRun:
            note("Nenhuma revisão registrada ainda.")
        case .pending, .running:
            note("Revisão em andamento.")
        case .failed:
            note("A última revisão não pôde ser concluída.")
        case .unavailable:
            note("Revisão indisponível no momento.")
        case .complete(let asOf, let currency, let total):
            note(cutoffText(asOf))
            Text("Total analisado: \(fx.formatted(total.value, from: currency))")
        case .incomplete(let asOf, let currency, let subtotal, let missing):
            note(cutoffText(asOf))
            Text("Revisão incompleta: subtotal conhecido de \(fx.formatted(subtotal.value, from: currency)). \(missingText(missing)) sem marcação válida. Este valor não é o total.")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Color.muted)
    }

    /// Corte em horário de São Paulo, formato dd/MM/yyyy HH:mm.
    private func cutoffText(_ date: Date) -> String {
        guard let zone = TimeZone(identifier: "America/Sao_Paulo") else {
            return "Corte indisponível"
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(
            format: "Corte: %02d/%02d/%04d %02d:%02d (São Paulo)",
            parts.day ?? 0, parts.month ?? 0, parts.year ?? 0, parts.hour ?? 0, parts.minute ?? 0
        )
    }

    private func missingText(_ count: Int) -> String {
        count == 1 ? "1 posição" : "\(count) posições"
    }

    // MARK: - Carregamento

    private func loadPortfolio() async {
        portfolio = .loading
        do {
            let dto = try await load()
            try Task.checkCancellation()
            portfolio = .ready(dto)
        } catch is CancellationError {
            return
        } catch {
            if Task.isCancelled { return }
            portfolio = .failed("Não foi possível carregar a carteira.")
        }
    }

    private func loadReview() async {
        reviewState = .loading
        do {
            let dto = try await review()
            try Task.checkCancellation()
            reviewState = .ready(dto)
        } catch is CancellationError {
            return
        } catch {
            if Task.isCancelled { return }
            reviewState = .failed("Não foi possível carregar a avaliação diária.")
        }
    }
}

// MARK: - Apoio

private enum FetchState<Value> {
    case loading
    case ready(Value)
    case failed(String)
}

#if DEBUG
private struct PreviewFailure: Error {}

/// Dados sintéticos para prévias. Nenhuma chamada de rede.
private enum PortfolioSamples {
    static let portfolioJSON = #"{"investments":[{"id":"p1","name":"Fundo sintético","ticker":null,"accountId":"a1","totalInvested":"1000.00"},{"id":"p2","name":"Ação sintética","ticker":"XYZW3","accountId":"a2","totalInvested":"250.50"}],"totalInvested":"1250.50"}"#

    static let partialJSON = #"{"enabled":true,"result":{"state":"complete","report":{"asOf":"2026-01-02T12:00:00.000Z","valuation":{"status":"incomplete","currency":"BRL","knownSubtotal":"120.00","missingCount":2}}}}"#

    static let completeJSON = #"{"enabled":true,"result":{"state":"complete","report":{"asOf":"2026-01-02T12:00:00.000Z","valuation":{"status":"complete","currency":"BRL","total":"1250.50","maxWeight":"60.00","allocation":[]}}}}"#

    static let disabledJSON = #"{"enabled":false,"result":null}"#

    static func portfolio() throws -> PortfolioDTO {
        try JSONDecoder().decode(PortfolioDTO.self, from: Data(portfolioJSON.utf8))
    }

    static func review(_ json: String) throws -> ReviewDTO {
        try JSONDecoder().decode(ReviewDTO.self, from: Data(json.utf8))
    }

    /// Falha na primeira tentativa e sucesso na seguinte.
    static let flaky = FlakyReview()
}

private actor FlakyReview {
    private var calls = 0

    func next() throws -> ReviewDTO {
        calls += 1
        if calls == 1 { throw PreviewFailure() }
        return try PortfolioSamples.review(PortfolioSamples.partialJSON)
    }
}

struct PortfolioScreen_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            // Revisão parcial com duas faltantes.
            PortfolioScreen(
                load: { try PortfolioSamples.portfolio() },
                review: { try PortfolioSamples.review(PortfolioSamples.partialJSON) }
            )
            // Falha na revisão e recuperação na nova tentativa. A carteira continua visível.
            PortfolioScreen(
                load: { try PortfolioSamples.portfolio() },
                review: { try await PortfolioSamples.flaky.next() }
            )
            // Revisão desligada: o bloco não aparece.
            PortfolioScreen(
                load: { try PortfolioSamples.portfolio() },
                review: { try PortfolioSamples.review(PortfolioSamples.disabledJSON) }
            )
            // Avaliação completa com custo em moeda desconhecida.
            PortfolioScreen(
                load: { try PortfolioSamples.portfolio() },
                review: { try PortfolioSamples.review(PortfolioSamples.completeJSON) }
            )
        }
        .previewLayout(.fixed(width: 640, height: 560))
    }
}
#endif
