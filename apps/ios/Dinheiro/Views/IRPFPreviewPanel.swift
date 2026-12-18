#if os(macOS)
import SwiftUI

/// Uma revisão por apresentação. A consulta autenticada é somente leitura e descartada ao fechar.
struct IRPFPreviewPanel: View {
    @Environment(\.dismiss) private var dismiss
    let loadLedger: (@Sendable () async throws -> WealthLedger)?
    @State private var preview: IRPFPreview?
    private enum Page { case review, comparison, wealth, authenticated }
    @State private var page = Page.review
    @State private var notice: String?
    @State private var failed = false

    init(loadLedger: (@Sendable () async throws -> WealthLedger)? = nil) {
        self.loadLedger = loadLedger
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let preview {
                header(preview)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        switch page {
                        case .authenticated:
                            if let loadLedger {
                                IRPFAuthenticatedView(initialDeclaration: preview.declaration, loadLedger: loadLedger)
                            }
                        case .wealth:
                            IRPFWealthView(preview: preview)
                        case .comparison:
                            comparison(preview)
                        case .review:
                            ForEach(Array(preview.matches.enumerated()), id: \.element.item.identity) { index, match in
                                card(match, index: index, year: preview.declaration.calendarYear)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(page)
                if page == .review { totals(preview) }
            } else if !failed {
                ProgressView("Preparando exemplo…")
            }
            if failed {
                Label("Não foi possível atualizar a prévia. Reabra o exemplo.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.warning)
            }
            HStack {
                Text(notice ?? "Dados fictícios. Fechar descarta a revisão. Nada é enviado ou gravado.")
                    .foregroundStyle(Color.muted)
                    .font(.callout)
                Spacer()
                Button("Fechar") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("irpf-close")
            }
        }
        .padding(20)
        .frame(minWidth: 700, idealWidth: 740, maxWidth: .infinity,
               minHeight: 460, idealHeight: 620, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.bg)
        .onAppear {
            do { preview = try IRPFPreview() } catch { failed = true }
        }
    }

    private func header(_ model: IRPFPreview) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text("IRPF \(String(model.declaration.exercise)) · \(page == .authenticated ? "Carteira autenticada" : "Exemplo fictício")").font(.title2.bold())
                if page != .authenticated {
                    Text("Base \(model.declaration.baseDate)  ·  CPF \(model.declaration.maskedTaxpayer)")
                        .foregroundStyle(Color.muted)
                }
            }
            Spacer()
            switch page {
            case .authenticated:
                Button("Voltar à revisão") { page = .review }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                    .accessibilityIdentifier("irpf-back-from-auth")
            case .wealth:
                Button("Voltar à revisão") { page = .review }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .accessibilityIdentifier("irpf-review")
            case .comparison:
                Button("Voltar à revisão") { page = .review }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                    .accessibilityIdentifier("irpf-back")
            case .review:
                Button("Reimportar exemplo") {
                    update { try $0.reimport() }
                    if !failed { notice = "Declaração repetida. Uma versão mantida, sem alterar as escolhas." }
                }
                .accessibilityIdentifier("irpf-reimport")
                if loadLedger != nil {
                    Button("Carteira autenticada") { notice = nil; page = .authenticated }
                        .keyboardShortcut("k", modifiers: [.command, .shift])
                        .accessibilityIdentifier("irpf-authenticated")
                }
                Button("Comparar retificação") { notice = nil; page = .comparison }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                    .accessibilityIdentifier("irpf-compare")
            }
        }
    }

    private func card(_ match: IRPFMatch, index: Int, year: Int) -> some View {
        let item = match.item
        let debt = item.section == .debts
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(item.description, systemImage: debt ? "minus.circle" : "plus.circle")
                    .font(.headline)
                Spacer()
                Text("\(item.section.rawValue)  ·  pág. \(item.page)  ·  \(item.currency ?? "Moeda pendente")")
                    .foregroundStyle(Color.muted)
            }
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Declarado em \(String(year - 1)) e \(String(year))").foregroundStyle(Color.muted)
                    Text("\(amount(item.previousYearCents)) → \(amount(item.baseYearCents))")
                }
                .frame(width: 222, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    if let cents = item.currentValuationCents, let source = item.currentValuationSource,
                       let date = item.currentValuationDate {
                        Text("Avaliação atual · \(amount(cents))").bold()
                        Text("\(source) · \(CivilDate.display(date) ?? date)").foregroundStyle(Color.muted)
                    } else {
                        Text("Sem avaliação atual").foregroundStyle(Color.warning)
                    }
                }
                Spacer()
                Button(item.currentValuationCents == nil ? "Usar avaliação" : "Retirar avaliação") {
                    update { try $0.setValuation(index: index, enabled: item.currentValuationCents == nil) }
                }
                .accessibilityIdentifier("irpf-price-\(index)")
                .accessibilityLabel((item.currentValuationCents == nil ? "Usar avaliação" : "Retirar avaliação") + " · " + item.description)
            }
            .monospacedDigit()
            HStack {
                switch match.decision {
                case .pending:
                    if let candidate = match.candidates.first {
                        Text("Posição existente · \(candidate.name)")
                        Spacer()
                        Button("Vincular") { decide(index, .linked(candidateID: candidate.id)) }
                            .accessibilityIdentifier("irpf-link-\(index)")
                    } else {
                        Text("Sem correspondência").foregroundStyle(Color.muted)
                        Spacer()
                        Button("Marcar como novo") { decide(index, .declaredNew) }
                            .accessibilityIdentifier("irpf-new-\(index)")
                            .accessibilityLabel("Marcar como novo · \(item.description)")
                    }
                case .linked, .declaredNew:
                    if case .linked = match.decision {
                        Label("Vinculado à carteira · não somar novamente", systemImage: "link")
                    } else if item.currentValuationCents == nil {
                        Text("Novo item · falta avaliação").foregroundStyle(Color.warning)
                    } else {
                        Text(debt ? "Nova dívida · subtraída do saldo" : "Novo bem · incluído no saldo")
                    }
                    Spacer()
                    Button("Desfazer") { decide(index, .pending) }
                        .accessibilityIdentifier("irpf-undo-\(index)")
                        .accessibilityLabel("Desfazer decisão · \(item.description)")
                }
            }
        }
        .padding(12)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func totals(_ model: IRPFPreview) -> some View {
        if let summary = try? model.summary {
            Divider()
            HStack {
                Toggle("Todas as dívidas foram incluídas", isOn: Binding(
                    get: { model.debtsCovered },
                    set: { value in update { $0.debtsCovered = value } }
                ))
                .accessibilityIdentifier("irpf-debts")
                Spacer()
                Button("Conferir patrimônio") { notice = nil; page = .wealth }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .accessibilityIdentifier("irpf-wealth")
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(summary.completeTotalCents == nil ? "Subtotal dos itens novos" : "Total dos itens novos")
                        .foregroundStyle(Color.muted)
                    Text(amount(summary.knownSubtotalCents)).font(.title2.bold()).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
            if !summary.pendingItemIdentities.isEmpty {
                Label(pendingText(model, summary),
                      systemImage: "exclamationmark.circle")
                    .foregroundStyle(Color.warning)
            }
        } else {
            Text("Não foi possível calcular o subtotal.").foregroundStyle(Color.warning)
        }
    }

    private func pendingText(_ model: IRPFPreview, _ summary: IRPFPortfolioSummary) -> String {
        let undecided = model.matches.filter { $0.decision == .pending }.count
        let unpriced = model.matches.filter {
            $0.decision == .declaredNew && $0.item.currentValuationCents == nil
        }.count
        var parts: [String] = []
        if undecided > 0 { parts.append(undecided == 1 ? "1 decisão" : "\(undecided) decisões") }
        if unpriced > 0 { parts.append(unpriced == 1 ? "1 avaliação" : "\(unpriced) avaliações") }
        if !summary.debtsCovered { parts.append("confirmação das dívidas") }
        return "Pendências · \(summary.pendingItemIdentities.count) — " + parts.joined(separator: ", ")
    }

    @ViewBuilder private func comparison(_ model: IRPFPreview) -> some View {
        if let correction = try? model.correction(), let diff = try? model.comparison() {
            Text("Retificação de exemplo").font(.title3.bold())
            Text("A composição mudou. Revise a comparação entre fechamentos antes de usar estes valores.")
                .foregroundStyle(Color.warning)
            ForEach(Array(diff.changes.enumerated()), id: \.offset) { _, change in
                changeRow(change, original: model.declaration, correction: correction)
            }
            Text("Valores declarados na data-base. A versão original e as decisões foram preservadas.")
                .foregroundStyle(Color.muted)
        } else {
            Text("Não foi possível comparar as versões.").foregroundStyle(Color.warning)
        }
    }

    private func changeRow(_ change: IRPFDeclarationHistory.Change, original: IRPFDeclaration,
                           correction: IRPFDeclaration) -> some View {
        let label: String
        let key: String
        let value: String
        switch change {
        case .included(let id):
            label = "Incluído"; key = id
            value = correction.items.first { $0.identity == id }.map { amount($0.baseYearCents) } ?? "—"
        case .removed(let id):
            label = "Removido"; key = id
            value = original.items.first { $0.identity == id }.map { amount($0.baseYearCents) } ?? "—"
        case .valueChanged(let id, _, _, let old, let new):
            label = "Alterado"; key = id; value = "\(amount(old)) → \(amount(new))"
        case .metadataChanged(let id):
            label = "Origem alterada"; key = id; value = ""
        }
        let item = (correction.items + original.items).first { $0.identity == key }
        return HStack {
            Text(label).foregroundStyle(Color.muted).frame(width: 110, alignment: .leading)
            Text(item?.description ?? "Item").bold()
            Spacer()
            Text(value).monospacedDigit()
        }
        .padding(14)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }

    private func amount(_ cents: Int64) -> String { Money(Decimal(cents) / 100).formatted("BRL") }

    private func decide(_ index: Int, _ decision: IRPFMatch.Decision) {
        update { try $0.decide(index: index, as: decision) }
    }

    private func update(_ action: (inout IRPFPreview) throws -> Void) {
        guard var model = preview else { return }
        notice = nil
        do {
            try action(&model)
            preview = model
            failed = false
        } catch { failed = true }
    }
}
#endif
