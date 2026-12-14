#if os(macOS)
import SwiftUI

/// Trajetória da reserva em hipóteses, para uma `Section` de `Form` agrupado com 580 pt.
/// Alterna o gráfico existente e uma tabela acessível. Não mostra alertas nem probabilidade.
struct ReservePathView: View {
    let plan: GoalSimulation
    let result: GoalSimulation.Result

    @State private var showsTable = false

    var body: some View {
        Section("Reserva ao longo do tempo") {
            if plan.currency == result.currency {
                content(currency: result.currency)
            } else {
                Text("Moeda indisponível. Valores não exibidos.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func content(currency: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Visualização", selection: $showsTable) {
                Text("Gráfico").tag(false)
                Text("Tabela").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if showsTable {
                pathTable(currency: currency)
            } else {
                GoalPathChart(points: result.points, target: plan.target, currency: currency)
            }

            Text("Aportes hipotéticos, sem probabilidade atribuída.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 580, alignment: .leading)
    }

    private func pathTable(currency: String) -> some View {
        let hasRange = result.points.contains { $0.low != nil || $0.high != nil }
        return ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 4) {
                headerRow(hasRange: hasRange)
                Divider()
                ForEach(result.points) { point in
                    pointRow(point, currency: currency, hasRange: hasRange)
                }
            }
        }
        .frame(height: 260)
        .font(.caption)
        .monospacedDigit()
    }

    private func headerRow(hasRange: Bool) -> some View {
        HStack(spacing: 12) {
            Text("Data")
                .frame(width: 80, alignment: .leading)
            Text("Base")
                .frame(maxWidth: .infinity, alignment: .trailing)
            if hasRange {
                Text("Limite inferior")
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Text("Limite superior")
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .bold()
    }

    private func pointRow(_ point: GoalPathPoint, currency: String, hasRange: Bool) -> some View {
        HStack(spacing: 12) {
            Text(shortDate(point.date))
                .frame(width: 80, alignment: .leading)
            Text(money(point.base, currency))
                .frame(maxWidth: .infinity, alignment: .trailing)
            if hasRange {
                Text(point.low.map { money($0, currency) } ?? "—")
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Text(point.high.map { money($0, currency) } ?? "—")
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(rowLabel(point, currency: currency, hasRange: hasRange))
    }

    private func rowLabel(_ point: GoalPathPoint, currency: String, hasRange: Bool) -> String {
        var text = "\(shortDate(point.date)): base \(money(point.base, currency))"
        if hasRange {
            let low = point.low.map { money($0, currency) } ?? "não informado"
            let high = point.high.map { money($0, currency) } ?? "não informado"
            text += ", limite inferior \(low), limite superior \(high)"
        }
        return text
    }

    private func money(_ value: Decimal, _ currency: String) -> String {
        Money(value).formatted(currency)
    }

    /// Converte `yyyy-MM-dd` (com ou sem horário) em `dd/MM/yyyy`.
    private func shortDate(_ raw: String) -> String {
        let parts = raw.prefix(10).split(separator: "-")
        guard parts.count == 3 else { return raw }
        return "\(parts[2])/\(parts[1])/\(parts[0])"
    }
}
#endif
