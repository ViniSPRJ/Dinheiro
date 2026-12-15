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
    #if os(macOS)
    @State private var showHistory = false
    #endif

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
                #if os(macOS)
                Button { showHistory = true } label: { Image(systemName: "calendar") }
                    .accessibilityLabel("Consultar PTAX por data")
                    .help("Consultar PTAX por data")
                    .popover(isPresented: $showHistory) {
                        PTAXLookup(repository: repository)
                    }
                #endif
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

#if os(macOS)
private struct PTAXLookup: View {
    let repository: FinanceRepository
    @State private var selected = Date()
    @State private var retry = 0
    @State private var phase = Phase.loading

    private enum Phase {
        case loading, failed, ready(PTAX?)
    }

    @ViewBuilder
    private func previousNotice(_ quote: PTAX, day: String, shown: String) -> some View {
        if let version = PTAXCalendar.version(for: day) {
            if PTAXCalendar.expected(day) == quote.date {
                Text("Dia sem publicação prevista · \(version)").foregroundStyle(.secondary)
                Text("Última publicação em \(shown)")
            } else {
                Text("Falta a publicação esperada para \(CivilDate.display(PTAXCalendar.expected(day)) ?? day).")
                Text("Cotação de \(shown) apenas para consulta.").foregroundStyle(.secondary)
            }
        } else {
            Text("Data fora do calendário verificado.").foregroundStyle(.secondary)
            Text("Cotação de \(shown) apenas para consulta.")
        }
    }

    var body: some View {
        let calendar = CivilDate.saoPaulo
        let first = calendar.date(from: DateComponents(year: 1994, month: 7, day: 1))!
        let day = PTAXHistory.key(for: selected)
        VStack(alignment: .leading, spacing: 12) {
            Text("PTAX de venda").font(.headline)
            DatePicker("Data", selection: $selected, in: first...Date(), displayedComponents: .date)
                .environment(\.calendar, calendar)
                .environment(\.timeZone, calendar.timeZone)
                .environment(\.locale, Locale(identifier: "pt_BR"))
            Group {
                switch phase {
                case .loading:
                    ProgressView("Consultando Banco Central…")
                case .failed:
                    Text("Não foi possível consultar a PTAX.")
                    Button("Tentar novamente") { retry += 1 }
                case .ready(let quote):
                    if let quote, let date = CivilDate.display(quote.date) {
                        if quote.date != day {
                            previousNotice(quote, day: day, shown: date)
                        } else {
                            Text("Fechamento de " + date)
                        }
                        Text("US$ 1 = R$ " + quote.rate.value.formatted(.number.locale(Locale(identifier: "pt_BR")).precision(.fractionLength(4...6))))
                            .font(.title3.bold()).monospacedDigit()
                    } else {
                        Text("Sem cotação nesta data ou nos sete dias anteriores.")
                    }
                }
            }
            Divider()
            Text("Consulta em horário de São Paulo. Os totais do app continuam usando a cotação atual.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 300, alignment: .leading)
        .padding(20)
        .onChange(of: day) { _, _ in phase = .loading }
        .task(id: day + "/" + String(retry)) {
            let requested = selected
            phase = .loading
            do {
                let result = try await repository.historicalQuote(on: requested)
                guard !Task.isCancelled, day == PTAXHistory.key(for: selected) else { return }
                phase = .ready(result)
            } catch {
                if !Task.isCancelled { phase = .failed }
            }
        }
    }
}
#endif
