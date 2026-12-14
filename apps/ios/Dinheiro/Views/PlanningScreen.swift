import SwiftUI

struct PlanningScreen: View {
    #if os(macOS)
    @State private var simulating = false
    @State private var reviewingReserve = false
    #endif
    let budgets: @Sendable () async throws -> BudgetDTO
    let goals: @Sendable () async throws -> GoalDTO
    var reserves: (@Sendable () async throws -> GoalReserveSnapshot)? = nil
    // A preferência de exibição não comprova a moeda de origem.
    var budgetCurrency: @Sendable (BudgetDTO.Budget) -> String? = { _ in nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PlanningSection(title: "Orçamentos", error: "Não foi possível carregar os orçamentos.",
                                load: budgets) { data in
                    if data.budgets.isEmpty { Text("Nenhum orçamento ativo.") }
                    ForEach(data.budgets) { budget in
                        budgetRow(budget)
                    }
                }
                #if os(macOS)
                Button("Simular meta de viagem…", systemImage: "chart.xyaxis.line") { simulating = true }
                    .sheet(isPresented: $simulating) { GoalSimulationPanel() }
                if let reserves {
                    Button("Conferir reserva de teste…", systemImage: "calendar.badge.checkmark") { reviewingReserve = true }
                        .sheet(isPresented: $reviewingReserve) { GoalReservePanel(load: reserves) }
                }
                #endif
                PlanningSection(title: "Metas", error: "Não foi possível carregar as metas.",
                                load: goals) { data in
                    if data.goals.isEmpty { Text("Nenhuma meta cadastrada.") }
                    ForEach(data.goals) { goal in
                        goalRow(goal)
                    }
                }
            }
            .padding(16)
        }
        .background(Color.bg)
        .foregroundStyle(Color.text)
        .navigationTitle("Planejamento")
    }

    private func budgetRow(_ budget: BudgetDTO.Budget) -> some View {
        PlanningCard {
            Text(budget.category.name).font(.headline)
            switch budget.period {
            case .weekly:
                Text("Semanal · A API só informa gastos do mês.")
            case .yearly:
                Text("Anual · A API só informa gastos do mês.")
            case .monthly:
                if let usage = budget.usage(confirmedCurrency: budgetCurrency(budget)) {
                    Text("Mês atual · \(budget.spent.formatted(usage.currency)) de \(budget.effectiveAmount.formatted(usage.currency))")
                    if let percent = usage.percentage {
                        progress(percent, label: "do limite usado")
                    } else {
                        Text("Limite sem valor positivo.")
                    }
                    if usage.excess.value > 0 {
                        Text("Acima do limite em \(usage.excess.formatted(usage.currency))")
                            .foregroundStyle(Color.warning)
                    }
                } else {
                    Text("Mensal · Moeda do limite e dos gastos sem confirmação.")
                }
            }
        }
    }

    private func goalRow(_ goal: GoalDTO.Goal) -> some View {
        PlanningCard {
            Text(goal.name).font(.headline)
            Text(goal.deadline.map { "Prazo até \($0)" } ?? "Prazo inválido.")
            if goal.targetAmount.value > 0 {
                if goal.percentComplete >= 100 && goal.currentAmount.value < goal.targetAmount.value {
                    Text("Menos de 100% da meta")
                } else {
                    progress(goal.percentComplete, label: "da meta")
                }
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    if let today = CivilDay(date: context.date, calendar: CivilDate.saoPaulo) {
                        switch goal.deadlineState(on: today) {
                        case .overdue: Text("Prazo vencido.").foregroundStyle(Color.warning)
                        case .dueToday: Text("Vence hoje.")
                        case .reachedByBalance: Text(goal.surpassed ? "Meta ultrapassada." : "Meta atingida.")
                        case .upcoming, .invalidDate: EmptyView()
                        }
                    }
                }
            } else {
                Text("Valor da meta inválido.")
            }
            if let currency = goal.currency?.rawValue {
                Text("\(goal.currentAmount.formatted(currency)) de \(goal.targetAmount.formatted(currency))")
            } else {
                Text("Moeda da meta sem confirmação.")
            }
        }
    }

    private func progress(_ percent: Decimal, label: String) -> some View {
        let value = NSDecimalNumber(decimal: min(max(percent, 0), 100)).doubleValue
        let text = percent.formatted(.number.locale(Locale(identifier: "pt_BR")))
        return ProgressView(value: value, total: 100) {
            Text("\(text)% \(label)").monospacedDigit()
        }
        .accessibilityValue("\(text)%")
    }
}

private struct PlanningSection<Data: Sendable, Content: View>: View {
    let title: String
    let error: String
    let load: @Sendable () async throws -> Data
    @ViewBuilder let content: (Data) -> Content

    private enum Phase { case loading, failed, ready(Data) }
    @State private var phase = Phase.loading
    @State private var attempt = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            switch phase {
            case .loading:
                LoadStateView(state: .loading)
            case .failed:
                LoadStateView(state: .failure(error, { attempt += 1 }))
            case .ready(let data):
                content(data)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: attempt) {
            phase = .loading
            do {
                let data = try await load()
                try Task.checkCancellation()
                phase = .ready(data)
            } catch {
                if !Task.isCancelled { phase = .failed }
            }
        }
    }
}

private struct PlanningCard<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
    }
}

#if DEBUG
struct PlanningScreen_Previews: PreviewProvider {
    private nonisolated static let sample = BudgetDTO(budgets: [
        .init(id: "a", category: .init(name: "Mercado"), period: .monthly,
              effectiveAmount: Money(100), spent: Money(125), percentUsed: 125)
    ])

    static var previews: some View {
        Group {
            PlanningScreen(budgets: { sample }, goals: { throw URLError(.notConnectedToInternet) },
                           budgetCurrency: { _ in "BRL" })
            PlanningScreen(budgets: { sample }, goals: {
                GoalDTO(goals: [.init(id: "b", name: "Reserva", targetAmount: Money(200),
                                      currentAmount: Money(50), targetDate: "2028-02-29", percentComplete: 25)])
            })
            PlanningScreen(budgets: { BudgetDTO(budgets: []) }, goals: { GoalDTO(goals: []) })
        }
        .frame(width: 320, height: 560)
    }
}
#endif
