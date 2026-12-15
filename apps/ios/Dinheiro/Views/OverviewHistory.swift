#if os(macOS)
import SwiftUI
import Charts

struct OverviewHistory: View {
    let points: [CashFlowDTO.Point]
    let currency: String
    @State private var months = 6
    private let violet = Color(hex: 0xAAA5FF)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Saldo mensal").font(.headline)
                Spacer()
                Picker("Período", selection: $months) {
                    Text("3 meses").tag(3)
                    Text("6 meses").tag(6)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 158)
            }
            if let samples = OverviewTrend.series(points, months: months), let end = samples.last {
                if samples.allSatisfy({ $0.balance == 0 }) {
                    Text("Saldo zero nos meses informados.")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 92)
                } else {
                    plot(samples, end: end.ordinal)
                }
                DisclosureGroup("Receitas e despesas por mês") {
                    ForEach(points.suffix(samples.count)) { point in
                        HStack {
                            Text(point.month)
                            Spacer()
                            Text("Receitas \(point.income.formatted(currency))")
                            Text("Despesas \(point.expenses.formatted(currency))")
                            Text("Saldo \(Money(point.income.value - point.expenses.value).formatted(currency))")
                        }.monospacedDigit().accessibilityElement(children: .combine)
                    }
                }.foregroundStyle(.secondary)
            } else {
                Text("Histórico indisponível")
            }
        }
    }

    private func plot(_ samples: [OverviewTrend.Sample], end: Int) -> some View {
        Chart {
            ForEach(Array(samples.enumerated()), id: \.element.month) { index, item in
                let x = item.ordinal - end
                let y = NSDecimalNumber(decimal: item.balance).doubleValue
                // Meses ausentes interrompem a linha e a área.
                let segment = String(x - index)
                AreaMark(x: .value("Mês", x), y: .value("Saldo", y),
                         series: .value("Trecho", segment), stacking: .unstacked)
                    .foregroundStyle(LinearGradient(colors: [violet.opacity(0.23), violet.opacity(0.01)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Mês", x), y: .value("Saldo", y), series: .value("Trecho", segment))
                    .foregroundStyle(violet).lineStyle(StrokeStyle(lineWidth: 2.5))
                PointMark(x: .value("Mês", x), y: .value("Saldo", y))
                    .foregroundStyle(violet).symbolSize(x == 0 ? 60 : 24)
                    .accessibilityLabel(item.month).accessibilityValue(Money(item.balance).formatted(currency))
            }
        }
        .chartXScale(domain: (1 - months)...0, range: .plotDimension(padding: 28))
        .chartXAxis {
            AxisMarks(values: samples.map { $0.ordinal - end }) { value in
                if let x = value.as(Int.self), let sample = samples.first(where: { $0.ordinal == end + x }) {
                    AxisValueLabel(centered: false, anchor: .top, collisionResolution: .disabled) { Text(String(sample.month.suffix(2)) + "/" + sample.month.prefix(4)) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(dash: [3, 4]))
                AxisValueLabel()
            }
        }
        .environment(\.locale, Locale(identifier: "pt_BR"))
        .frame(height: 184)
    }
}
#endif
