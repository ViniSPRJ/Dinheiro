#if os(macOS)
import SwiftUI

private struct WeeklyRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline) {
            configuration.label
            Spacer(minLength: 12)
            configuration.content.multilineTextAlignment(.trailing)
        }.accessibilityElement(children: .combine)
    }
}

struct WeeklyPanel: View {
    let loadReserves: @Sendable () async throws -> GoalReserveSnapshot
    let loadHistory: @Sendable () async throws -> WeeklyHistory
    var isSessionAuthenticated: @Sendable () -> Bool = { true }
    @State private var reviewingHistory = false
    @State private var reviewingReserve = false
    @State private var reviewingScope = false
    @State private var reviewingPilot = false
    @Environment(\.dismiss) private var dismiss
    @State private var demo = WeeklyExample()
    @State private var alerts = false
    @State private var simulating = false
    @State private var evidence = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Painel semanal").font(.system(.largeTitle, design: .serif).bold())
                Spacer()
                Text("Exemplo fictício · janeiro de 2026").foregroundStyle(.secondary)
            }
            HStack {
                Picker("Período", selection: $demo.fortnight) {
                    Text("7 dias").tag(false)
                    Text("14 dias").tag(true)
                }.frame(width: 225)
                Spacer()
                Picker("Patrimônio", selection: $demo.currency) {
                    Text("BRL").tag("BRL")
                    Text("USD").tag("USD")
                }.frame(width: 235)
            }.pickerStyle(.segmented)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Text("Consultas autenticadas de teste, separadas do exemplo.")
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Consultar fechamentos") { reviewingHistory = true }
                        Button("Consultar meta de teste") { reviewingReserve = true }
                    }
                    wealth
                    coverage
                    goal
                }.monospacedDigit().labeledContentStyle(WeeklyRowStyle()).padding(.trailing, 12)
            }
            Divider()
            HStack {
                Picker("Cenário", selection: $demo.issue) {
                    Text("Fontes completas").tag(WeeklyExample.Issue.none)
                    Text("Sem PTAX final").tag(WeeklyExample.Issue.missingRate)
                    Text("Duas posições sem preço").tag(WeeklyExample.Issue.missingPrices)
                }.frame(width: 265)
                if demo.issue != .none {
                    Button("Restaurar e recalcular") { demo.issue = .none }
                }
                Spacer()
                Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(minWidth: 740, minHeight: 670)
        .tint(.indigo)
        .sheet(isPresented: $reviewingHistory) { WeeklyHistoryPanel(load: loadHistory) }
        .sheet(isPresented: $reviewingReserve) { GoalReservePanel(load: loadReserves) }
        .sheet(isPresented: $reviewingScope) { ScopeValidityPanel() }
        .sheet(isPresented: $reviewingPilot) {
            PilotPersistencePanel(isSessionAuthenticated: isSessionAuthenticated)
        }
        .sheet(isPresented: $alerts) { GoalAlertPanel() }
        .sheet(isPresented: $simulating) { GoalSimulationPanel() }
    }

    private var wealth: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Patrimônio líquido").font(.system(.title2, design: .serif).bold())
            if let b = demo.breakdown {
                HStack {
                    metric(date(demo.start.date), b.change.before)
                    metric(date(demo.end.date), b.change.after)
                    metric("Variação", b.change.change).foregroundStyle(.indigo)
                }
                Divider()
                LabeledContent("Entradas externas", value: money(b.inflow))
                LabeledContent("Rendimentos", value: money(b.earnings))
                LabeledContent("Efeito do câmbio", value: money(b.change.fx))
                LabeledContent("Gastos", value: money(-b.spending))
                if b.adjustment != 0 {
                    LabeledContent("Ajuste de centavos", value: money(b.adjustment))
                }
            } else {
                Text("Patrimônio e variação suspensos · \(demo.coverage) fontes válidas").font(.headline)
                if !demo.missingPositions.isEmpty {
                    Text("Subtotal conhecido em reais na corretora de \(Money(demo.knownBrokerageBRL).formatted("BRL")). Faltam preços de \(demo.missingPositions.joined(separator: " e ")).")
                } else {
                    Text("Falta a PTAX final. Os saldos de origem continuam disponíveis.")
                }
                balances
            }
            DisclosureGroup("Conferir saldos, fluxos e câmbio", isExpanded: $evidence) {
                VStack(alignment: .leading, spacing: 7) {
                    if demo.breakdown != nil { balances }
                    LabeledContent("Conta em reais", value: "\(Money(demo.openingAccountBRL).formatted("BRL")) → \(Money(demo.closingAccountBRL).formatted("BRL"))")
                    LabeledContent("Corretora nos dois fechamentos", value: "\(Money(demo.knownBrokerageBRL).formatted("BRL")) · \(Money(demo.brokerageUSD).formatted("USD"))")
                    Text("A conta inclui a reserva da viagem. Sem dívidas no exemplo.")
                    ForEach(demo.flows, id: \.date) { row in
                        LabeledContent("\(date(row.date)) · Conta em reais · \(row.label)",
                                       value: Money(row.amount).formatted("BRL"))
                    }
                    ForEach([demo.start, demo.end], id: \.date) { point in
                        LabeledContent("PTAX de venda simulada · \(date(point.date))",
                                       value: point.rate.map { Money($0).formatted("BRL") + " por USD" } ?? "Ausente")
                    }
                    Text("Os fluxos usam a taxa final. O efeito cambial mede a mudança da taxa sobre o saldo inicial. Em USD, usamos a taxa inversa.")
                }.padding(.top, 8)
            }
        }.padding(16).background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
    }

    private var balances: some View {
        ForEach([demo.start, demo.end], id: \.date) { point in
            LabeledContent("Saldos conhecidos · \(date(point.date))",
                value: Money(point.brl).formatted("BRL") + "  ·  " + Money(point.usd).formatted("USD"))
        }
    }

    private var coverage: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Fontes válidas · \(demo.coverage)").font(.system(.title2, design: .serif).bold())
                Spacer()
                Button("Cobertura e perímetro") { reviewingScope = true }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                    .accessibilityIdentifier("weekly-scope-validity")
                Button("Ensaio de persistência") { reviewingPilot = true }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .accessibilityIdentifier("weekly-pilot-persistence")
            }
            Text("Referência de \(date(demo.start.date)) a \(date(demo.end.date)) · Horário de Brasília")
                .foregroundStyle(.secondary)
            ForEach(demo.sources) { source in
                VStack(alignment: .leading, spacing: 3) {
                    LabeledContent(source.id, value: source.reason ?? "Conciliada").fontWeight(.medium)
                    Text("\(source.depends) · Coleta em 30/01 às 18h · \(source.reason == nil ? "Válida até 31/01 às 23h59" : "Pendente")")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var goal: some View {
        let plan = GoalSimulationPanel.trip(months: 6, monthly: 800, showRange: true)
        if let result = try? plan.project() {
            Text("Viagem em BRL · posição em 31/01/2026").font(.system(.title2, design: .serif).bold())
            Text("A meta usa a conta em reais. A faixa compara aportes mensais de R$ 700 a R$ 1.000 sem atribuir probabilidades.")
            WeeklyGoalView(plan: plan, result: result)
            HStack {
                Button("Comparar aporte ou prazo") { simulating = true }.buttonStyle(.borderedProminent)
                Button("Acompanhar alertas semanais") { alerts = true }
            }
        }
    }

    private func metric(_ label: String, _ value: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.callout)
            Text(money(value)).font(.title2.bold())
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func money(_ value: Decimal) -> String { Money(value).formatted(demo.currency) }
    private func date(_ value: String) -> String { CivilDate.display(value) ?? value }
}
#endif
