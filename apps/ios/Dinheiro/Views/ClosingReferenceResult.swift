#if os(macOS)
import SwiftUI

/// Resultado da conferência entre sistema e planilha, por conta e por moeda.
/// Divergência em qualquer conta bloqueia a conferência, mesmo com líquido correto.
/// Não há ação de aceite de patrimônio nesta view.
struct ClosingReferenceResult: View {
    let report: ClosingReference

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            statusBanner

            VStack(alignment: .leading, spacing: 8) {
                Text("Contas")
                    .font(.headline)
                header
                if report.rows.isEmpty {
                    Text("Nenhuma conta para comparar.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(report.rows) { row in
                        comparisonLine(
                            row.name,
                            currency: row.currency,
                            actual: row.actual,
                            reference: row.reference,
                            delta: row.delta
                        )
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Totais por moeda")
                    .font(.headline)
                ForEach(report.totals.indices, id: \.self) { index in
                    let total = report.totals[index]
                    comparisonLine(
                        total.currency,
                        currency: total.currency,
                        actual: total.actual,
                        reference: total.reference,
                        delta: total.delta
                    )
                    Text(thresholdLabel(total))
                        .font(.callout)
                        .foregroundStyle(total.withinThreshold ? Color.secondary : Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: 580, alignment: .leading)
    }

    @ViewBuilder
    private var statusBanner: some View {
        if report.matches {
            Label("Sistema e planilha conferem em todas as contas.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Label("Conferência bloqueada", systemImage: "exclamationmark.octagon.fill")
                    .font(.headline)
                    .foregroundStyle(.red)
                Text(blockedMessage)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func thresholdLabel(_ total: ClosingReference.Total) -> String {
        if total.reference == 0 {
            return total.withinThreshold
                ? "\(total.currency) · Referência zero. O total confere ao centavo."
                : "\(total.currency) · Referência zero. O total precisa conferir ao centavo."
        }
        if total.delta == 0 { return "\(total.currency) · Diferença total de 0%." }
        return total.withinThreshold
            ? "\(total.currency) · Diferença abaixo de 0,5%. Ainda é preciso conciliá-la."
            : "\(total.currency) · Diferença de 0,5% ou mais em relação à planilha."
    }

    private var blockedMessage: String {
        let totalsMatch = report.totals.allSatisfy { $0.delta == 0 }
        if totalsMatch {
            return "Os totais coincidem. Confira as diferenças que se anulam entre contas."
        }
        return "Há diferença entre sistema e planilha. Resolva as contas divergentes antes de seguir."
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Conta")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Sistema")
                .frame(width: 120, alignment: .trailing)
            Text("Planilha")
                .frame(width: 120, alignment: .trailing)
            Text("Diferença")
                .frame(width: 120, alignment: .trailing)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func comparisonLine(
        _ name: String,
        currency: String,
        actual: Decimal,
        reference: Decimal,
        delta: Decimal
    ) -> some View {
        let actualText = Money(actual).formatted(currency)
        let referenceText = Money(reference).formatted(currency)
        let deltaText = deltaText(delta, currency: currency)

        return HStack(spacing: 12) {
            Text(name)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            cell(actualText)
            cell(referenceText)
            cell(deltaText, tint: delta == 0 ? .secondary : .red)
        }
        .font(.body)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(name). Sistema \(actualText). Planilha \(referenceText). Diferença \(deltaText)."
        )
    }

    private func cell(_ text: String, tint: Color = .primary) -> some View {
        Text(text)
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(tint)
            .frame(width: 120, alignment: .trailing)
    }

    private func deltaText(_ delta: Decimal, currency: String) -> String {
        if delta == 0 { return "Sem diferença" }
        let text = Money(delta).formatted(currency)
        return delta > 0 ? "+" + text : text
    }
}
#endif
