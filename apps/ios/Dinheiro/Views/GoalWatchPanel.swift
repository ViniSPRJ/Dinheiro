#if os(macOS)
import SwiftUI

struct GoalWatchPanel: View {
    let plan: GoalSimulation
    let snapshot: GoalReserveSnapshot
    let load: @Sendable () async throws -> GoalReserveSnapshot
    let onChange: () -> Void

    @State private var watch: GoalWatch?
    @State private var presented = false
    @State private var reloadParent = false
    @State private var until = ""
    @State private var request: UUID?

    var body: some View {
        Section("Acompanhamento experimental") {
            if plan.low != nil, plan.high != nil,
               snapshot.goals.first(where: { $0.id == plan.goalID })?.deadline == plan.deadline {
                Button("Acompanhar esta hipótese…") {
                    watch = GoalWatch(plan: plan, snapshot: snapshot)
                    reloadParent = false
                    request = UUID()
                    presented = true
                }
                .sheet(isPresented: $presented) { sheet }
            } else {
                Text("Use o prazo original e informe os dois limites de aporte para acompanhar a hipótese.")
            }
        }
        .onDisappear { clear() }
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Acompanhamento da meta").font(.title2.bold())
            Text("Perfil de teste. Os aportes e o prazo são fixos. Fechar descarta o acompanhamento e os adiamentos.")
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if request != nil {
                        ProgressView("Conferindo a reserva…")
                    } else if let watch, let current = watch.plan, let evidence = watch.evidence {
                        Text(title(watch.state)).font(.headline)
                        if watch.canMute {
                            HStack {
                                TextField("Adiar até", text: $until, prompt: Text("AAAA-MM-DD"))
                                    .frame(maxWidth: 230)
                                Button("Adiar") { self.watch?.snooze(until: until) }
                                    .disabled(!watch.canSnooze(until: until))
                                Button("Dispensar") { self.watch?.dismissAlert() }
                            }
                            if !until.isEmpty && !watch.canSnooze(until: until) {
                                Text("Use uma data válida após o fechamento, no formato AAAA-MM-DD.")
                            }
                        }
                        Text("Uma mudança na falta mínima ou o fim do adiamento reabre o alerta na próxima consulta válida.")
                            .font(.callout).foregroundStyle(.secondary)
                        Divider()
                        GoalAlertDetails(plan: current, evidence: evidence)
                    } else {
                        Label("Avaliação suspensa", systemImage: "exclamationmark.triangle")
                        Text("Confira a conexão, a meta vinculada, a reserva e as datas restantes. Dados anteriores ficam ocultos.")
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button("Fechar") {
                    let changed = reloadParent || request != nil
                    presented = false
                    clear()
                    if changed { onChange() }
                }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Consultar novamente") {
                    until = ""
                    request = UUID()
                }.disabled(request != nil || watch == nil)
            }
        }
        .padding(22).frame(width: 640, height: 540)
        .interactiveDismissDisabled()
        .privacySensitive()
        .task(id: request) { [request] in
            guard let request else { return }
            await refresh(request)
        }
    }

    private func refresh(_ id: UUID) async {
        defer { if request == id { request = nil } }
        do {
            let next = try await load()
            guard !Task.isCancelled, request == id else { return }
            watch?.update(next)
            if next.version != snapshot.version || watch?.state == .suspended { reloadParent = true }
        } catch {
            guard !Task.isCancelled, request == id else { return }
            watch?.suspend()
            reloadParent = true
        }
    }

    private func clear() {
        request = nil
        watch = nil
        until = ""
        reloadParent = false
    }

    private func title(_ state: GoalWatch.State) -> String {
        switch state {
        case .covered: "Meta coberta na hipótese"
        case .uncertain: "A faixa cruza a meta. O resultado é incerto."
        case .active: "Insuficiência na hipótese"
        case .snoozed(let date): "Adiado até \(CivilDate.display(date) ?? date)"
        case .dismissed: "Alerta dispensado"
        case .suspended: "Avaliação suspensa"
        case .reopened: "Alerta reaberto"
        case .resolved: "Alerta resolvido com nova evidência"
        }
    }
}
#endif
