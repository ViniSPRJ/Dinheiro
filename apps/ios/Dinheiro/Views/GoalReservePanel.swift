#if os(macOS)
import SwiftUI

struct GoalReservePanel: View {
    let load: @Sendable () async throws -> GoalReserveSnapshot
    @Environment(\.dismiss) private var dismiss
    @State private var snapshot: GoalReserveSnapshot?
    @State private var selection = ""
    @State private var monthly = ""
    @State private var lower = ""
    @State private var upper = ""
    @State private var alternative = ""
    @State private var message: String?
    @State private var refreshing = false
    @State private var revision = 0
    @State private var projection: (GoalSimulation, GoalSimulation.Result)?

    private var amount: Decimal? {
        guard let value = LedgerProof.amount(monthly), value >= 0 else { return nil }
        return value
    }

    private var validRange: Bool {
        if lower.isEmpty && upper.isEmpty { return true }
        guard let amount, let low = LedgerProof.amount(lower), let high = LedgerProof.amount(upper)
        else { return false }
        return low >= 0 && low <= amount && amount <= high
    }

    private func clearInputs() {
        monthly = ""
        lower = ""
        upper = ""
        alternative = ""
        projection = nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Reserva da meta").font(.system(.title, design: .serif).bold())
            Text("Perfil de teste · Simulação sem rendimento. Fechar descarta as alterações.")
                .foregroundStyle(.secondary)
            if let message { Text(message).accessibilityAddTraits(.isStaticText) }
            if let snapshot {
                Form {
                    if let (plan, result) = projection, let currency = plan.currency,
                       let item = snapshot.goals.first(where: { $0.id == plan.goalID }) {
                        Section(item.name + " · " + item.accountName) {
                            LabeledContent("Referência", value: CivilDate.display(snapshot.asOf) ?? snapshot.asOf)
                            LabeledContent("Reserva", value: item.reserved.formatted(currency))
                            LabeledContent("Objetivo", value: item.target.formatted(currency))
                            LabeledContent("Aporte simulado", value: Money(plan.monthly).formatted(currency))
                        }
                        GoalReserveResult(plan: plan, result: result, currency: currency)
                        ReviewedGoalEvidence(plan: plan, currency: currency) { projection = nil }
                        GoalBudgetPanel(plan: plan, result: result, currency: currency)
                        if alternative.isEmpty {
                            GoalWatchPanel(plan: plan, snapshot: snapshot, load: load) {
                                selection = ""
                                clearInputs()
                                self.snapshot = nil
                                revision += 1
                            }
                        }
                        if result.points.count > 1 {
                            ReservePathView(plan: plan, result: result)
                        }
                    } else {
                        Section("Vínculo em \(CivilDate.display(snapshot.asOf) ?? snapshot.asOf)") {
                            Picker("Meta", selection: $selection) {
                                Text("Selecione").tag("")
                                ForEach(snapshot.goals) { item in
                                    Text("\(item.name) · \(item.accountName) · \(item.currency)").tag(item.id)
                                }
                            }
                            if let item = snapshot.goals.first(where: { $0.id == selection }) {
                                LabeledContent("Objetivo", value: item.target.formatted(item.currency))
                                LabeledContent("Saldo da conta", value: item.balance.formatted(item.currency))
                                LabeledContent("Já reservado dentro do saldo", value: item.reserved.formatted(item.currency))
                                LabeledContent("Vencimento", value: CivilDate.display(item.deadline) ?? item.deadline)
                                Text("Dia \(item.day) de cada mês ou último dia do mês, se for mais curto.")
                                TextField("Aporte mensal (\(item.currency))", text: $monthly, prompt: Text("800,00"))
                                TextField("Mínimo mensal (opcional)", text: $lower, prompt: Text("700,00"))
                                TextField("Máximo mensal (opcional)", text: $upper, prompt: Text("1000,00"))
                                if !validRange {
                                    Text("Preencha os dois limites com duas casas decimais, sem milhar. O aporte deve estar entre eles. Para ver só a base, deixe ambos vazios.")
                                }
                                TextField("Prazo alternativo (opcional)", text: $alternative, prompt: Text("AAAA-MM-DD"))
                                if !alternative.isEmpty && !validDate(snapshot) {
                                    Text("Escolha uma data futura em até 600 meses ou deixe o campo em branco.")
                                }
                                if amount == nil && !monthly.isEmpty {
                                    Text("Use um valor não negativo com vírgula e duas casas, sem separador de milhar.")
                                }
                                Button("Conferir saldo e simular") { revision += 1 }
                                    .buttonStyle(.borderedProminent).disabled(amount == nil || !validRange || !validDate(snapshot))
                            }
                        }
                    }
                }
                .formStyle(.grouped)
                .disabled(refreshing)
            } else { Spacer() }
            HStack {
                Button("Fechar sem salvar") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if refreshing { ProgressView().controlSize(.small) }
                Button("Recarregar") { selection = ""; clearInputs(); snapshot = nil; revision += 1 }.disabled(refreshing)
            }
        }
        .padding(20)
        .frame(minWidth: 600, minHeight: 610)
        .privacySensitive()
        .onDisappear { snapshot = nil; selection = ""; clearInputs() }
        .onChange(of: selection) { clearInputs() }
        .onChange(of: alternative) { projection = nil }
        .onChange(of: monthly) { projection = nil }
        .task(id: revision) { await refresh() }
    }

    private func validDate(_ snapshot: GoalReserveSnapshot) -> Bool {
        alternative.isEmpty || (alternative > snapshot.asOf &&
            GoalSchedule.dates(asOf: snapshot.asOf, deadline: alternative, day: 1, paid: []) != nil)
    }

    private func refresh() async {
        let previous = snapshot
        let limits = (lower, upper)
        let goalID = selection
        let contribution = amount
        let proposed = alternative
        refreshing = true
        projection = nil
        message = nil
        defer { refreshing = false }
        do {
            let fresh = try await load().validated()
            try Task.checkCancellation()
            snapshot = fresh
            guard !goalID.isEmpty, let previous, let contribution else { return }
            guard fresh.version == previous.version, goalID == selection, amount == contribution,
                  proposed == alternative, limits == (lower, upper), validRange else {
                selection = ""
                clearInputs()
                message = "Os dados mudaram. Confira a conta e escolha a meta novamente."
                return
            }
            let plan = try fresh.reviewedPlan(previous: previous, goalID: goalID, monthly: contribution,
                                              low: LedgerProof.amount(lower), high: LedgerProof.amount(upper),
                                              alternative: proposed)
            projection = (plan, try plan.project())
        } catch {
            guard !Task.isCancelled else { return }
            snapshot = nil
            selection = ""
            clearInputs()
            switch error {
            case APIError.expired, APIError.credentials: message = "Sessão expirada. Entre novamente."
            case APIError.forbidden: message = "Este recurso exige um perfil de teste autorizado."
            case APIError.invalidResponse, is GoalSimulation.Problem:
                message = "Revise o vínculo exclusivo da reserva, o saldo, a moeda e as datas da meta."
            default: message = "Não foi possível consultar a reserva. Confira a conexão e tente novamente."
            }
        }
    }
}
#endif
