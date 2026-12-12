import SwiftUI
import Charts

/// Conversão para Double apenas na geometria das barras.
struct MonthlyCashFlowChart: View {
    let points: [CashFlowDTO.Point]
    let currency: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Fluxo de caixa").font(.headline)
            if points.isEmpty {
                Text("Nenhum mês disponível no período.")
            } else if let currency, currency.wholeMatch(of: /[A-Z]{3}/) != nil {
                Chart(points) { point in
                    BarMark(x: .value("Mês", point.month),
                            y: .value("Valor", NSDecimalNumber(decimal: point.income.value).doubleValue))
                        .foregroundStyle(Color.success)
                        .position(by: .value("Tipo", "Receitas"))
                    BarMark(x: .value("Mês", point.month),
                            y: .value("Valor", NSDecimalNumber(decimal: point.expenses.value).doubleValue))
                        .foregroundStyle(Color.danger)
                        .position(by: .value("Tipo", "Despesas"))
                }
                .frame(height: 200)
                .accessibilityHidden(true)
                HStack(spacing: 16) {
                    Label("Receitas", systemImage: "square.fill").foregroundStyle(Color.success)
                    Label("Despesas", systemImage: "square.fill").foregroundStyle(Color.danger)
                }
                .font(.caption)
                ForEach(points) { point in
                    let month = String(point.month.suffix(2)) + "/" + String(point.month.prefix(4))
                    Text("\(month) · Receitas \(point.income.formatted(currency)) · Despesas \(point.expenses.formatted(currency))")
                        .monospacedDigit().fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Moeda não informada. O gráfico fica indisponível até a confirmação da moeda.")
                    .foregroundStyle(Color.muted)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
        .environment(\.colorScheme, .dark)
    }

    #if DEBUG
    static func syntheticPoints(_ json: String) -> [CashFlowDTO.Point] {
        (try? JSONDecoder().decode(CashFlowDTO.self, from: Data(json.utf8)))?.cashFlow ?? []
    }
    #endif
}

#if DEBUG
struct MonthlyCashFlowChart_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            MonthlyCashFlowChart(
                points: MonthlyCashFlowChart.syntheticPoints(
                    """
                    {"cashFlow":[{"month":"2025-12","income":100,"expenses":40},{"month":"2026-01","income":220,"expenses":95}]}
                    """
                ),
                currency: "BRL"
            )
            .padding()
            .background(Color.bg)
            .previewDisplayName("Barras agrupadas — dez/jan")

            MonthlyCashFlowChart(points: [], currency: "BRL")
                .padding()
                .background(Color.bg)
                .previewDisplayName("Estado vazio")

            MonthlyCashFlowChart(
                points: MonthlyCashFlowChart.syntheticPoints(
                    """
                    {"cashFlow":[{"month":"2026-01","income":100,"expenses":40}]}
                    """
                ),
                currency: nil
            )
            .padding()
            .background(Color.bg)
            .previewDisplayName("Moeda não informada")
        }
    }
}
#endif
