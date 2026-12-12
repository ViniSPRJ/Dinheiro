import SwiftUI

struct MetricCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    // No Mac as fontes semânticas não acompanham o tamanho de acessibilidade do SwiftUI.
    private var valueFont: Font {
        #if os(macOS)
        if typeSize.isAccessibilitySize { return .system(size: 32) }
        #endif
        return .title2
    }

    var title: String
    var value: String
    var subtitle: String? = nil
    enum Trend { case up, down, neutral }
    var trend: Trend = .neutral

    var trendColor: Color {
        switch trend {
        case .up: return .success
        case .down: return .danger
        case .neutral: return .muted
        }
    }

    /// Texto anunciado pelo VoiceOver: valores negativos são verbalizados
    /// como "negativo" em vez de apenas o sinal, em pt-BR.
    var accessibilityValueText: String {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        if trimmed.contains("-") || trimmed.contains("−") || trimmed.hasPrefix("(") {
            return "\(trimmed), negativo"
        }
        return trimmed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundColor(.muted)
            Text(value)
                .monospacedDigit()
                .font(valueFont)
                .fontWeight(.semibold)
                .foregroundColor(.text)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            if let subtitle = subtitle {
                Text(subtitle).font(.footnote).foregroundColor(trendColor)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface)
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.1), radius: 4, x: 0, y: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([accessibilityValueText, subtitle].compactMap { $0 }.joined(separator: ", "))
    }
}

#if DEBUG
struct MetricCard_Previews: PreviewProvider {
    static var previews: some View {
        VStack(spacing: 12) {
            MetricCard(title: "Saldo", value: "-R$ 1.234,56", subtitle: "Em queda", trend: .down)
            MetricCard(title: "Receita", value: "R$ 9.876,54", subtitle: "Em alta", trend: .up)
        }
        .padding(16)
        .background(Color.bg)
        .dynamicTypeSize(.accessibility2)
    }
}
#endif
