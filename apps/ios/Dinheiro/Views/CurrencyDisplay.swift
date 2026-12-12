import SwiftUI

private struct FXKey: EnvironmentKey {
    static let defaultValue = DisplayFX(code: "BRL", rate: nil)
}

extension EnvironmentValues {
    var displayFX: DisplayFX {
        get { self[FXKey.self] }
        set { self[FXKey.self] = newValue }
    }
}

/// O código é uma preferência local de apresentação. A cotação pertence à sessão.
struct CurrencyDisplay<Content: View>: View {
    let repository: FinanceRepository
    @ViewBuilder let content: () -> Content
    @AppStorage("displayCurrency") private var selection = "BRL"
    @State private var quote: PTAX?
    @State private var loading = true
    @State private var refresh = 0

    var body: some View {
        let code = selection == "USD" ? "USD" : "BRL"
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Exibir em", selection: $selection) {
                    Text("BRL").tag("BRL")
                    Text("USD").tag("USD")
                }
                .labelsHidden()
                .accessibilityLabel("Moeda de exibição")
                .pickerStyle(.segmented)
                .frame(width: 132)
                Spacer(minLength: 0)
                if let quote, let date = CivilDate.display(quote.date) {
                    let rate = quote.rate.value.formatted(.number.locale(Locale(identifier: "pt_BR")).precision(.fractionLength(4...6)))
                    Text("PTAX venda · \(date) · US$ 1 = R$ \(rate)")
                        .monospacedDigit()
                        .help("Banco Central do Brasil. Uma taxa de referência para todos os períodos, inclusive lançamentos anteriores.")
                } else if loading {
                    Text("Consultando cotação PTAX…")
                } else {
                    // Texto sem valores. Totais convertidos ficam indisponíveis; lançamentos e contas
                    // continuam na moeda original quando não há conversão.
                    Text("Sem PTAX, os totais que exigem conversão ficam indisponíveis.")
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(Color.muted)
                }
                Button { refresh += 1 } label: { Image(systemName: "arrow.triangle.2.circlepath") }
                    .buttonStyle(.plain)
                    .disabled(loading)
                    .accessibilityLabel("Atualizar cotação")
                    .help("Atualizar cotação")
            }
            .font(.callout)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.surface)
            Divider()
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .environment(\.displayFX, DisplayFX(code: code, rate: quote?.rate.value))
        }
        .task(id: refresh) {
            while !Task.isCancelled {
                loading = true
                let result = try? await repository.quote()
                guard !Task.isCancelled else { return }
                quote = result?.usable(at: Date()) == true ? result : nil
                loading = false
                do { try await Task.sleep(for: .seconds(900)) } catch { return }
            }
        }
        // Anuncia só a mudança de situação da cotação, sem taxa, valores ou saldos.
        .onChange(of: quoteState) { _, state in
            switch state {
            case .loading:
                break
            case .available:
                AccessibilityNotification.Announcement("Cotação PTAX atualizada.").post()
            case .unavailable:
                AccessibilityNotification.Announcement("Sem cotação PTAX. Totais convertidos ficam indisponíveis.").post()
            }
        }
    }

    private enum QuoteState: Equatable {
        case loading
        case available
        case unavailable
    }

    private var quoteState: QuoteState {
        if quote != nil { return .available }
        return loading ? .loading : .unavailable
    }
}
