#if os(macOS)
import SwiftUI

struct GoalReservePanel: View {
    let load: @Sendable () async throws -> GoalReserveSnapshot
    @Environment(\.dismiss) private var dismiss
    @State private var snapshot: GoalReserveSnapshot?
    @State private var selection = ""
    @State private var monthly = ""
    @State private var alternative = ""
    @State private var message: String?
    @State private var refreshing = false
    @State private var revision = 0
    @State private var projection: (GoalSimulation, GoalSimulation.Result)?

    private var amount: Decimal? {
        guard let value = LedgerProof.amount(monthly), value >= 0 else { return nil }
        return value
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
                            LabeledContent("Aporte simulado", value: Money(plan.monthly).formatted(currency))
                            Button("Rever hipótese") { projection = nil }
                        }
                        GoalReserveResult(plan: plan, result: result, currency: currency)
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
                                TextField("Prazo alternativo (opcional)", text: $alternative, prompt: Text("AAAA-MM-DD"))
                                if !alternative.isEmpty && !validDate(snapshot) {
                                    Text("Escolha uma data futura em até 600 meses ou deixe o campo em branco.")
                                }
                                if amount == nil && !monthly.isEmpty {
                                    Text("Use um valor não negativo com vírgula e duas casas, sem separador de milhar.")
                                }
                                Button("Conferir saldo e simular") { revision += 1 }
                                    .buttonStyle(.borderedProminent).disabled(amount == nil || !validDate(snapshot))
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
                Button("Recarregar") { selection = ""; monthly = ""; revision += 1 }.disabled(refreshing)
            }
        }
        .padding(20)
        .frame(minWidth: 600, minHeight: 610)
        .onChange(of: selection) { monthly = ""; alternative = ""; projection = nil }
        .onChange(of: alternative) { projection = nil }
        .onChange(of: monthly) { projection = nil }
        .task(id: revision) { await refresh() }
    }

    private func validDate(_ snapshot: GoalReserveSnapshot) -> Bool {
        alternative.isEmpty || (alternative > snapshot.asOf &&
            GoalSchedule.dates(asOf: snapshot.asOf, deadline: alternative, day: 1, paid: []) != nil)
    }

    private func refresh() async {
        let previous = snapshot?.version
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
            guard !goalID.isEmpty, let contribution else { return }
            guard fresh.version == previous, goalID == selection, amount == contribution, proposed == alternative else {
                selection = ""
                monthly = ""
                message = "Os dados mudaram. Confira a conta e escolha a meta novamente."
                return
            }
            let plan = try fresh.simulation(goalID: goalID, monthly: contribution, alternative: proposed)
            projection = (plan, try plan.project())
        } catch {
            guard !Task.isCancelled else { return }
            snapshot = nil
            selection = ""
            monthly = ""
            switch error {
            case APIError.forbidden: message = "Este recurso exige um perfil de teste autorizado. Use a simulação de viagem para experimentar."
            case APIError.invalidResponse, is GoalSimulation.Problem:
                message = "Revise o vínculo exclusivo da reserva, o saldo, a moeda e as datas da meta."
            default: message = "Não foi possível consultar a reserva. Confira a conexão e tente novamente."
            }
        }
    }
}
#endif
