#if os(macOS)
import SwiftUI

struct ReservePreview: View {
    let loadAuthenticated: (@Sendable () async throws -> LiquiditySnapshot)?

    init(loadAuthenticated: (@Sendable () async throws -> LiquiditySnapshot)? = nil) {
        self.loadAuthenticated = loadAuthenticated
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var goal = 6
    @State private var currency = "BRL"
    @State private var complete = true
    @State private var details = false
    @State private var authenticated = false

    private let liquid: Decimal = 100_000
    private let committed: Decimal = 20_000
    private let expenses: [Decimal] = [38_000, 40_000, 42_000]
    private let rate: Decimal = 5
    private var available: Decimal { liquid - committed }
    private var accent: Color {
        scheme == .dark ? Color(red: 0.68, green: 0.70, blue: 1) : Color(red: 0.26, green: 0.25, blue: 0.77)
    }

    private func money(_ amount: Decimal) -> String {
        Money(currency == "USD" ? amount / rate : amount).formatted(currency)
    }

    private func number(_ amount: Decimal) -> String {
        amount.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "pt_BR")))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                if authenticated {
                    Label("Perfil sintético de teste autenticado", systemImage: "lock.shield")
                        .font(.callout.weight(.medium)).foregroundStyle(accent)
                } else {
                    Label("Demonstração com dados fictícios", systemImage: "flask")
                        .font(.callout.weight(.medium)).foregroundStyle(accent)
                }
                Spacer()
                if loadAuthenticated != nil {
                    Button(authenticated ? "Voltar à demonstração" : "Liquidez autenticada") {
                        authenticated.toggle()
                    }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                    .accessibilityIdentifier(authenticated ? "liquidity-back-demo" : "liquidity-authenticated")
                }
                if !authenticated {
                    Picker("Moeda de exibição", selection: $currency) {
                        Text("BRL").tag("BRL")
                        Text("USD").tag("USD")
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 116)
                }
            }
            if authenticated, let loadAuthenticated {
                ScrollView {
                    LiquidityAuthenticatedView(load: loadAuthenticated, accent: accent)
                        .padding(.trailing, 4)
                }
                HStack {
                    Spacer()
                    Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
                }
            } else {
                demonstration
            }
        }
        .monospacedDigit()
        .padding(28)
        .frame(minWidth: authenticated ? 620 : nil, idealWidth: authenticated ? 680 : nil,
               minHeight: authenticated ? 540 : nil, idealHeight: authenticated ? 640 : nil)
        .frame(width: authenticated ? nil : 620)
        .background(scheme == .dark ? Color(white: 0.10) : Color(red: 0.97, green: 0.97, blue: 0.99))
        .tint(accent)
        .onDisappear {
            authenticated = false
            goal = 6
            currency = "BRL"
            complete = true
            details = false
        }
    }

    @ViewBuilder private var demonstration: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Liquidez").font(.system(size: 32, weight: .medium, design: .serif))
            if let monthly = ReserveCoverage.monthlyBudget(expenses),
               let result = ReserveCoverage.calculate(available: available, monthly: monthly,
                                                     goalMonths: goal, complete: complete) {
                diagnosis(result)
            } else {
                Label("Histórico incompleto", systemImage: "calendar.badge.exclamationmark").font(.headline)
                Text("Faltam as despesas de novembro. Complete o mês para calcular a cobertura e a distância até a meta.")
            }
            Divider()
            DisclosureGroup("Como calculamos", isExpanded: $details) {
                evidence.padding(.top, 8)
            }
        }
        .padding(24)
        .background(.background, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(.primary.opacity(0.10)))
        .shadow(color: .black.opacity(0.06), radius: 12, y: 5)
        HStack {
            Stepper("Meta de \(goal) \(goal == 1 ? "mês" : "meses")", value: $goal, in: 1...24)
                .fixedSize()
            Spacer()
            Toggle("Simular mês ausente", isOn: Binding(get: { !complete }, set: { complete = !$0 }))
            Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
        }
    }

    private func diagnosis(_ result: ReserveCoverage) -> some View {
        let months = number(result.months)
        let progress = number(result.progress * 100) + "%"
        let conclusion = result.gap > 0 ? "Faltam \(money(result.gap)) para atingir a meta." : "Você já atingiu a meta."
        return VStack(alignment: .leading, spacing: 18) {
            Text("Sua reserva de \(money(available)) cobre \(months) meses de despesas essenciais. \(conclusion)")
                .font(.system(size: 16)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 12) {
                HStack {
                    Text("Reserva imediata").font(.headline)
                    Spacer()
                    Text(progress).foregroundStyle(accent).bold()
                }
                GeometryReader { geo in
                    let width = geo.size.width * CGFloat(NSDecimalNumber(decimal: result.progress).doubleValue)
                    ZStack(alignment: .leading) {
                        Capsule().fill(accent.opacity(0.15))
                        Capsule().fill(accent).frame(width: width)
                        Circle().fill(accent).frame(width: 14, height: 14)
                            .offset(x: min(geo.size.width - 14, max(0, width - 7)))
                    }
                }.frame(height: 8).accessibilityHidden(true)
                HStack {
                    Text("Atual · \(months) meses")
                    Spacer()
                    Text("Meta · \(goal) \(goal == 1 ? "mês" : "meses")")
                }.foregroundStyle(.secondary)
            }
            .padding(16)
            .background(accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .combine)
            LabeledContent("Reserva para atingir a meta", value: money(result.target))
        }
    }

    private var evidence: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Conta fictícia em 30/11/2026 · saldo líquido menos outra meta")
            Text("\(money(liquid)) − \(money(committed)) = \(money(available))").bold()
            Text("Despesas essenciais · setembro a novembro de 2026")
            if complete, let monthly = ReserveCoverage.monthlyBudget(expenses) {
                Text("(\(money(expenses[0])) + \(money(expenses[1])) + \(money(expenses[2]))) ÷ 3 = \(money(monthly))").bold()
                Text("Cobertura = reserva ÷ média mensal. Meta = média × meses escolhidos.")
            } else {
                Text("2 de 3 meses disponíveis. Novembro está pendente.")
            }
            Text("Excluímos transferências internas e gastos não essenciais.")
            Text("Origem em BRL · câmbio fictício em 30/11/2026 · US$ 1 = \(Money(rate).formatted("BRL"))")
        }.font(.callout).frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
