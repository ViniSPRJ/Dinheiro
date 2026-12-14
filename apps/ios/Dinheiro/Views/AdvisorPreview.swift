import SwiftUI

/// Demonstração independente. Fechar a folha descarta toda a sessão sintética.
struct AdvisorPreview: View {
    @Environment(\.dismiss) private var dismiss
    @State private var demo = AdvisorContext(scope: .init(user: UUID(), server: UUID(), session: UUID()))

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Ativar demonstração", isOn: $demo.enabled)
                } footer: {
                    Text("Somente dados fictícios. Nenhuma conexão, cobrança ou operação financeira.")
                }
                if demo.enabled {
                    settings
                    limits
                    analysis
                    if let review = demo.pending { confirmation(review) }
                    history
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Prévia do copiloto")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 580, minHeight: 480, idealHeight: 680)
        #endif
    }

    private var settings: some View {
        Section("Como analisar") {
            Picker("Modo", selection: $demo.mode) {
                ForEach(AdvisorContext.Mode.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            switch demo.mode {
            case .local: Text("Usa apenas o modelo privado escolhido.")
            case .cloud: Text("A simulação na nuvem exige aprovação a cada vez.")
            case .hybrid: Text("Começa no Mac. Depois você pode solicitar uma segunda análise na nuvem.")
            }
            if demo.mode != .cloud {
                Picker("Provedor e modelo local", selection: $demo.local) {
                    ForEach(AdvisorContext.Model.allCases.filter(\.isLocal), id: \.self) { Text($0.rawValue) }
                }
            }
            if demo.mode != .local {
                Picker("Provedor e modelo na nuvem", selection: $demo.cloud) {
                    ForEach(AdvisorContext.Model.allCases.filter { !$0.isLocal }, id: \.self) { Text($0.rawValue) }
                }
            }
            Picker("Cenário de teste", selection: $demo.scenario) {
                ForEach(AdvisorContext.Scenario.allCases, id: \.self) { Text($0.rawValue) }
            }
        }
    }

    private func usd(_ cents: Int) -> String {
        (Decimal(cents) / 100).formatted(.currency(code: "USD").locale(Locale(identifier: "pt_BR")))
    }

    private func remaining(_ cents: Int) -> String {
        let status = cents < AdvisorContext.priceCents ? "Esgotado"
            : (cents < 2 * AdvisorContext.priceCents ? "Próximo do limite" : "Normal")
        return "\(usd(cents)) · \(status)"
    }

    private var limits: some View {
        Section("Saldo disponível na nuvem · USD") {
            LabeledContent("Diário", value: remaining(demo.dailyCents))
            LabeledContent("Mensal", value: remaining(demo.monthlyCents))
        }
    }

    private var analysis: some View {
        Section("Explicações simuladas · \(AdvisorContext.cutoff)") {
            if let text = demo.localAnswer { explanation(demo.local, text) }
            if let text = demo.cloudAnswer { explanation(demo.cloud, text) }
            if let notice = demo.notice { Text(notice).font(.callout) }
            if demo.pending == nil {
                if demo.mode != .cloud {
                    Button("Revisar análise local") { demo.preview(cloudRequested: false, id: UUID()) }
                }
                if demo.mode == .cloud || (demo.mode == .hybrid && demo.localAnswer != nil) {
                    Button("Revisar análise na nuvem") { demo.preview(cloudRequested: true, id: UUID()) }
                        .disabled(!demo.hasBudget)
                }
            }
            Text("O exemplo compara a composição da carteira em uma única data. Não estima retornos.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func explanation(_ model: AdvisorContext.Model, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.rawValue).font(.headline)
            Text(text)
        }.accessibilityElement(children: .combine)
    }

    private func confirmation(_ review: AdvisorContext.Review) -> some View {
        Section("Conferir antes de simular") {
            Text("Finalidade · Explicar a distribuição por classe")
            LabeledContent("Destino", value: review.model.isLocal ? "Mac simulado" : "Nuvem simulada")
            LabeledContent("Modelo", value: review.model.rawValue)
            LabeledContent("Renda fixa (rendaFixaPct)", value: "\(AdvisorContext.fixedIncome)%")
            LabeledContent("Ações (acoesPct)", value: "\(AdvisorContext.equities)%")
            LabeledContent("Reserva máxima", value: usd(review.costCents))
            Button("Autorizar uma simulação") {
                let scope = demo.scope
                demo.confirm(review, for: scope, at: Date())
            }
            Button("Cancelar") { demo.cancel() }
        }
    }

    private var history: some View {
        Section("Histórico desta demonstração") {
            if demo.history.isEmpty {
                Text("Nenhuma simulação registrada.").foregroundStyle(.secondary)
            } else {
                ForEach(demo.history.indices, id: \.self) { index in
                    let record = demo.history[index]
                    VStack(alignment: .leading) {
                        Text(record.date.formatted(date: .abbreviated, time: .shortened))
                        Text("\(record.model.isLocal ? "Local" : "Nuvem") · \(record.model.rawValue)")
                        Text("\(record.status) · Reserva de \(usd(record.costCents))")
                    }.accessibilityElement(children: .combine)
                }
                Button("Limpar histórico", role: .destructive) { demo.clearHistory() }
                Text("Limpar o histórico mantém as reservas desta demonstração.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}
