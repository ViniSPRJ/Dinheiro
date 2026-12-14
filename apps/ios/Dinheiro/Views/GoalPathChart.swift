#if os(macOS)
import Charts
import SwiftUI

/// Gráfico da trajetória até a meta: linha base, faixa de hipóteses e linha da meta.
/// Não apresenta probabilidade. Os pontos e o modelo `GoalPathPoint` vêm de fora.
struct GoalPathChart: View {
    let points: [GoalPathPoint]
    let target: Decimal
    let currency: String

    private var hasRange: Bool { points.first?.low != nil && points.first?.high != nil }
    private var seriesDomain: [String] { hasRange ? ["Base", "Faixa de hipóteses", "Meta"] : ["Base", "Meta"] }

    var body: some View {
        if points.isEmpty {
            ContentUnavailableView(
                "Sem projeção",
                systemImage: "chart.line.uptrend.xyaxis",
                description: Text("Não há pontos para comparar com a meta.")
            )
            .frame(height: 205)
        } else {
            chart
                .frame(height: 205)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Gráfico de projeção até a meta de \(money(target))")
                .accessibilityValue(summary)
        }
    }

    private var chart: some View {
        Chart {
            ForEach(points.indices, id: \.self) { i in
                if let low = points[i].low, let high = points[i].high {
                    AreaMark(
                        x: .value("Índice", points[i].index),
                        yStart: .value("Faixa inferior", double(low)),
                        yEnd: .value("Faixa superior", double(high))
                    )
                    .foregroundStyle(by: .value("Série", seriesDomain[1]))
                }
            }

            ForEach(points.indices, id: \.self) { i in
                LineMark(
                    x: .value("Índice", points[i].index),
                    y: .value("Base", double(points[i].base))
                )
                .foregroundStyle(by: .value("Série", seriesDomain[0]))
            }

            RuleMark(y: .value("Meta", double(target)))
                .foregroundStyle(by: .value("Série", "Meta"))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .chartForegroundStyleScale(
            domain: seriesDomain,
            range: hasRange ? [Color.indigo, Color.indigo.opacity(0.25), Color.secondary] : [Color.indigo, Color.secondary]
        )
        .chartLegend(position: .bottom, alignment: .leading)
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(money(Decimal(v)))
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let i = value.as(Int.self), let date = points.first(where: { $0.index == i })?.date {
                        Text(shortDate(date))
                    }
                }
            }
        }
    }

    private var summary: String {
        var text = hasRange ? "Linha base, faixa de hipóteses e linha da meta." : "Linha base e meta."
        guard let last = points.max(by: { $0.index < $1.index }) else { return text }
        text += " Base em \(shortDate(last.date)): \(money(last.base))."
        if let low = last.low, let high = last.high {
            text += " Faixa de \(money(low)) a \(money(high))."
        }
        return text
    }

    private func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }

    private func money(_ value: Decimal) -> String {
        value.formatted(.currency(code: currency).locale(Locale(identifier: "pt_BR")))
    }

    /// Converte `yyyy-MM-dd` (com ou sem horário) em `dd/MM`.
    private func shortDate(_ raw: String) -> String {
        let parts = raw.prefix(10).split(separator: "-")
        guard parts.count == 3 else { return raw }
        return "\(parts[2])/\(parts[1])"
    }
}
#endif
