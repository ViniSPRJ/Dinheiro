import SwiftUI

/// As três consultas são independentes. A API atual não informa a moeda
/// dos agregados. Não aplicar a PTAX nem usar a preferência como origem.
struct InvestmentDetails: View {
    let dividends: @Sendable () async throws -> DividendDTO
    let benchmark: @Sendable () async throws -> BenchmarkDTO
    let tax: @Sendable () async throws -> TaxDTO

    var confirmedPayments: [String: String] = [:]

    var body: some View {
        InvestmentPanel(title: "Dividendos", failure: "Não foi possível carregar os dividendos.", load: dividends) { data in
            Text("Todos os períodos").font(.subheadline)
            if data.byInvestment.isEmpty {
                Text("Nenhum dividendo registrado.")
            } else {
                ForEach(data.byInvestment.indices, id: \.self) { i in
                    let asset = data.byInvestment[i]
                    Text(asset.ticker.map { "\($0) · \(asset.name)" } ?? asset.name)
                }
                if let totals = data.totalsByCurrency(confirmedPayments: confirmedPayments) {
                    ForEach(totals.keys.sorted(), id: \.self) { code in
                        if let amount = totals[code] {
                            LabeledContent("Recebido em \(code)", value: Money(amount).formatted(code))
                        }
                    }
                } else {
                    Text("Total indisponível. Não há confirmação da moeda de cada pagamento.")
                        .font(.footnote).foregroundStyle(Color.muted)
                }
            }
        }
        InvestmentPanel(title: "Índices", failure: "Não foi possível carregar os índices.", load: benchmark) { data in
            BenchmarkTile(benchmark: data)
        }
        InvestmentPanel(title: "Resumo fiscal", failure: "Não foi possível carregar o resumo fiscal.", load: tax) { data in
            Text("Todos os períodos").font(.subheadline)
            if data.monthly.isEmpty {
                Text("Nenhum mês com movimentação fiscal.")
            } else {
                ForEach(data.monthly.indices, id: \.self) { i in
                    let item = data.monthly[i]
                    let month = String(item.month.suffix(2)) + "/" + String(item.month.prefix(4))
                    Text("\(month) · \(item.assetClass)")
                }
                Text("Valores e isenção indisponíveis porque o resumo não identifica a moeda.")
                    .font(.footnote).foregroundStyle(Color.muted)
            }
        }
    }

}

private struct InvestmentPanel<Value: Sendable, Content: View>: View {
    let title: String
    let failure: String
    let load: @Sendable () async throws -> Value
    @ViewBuilder let content: (Value) -> Content
    @State private var attempt = 0
    @State private var result: Result<Value, Error>?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            switch result {
            case nil:
                LoadStateView(state: .loading)
            case .failure:
                LoadStateView(state: .failure(failure, { attempt += 1 }))
            case .success(let value):
                content(value)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
        .task(id: attempt) {
            result = nil
            do {
                let value = try await load()
                guard !Task.isCancelled else { return }
                result = .success(value)
            } catch {
                guard !Task.isCancelled else { return }
                result = .failure(error)
            }
        }
    }
}

#if DEBUG
#Preview("Dividendos e falha fiscal") {
    ScrollView {
        VStack {
            InvestmentDetails(
                dividends: {
                    let json = #"{"byInvestment":[{"investmentId":"a","name":"Ativo A","ticker":null,"totalReceived":12.5}]}"#
                    return try JSONDecoder().decode(DividendDTO.self, from: Data(json.utf8))
                },
                benchmark: { .unavailable },
                tax: { throw URLError(.notConnectedToInternet) }
            )
        }
    }
}
#endif
