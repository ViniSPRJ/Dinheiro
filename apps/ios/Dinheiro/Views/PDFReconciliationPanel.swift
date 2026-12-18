#if os(macOS)
import SwiftUI

/// Folha separada para conferir o extrato revisado com o histórico de teste.
/// A comparação usa `PDFReconciliation` do Core e as decisões usam `PDFDecisions` do Core.
/// A comparação e a seleção são locais. O envio exige uma ação separada na folha do lote.
/// Fechar, trocar de conta, reconsultar ou qualquer falha descarta a comparação, as decisões e as páginas.
struct PDFReconciliationPanel: View {
    let review: SantanderReview
    let repository: FinanceRepository
    let onImported: @MainActor () -> Void

    /// Tamanho da página de candidatos. Até este número, todos ficam visíveis sem paginação.
    private let pageSize = 5

    private struct LocalPreview: Identifiable {
        let id = UUID()
        let draft: BankImportDraft
        let accountName: String
        let mode: ImportMode
        let newCount: Int
        let linkedCount: Int
    }

    private enum ImportMode: String, CaseIterable {
        case partial = "Parcial"
        case complete = "Integral"
    }

    private struct Comparison {
        let id = UUID()
        var sourceIDs: [Int: String] = [:]
        var previewError: String?
        var importMode: ImportMode = .partial
        var manifest = ""
        var completeDraft: BankImportDraft?
        var completeError: String?
        let version: String
        let accountID: String
        let lines: [PDFReconciliation.Line]
        var decisions: PDFDecisions
        /// Página atual de candidatos por linha. Some junto com a comparação.
        var candidatePages: [Int: Int] = [:]
    }

    /// Identidade da conta confirmada. A consulta seguinte precisa devolvê-la igual.
    private struct AccountPin: Equatable {
        let id, name, kind, currency: String

        init(_ account: WealthLedger.Account) {
            id = account.id
            name = account.name
            kind = account.kind
            currency = account.currency
        }
    }

    @State private var ledger: WealthLedger?
    @State private var accountID = ""
    @State private var originConfirmed = false
    @State private var comparison: Comparison?
    @State private var preview: LocalPreview?
    @State private var loading = false
    @State private var message: String?
    @State private var generation = 0
    @State private var session = UUID()
    @State private var operation: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss

    private var accounts: [WealthLedger.Account] {
        ledger?.accounts.filter { $0.kind == "CHECKING" && $0.currency == "BRL" } ?? []
    }

    private var selectedAccount: WealthLedger.Account? {
        accounts.first { $0.id == accountID }
    }

    /// O resultado e as decisões só aparecem enquanto versão e conta forem as da consulta atual.
    private var visible: Comparison? {
        guard let ledger, let comparison, comparison.version == ledger.version,
              comparison.accountID == accountID else { return nil }
        return comparison
    }

    var body: some View {
        List {
            Section("Consulta") {
                Text("Use apenas dados fictícios. A comparação consulta o histórico de teste e mantém o PDF no Mac. No modo parcial, somente as linhas selecionadas entram no lote. No integral, classifique cada linha como nova no manifesto ou vinculada a um candidato.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(ledger == nil ? "Consultar histórico de teste" : "Reconsultar") { consult() }
                        .buttonStyle(.bordered)
                        .disabled(loading)
                    if loading {
                        ProgressView().controlSize(.small)
                        Text("Consultando…").foregroundStyle(.secondary)
                    }
                }
                if let ledger {
                    ledgerControls(ledger)
                        .disabled(loading)
                }
                if let message {
                    Label(message, systemImage: "exclamationmark.octagon")
                        .foregroundStyle(Color.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let visible {
                summarySection(visible)
                ForEach(visible.lines, id: \.index) { line in
                    Section {
                        lineContent(line, comparison: visible)
                            .disabled(loading)
                    } header: {
                        Text("Linha \(line.index + 1)")
                    }
                }
            }
            Section {
                Text("Os estados indicam correspondências no histórico consultado. Não confirmam nem excluem lançamentos e não provam duplicidade nem ausência definitiva. Decisões de vínculo e de sem vínculo ficam só nesta janela.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .listStyle(.inset)
        .safeAreaInset(edge: .bottom) {
            HStack {
                if let visible, visible.importMode == .partial, !visible.sourceIDs.isEmpty {
                    batchControls(visible)
                }
                Spacer()
                Button("Fechar") { dismiss() }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.regularMaterial)
        }
        .frame(minWidth: 680, minHeight: 560)
        .onChange(of: accountID) { _, _ in
            comparison = nil
            originConfirmed = false
        }
        .onChange(of: originConfirmed) { _, confirmed in
            if !confirmed { comparison = nil }
        }
        .sheet(item: $preview, onDismiss: { discard() }) { selection in
            PDFImportPanel(repository: repository, draft: selection.draft,
                           accountName: selection.accountName,
                           completeNewCount: selection.mode == .complete ? selection.newCount : nil,
                           completeLinkedCount: selection.mode == .complete ? selection.linkedCount : nil,
                           onImported: onImported)
        }
        .onDisappear { discard() }
    }

    @ViewBuilder private func ledgerControls(_ ledger: WealthLedger) -> some View {
        if ledger.coverageReady != true {
            Label("Histórico incompleto. Resolva as pendências antes de comparar.", systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.warning)
                .fixedSize(horizontal: false, vertical: true)
        } else if accounts.isEmpty {
            Text("Nenhuma conta corrente em BRL no histórico de teste.")
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Picker("Conta corrente em BRL", selection: $accountID) {
                Text("Escolha").tag("")
                ForEach(accounts) { Text($0.name).tag($0.id) }
            }
            Toggle("Confirmo que este PDF é da mesma origem e conta", isOn: $originConfirmed)
                .fixedSize(horizontal: false, vertical: true)
            Text("Comparar consulta o histórico de novo antes de calcular.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Comparar linhas") { compare() }
                .buttonStyle(.bordered)
                .disabled(loading || accountID.isEmpty || !originConfirmed)
        }
    }

    /// Categorias da comparação e contagem das decisões locais.
    private func summarySection(_ comparison: Comparison) -> some View {
        let decisions = comparison.decisions
        let counts = Dictionary(grouping: comparison.lines, by: { $0.status }).mapValues { $0.count }
        return Section("Resumo") {
            Picker("Modo de importação", selection: importModeBinding(comparison.id)) {
                ForEach(ImportMode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
            }
            .pickerStyle(.segmented)
            if comparison.importMode == .partial {
                partialSummary()
            } else {
                completeImportControls(comparison)
            }
            Text("Linhas revisadas: \(comparison.lines.count)")
                .fixedSize(horizontal: false, vertical: true)
            Text("Candidato único: \(counts[.candidate, default: 0]) · Ambíguas: \(counts[.ambiguous, default: 0]) · Descrição diferente: \(counts[.differentDescription, default: 0]) · Sem correspondência: \(counts[.noMatch, default: 0])")
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            if comparison.importMode == .partial {
                Text("Decisões: vinculadas \(decisions.linkedCount) · marcadas sem vínculo \(decisions.distinctCount) · pendentes \(decisions.pendingCount)")
                    .monospacedDigit().fixedSize(horizontal: false, vertical: true)
            } else {
                let missingLinks = comparison.lines.filter { line in
                    guard !line.candidates.isEmpty else { return false }
                    if case .linked = decisions.choice(for: line.index) { return false }
                    return true
                }.count
                Text("Vinculadas: \(decisions.linkedCount) · Candidatos por vincular: \(missingLinks)")
                    .monospacedDigit().fixedSize(horizontal: false, vertical: true)
            }
            Button("Desfazer todas as decisões e limpar manifesto") { resetDecisions() }
                .buttonStyle(.bordered)
                .disabled(loading || (decisions.linkedCount + decisions.distinctCount == 0 && comparison.manifest.isEmpty && comparison.sourceIDs.isEmpty))
        }
    }

    @ViewBuilder private func partialSummary() -> some View {
        Text("Para incluir uma linha sem correspondência, marque sem vínculo e informe o ID estável da operação na origem. Deixe em branco para excluir do lote. Use até 200 IDs únicos, com 1 a 100 letras de A a Z, números ou os sinais _ . : -")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func importModeBinding(_ id: UUID) -> Binding<ImportMode> {
        Binding { comparison?.importMode ?? .partial } set: { value in
            guard !loading, preview == nil, comparison?.id == id else { return }
            comparison?.importMode = value
            comparison?.previewError = nil
            refreshCompleteValidation(comparisonID: id)
        }
    }

    private func completeImportControls(_ selection: Comparison) -> some View {
        let newLines = selection.lines.filter { $0.status == .noMatch && !review.possibleDuplicates.contains($0.index) }
        let model = manifestTemplate(for: newLines)
        let bytes = selection.manifest.lengthOfBytes(using: .utf8)
        return VStack(alignment: .leading, spacing: 8) {
            let missingLinks = selection.lines.filter {
                guard !$0.candidates.isEmpty else { return false }
                if case .linked = selection.decisions.choice(for: $0.index) { return false }
                return true
            }.count
            Text("Importação integral: cada linha deve estar vinculada manualmente a um candidato exclusivo ou constar como nova no manifesto. A lista classifica as novas sem precisar marcá-las como sem vínculo. Limite de 200 novas linhas; IDs estáveis de 1 a 100 caracteres, usando letras, números ou _ . : -.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if missingLinks > 0 {
                Label("Faltam vínculos para \(missingLinks) linhas com candidatos.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.warning)
            }
            Text("Manifesto de novas linhas")
                .font(.headline)
            Text("Uma linha por nova operação: númeroDaLinha;AAAA-MM-DD;valor;ID. Sem cabeçalho. Separe com ponto e vírgula; use duas casas, valor negativo para débito, sem espaços, + ou zeros à esquerda. IDs estáveis: 1 a 100 letras, números ou _ . : -. Máximo 200 novas e 32.768 bytes. Exemplo: 2;2026-04-03;-125.40;origem-002")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextEditor(text: manifestBinding(selection.id))
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 110)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                .accessibilityLabel("Manifesto de novas linhas")
            HStack {
                Button("Preencher modelo de novas linhas") { setManifestModel(model, comparisonID: selection.id) }
                    .buttonStyle(.bordered)
                    .disabled(loading || !selection.manifest.isEmpty || model.isEmpty)
                Text("\(bytes) / 32.768 bytes · IDs ficam em branco")
                    .font(.caption.monospacedDigit()).foregroundStyle(bytes > 32_768 ? Color.warning : Color.secondary)
            }
            if let error = selection.completeError { Text(error).foregroundStyle(Color.warning) }
            if let error = selection.previewError { Text(error).foregroundStyle(Color.warning) }
            Button("Prévia integral") { prepareCompletePreview() }
                .buttonStyle(.borderedProminent)
                .disabled(loading || bytes > 32_768 || !originConfirmed || selection.completeDraft == nil)
        }
    }

    private func manifestBinding(_ id: UUID) -> Binding<String> {
        Binding { comparison?.manifest ?? "" } set: { value in
            guard !loading, preview == nil, comparison?.id == id else { return }
            comparison?.manifest = value
            comparison?.previewError = nil
            refreshCompleteValidation(comparisonID: id)
        }
    }

    private func setManifestModel(_ model: String, comparisonID: UUID) {
        guard !loading, preview == nil, comparison?.id == comparisonID,
              comparison?.manifest.isEmpty == true else { return }
        comparison?.manifest = model
        refreshCompleteValidation(comparisonID: comparisonID)
    }

    private func manifestTemplate(for lines: [PDFReconciliation.Line]) -> String {
        lines.compactMap { line in
            let row = review.rows[line.index]
            guard let date = CivilDay(serverDate: row.date)?.iso,
                  let amount = PDFImport.amountText(row.amount) else { return nil }
            return "\(line.index + 1);\(date);\(amount);"
        }.joined(separator: "\n")
    }

    /// Valida uma única vez após cada alteração relevante. Um manifesto vazio, longo ou
    /// obviamente incompleto não aciona a construção do rascunho integral.
    private func refreshCompleteValidation(comparisonID: UUID) {
        guard let current = comparison, current.id == comparisonID else { return }
        comparison?.completeDraft = nil
        comparison?.completeError = nil
        guard current.importMode == .complete else { return }
        let manifest = current.manifest
        let byteCount = manifest.lengthOfBytes(using: .utf8)
        guard !manifest.isEmpty else {
            comparison?.completeError = "Informe as novas linhas no manifesto."
            return
        }
        guard byteCount <= 32_768 else {
            comparison?.completeError = "O manifesto excede 32.768 bytes."
            return
        }
        let linkedCount = current.decisions.linkedCount
        let manifestLineCount = manifest.split(whereSeparator: \.isNewline).count
        guard manifestLineCount <= 200 else {
            comparison?.completeError = "O manifesto pode conter no máximo 200 novas linhas."
            return
        }
        guard manifestLineCount > 0, linkedCount + manifestLineCount == current.lines.count else {
            comparison?.completeError = "Manifesto incompleto: classifique as novas linhas e vincule cada linha restante a um candidato."
            return
        }
        guard let ledger, let account = selectedAccount else {
            comparison?.completeError = "Consulte e escolha uma conta corrente em BRL antes da prévia integral."
            return
        }
        do {
            comparison?.completeDraft = try PDFCompleteImport.make(review: review, decisions: current.decisions,
                                                                   ledger: ledger, accountID: account.id,
                                                                   manifest: manifest)
        } catch {
            comparison?.completeError = "Manifesto inválido. Confira linha, data, valor, ID e vínculos exclusivos."
        }
    }

    @ViewBuilder private func lineContent(_ line: PDFReconciliation.Line, comparison: Comparison) -> some View {
        let row = review.rows[line.index]
        let choice = comparison.decisions.choice(for: line.index)
        let total = line.candidates.count
        let page = currentPage(line: line.index, total: total, in: comparison)
        let start = page * pageSize
        let end = min(start + pageSize, total)
        VStack(alignment: .leading, spacing: 6) {
            Text("Página \(row.page) · \(CivilDate.display(row.date) ?? row.date) · \(Money(row.amount).formatted("BRL"))")
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            Text(row.description)
                .fixedSize(horizontal: false, vertical: true)
            Label(title(line.status), systemImage: symbol(line.status))
                .fixedSize(horizontal: false, vertical: true)
            Text("Decisão: \(decisionText(choice, line: line))")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            if comparison.importMode == .partial {
                HStack {
                    Button("Marcar sem vínculo local") { decide(.distinct, for: line.index) }
                        .buttonStyle(.bordered)
                        .disabled(loading || choice == .distinct)
                    Button("Deixar pendente") { decide(.pending, for: line.index) }
                        .buttonStyle(.bordered)
                        .disabled(loading || choice == .pending)
                }
                Text("Marcar sem vínculo não cria lançamento nem afirma que a linha é nova.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if choice == .distinct {
                if line.status != .noMatch {
                    Text("Há candidatos no histórico. Esta linha fica fora do lote.")
                } else if review.possibleDuplicates.contains(line.index) {
                    Text("Outra linha do PDF tem a mesma data e valor. Ambas ficam fora do lote.")
                } else if comparison.importMode == .partial, let asOf = ledger?.asOf, row.date <= asOf {
                    TextField("ID de origem da operação", text: sourceID(for: line.index, comparisonID: comparison.id))
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("ID de origem da linha \(line.index + 1)")
                    if let id = comparison.sourceIDs[line.index] {
                        if id.wholeMatch(of: /[a-zA-Z0-9_.:-]{1,100}/) == nil {
                            Text("Use de 1 a 100 caracteres (A–Z, a–z, 0–9, _ . : -), sem espaços.")
                                .foregroundStyle(Color.warning)
                        } else if comparison.sourceIDs.contains(where: { $0.key != line.index && $0.value == id }) {
                            Text("Este ID já está em outra linha. Confira a identificação na origem.")
                                .foregroundStyle(Color.warning)
                        }
                    }
                } else if comparison.importMode == .partial {
                    Text("Data posterior ao histórico de teste. Esta linha fica fora do lote.")
                }
            }
            if total > pageSize {
                pager(line: line.index, page: page, start: start, end: end, total: total)
            }
            ForEach(start..<end, id: \.self) { offset in
                candidateRow(line.candidates[offset], ordinal: offset + 1, of: total,
                             line: line, decisions: comparison.decisions)
            }
        }
    }

    private func sourceID(for index: Int, comparisonID: UUID) -> Binding<String> {
        Binding {
            comparison?.sourceIDs[index] ?? ""
        } set: { value in
            guard !loading, preview == nil, comparison?.id == comparisonID,
                  comparison?.decisions.choice(for: index) == .distinct else { return }
            comparison?.sourceIDs[index] = value.isEmpty ? nil : value
            comparison?.previewError = nil
        }
    }

    private func batchControls(_ selection: Comparison) -> some View {
        let ids = selection.sourceIDs.values
        let valid = ids.count <= 200 && Set(ids).count == ids.count &&
            ids.allSatisfy { $0.wholeMatch(of: /[a-zA-Z0-9_.:-]{1,100}/) != nil }
        return HStack {
            VStack(alignment: .leading) {
                Text("Selecionadas: \(ids.count) · Fora do lote: \(selection.lines.count - ids.count)")
                    .monospacedDigit()
                if !valid {
                    Text("Confira os IDs. Limite de 200 linhas com IDs válidos e únicos.")
                        .foregroundStyle(Color.warning)
                } else if let error = selection.previewError {
                    Text(error).foregroundStyle(Color.warning)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Button("Prévia local do lote") { preparePreview() }
                .buttonStyle(.borderedProminent)
                .disabled(loading || !valid)
        }
    }

    private func preparePreview() {
        guard !loading, originConfirmed, let visible, visible.importMode == .partial,
              let ledger, let account = selectedAccount,
              !visible.sourceIDs.isEmpty else { return }
        do {
            let draft = try PDFImport.make(review: review, decisions: visible.decisions, ledger: ledger,
                                           accountID: account.id, sourceIDs: visible.sourceIDs)
            preview = LocalPreview(draft: draft, accountName: account.name, mode: .partial,
                                   newCount: draft.rows.count, linkedCount: 0)
        } catch {
            comparison?.previewError = "Confira datas, descrições, valores e IDs das linhas selecionadas."
        }
    }

    private func prepareCompletePreview() {
        guard !loading, originConfirmed, let visible, visible.importMode == .complete,
              let draft = visible.completeDraft, let account = selectedAccount else { return }
        preview = LocalPreview(draft: draft, accountName: account.name, mode: .complete,
                               newCount: draft.rows.count, linkedCount: visible.decisions.linkedCount)
    }

    private func pager(line: Int, page: Int, start: Int, end: Int, total: Int) -> some View {
        let last = pageCount(total) - 1
        return VStack(alignment: .leading, spacing: 6) {
            Text("Candidatos \(start + 1) a \(end) de \(total)")
                .font(.callout)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Anteriores") { turnPage(line: line, to: page - 1) }
                    .buttonStyle(.bordered)
                    .disabled(loading || page == 0)
                Button("Próximos") { turnPage(line: line, to: page + 1) }
                    .buttonStyle(.bordered)
                    .disabled(loading || page >= last)
            }
        }
    }

    private func candidateRow(_ entry: WealthLedger.Entry, ordinal: Int, of total: Int,
                              line: PDFReconciliation.Line, decisions: PDFDecisions) -> some View {
        let holder = decisions.owner(of: entry.id)
        let linkedHere = decisions.choice(for: line.index) == .linked(entry.id)
        let blocked = holder != nil && holder != line.index
        let debit = entry.from == accountID
        let day = CivilDay(serverDate: entry.date).flatMap { CivilDate.display($0.iso) } ?? entry.date
        let impact = debit ? -entry.amount.value : entry.amount.value - entry.interest.value
        return VStack(alignment: .leading, spacing: 4) {
            Text("Candidato \(ordinal) de \(total): \(day) · \(entry.kind)")
                .fixedSize(horizontal: false, vertical: true)
            Text(entry.description)
                .fixedSize(horizontal: false, vertical: true)
            Text("Impacto na conta escolhida: \(Money(impact).formatted("BRL")). \(debit ? "Débito pelo valor integral." : "Crédito líquido de juros.")")
                .monospacedDigit()
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            if linkedHere {
                Label("Vinculado a esta linha", systemImage: "link")
            } else if let holder, blocked {
                Text("Indisponível: já vinculado à linha \(holder + 1). Desfaça essa decisão antes.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(linkedHere ? "Desfazer vínculo do candidato \(ordinal)" : "Vincular ao candidato \(ordinal)") {
                decide(linkedHere ? .pending : .linked(entry.id), for: line.index)
            }
            .buttonStyle(.bordered)
            .disabled(loading || blocked)
            .accessibilityLabel(linkedHere ? "Desfazer vínculo do candidato \(ordinal) da linha \(line.index + 1)"
                                           : "Vincular ao candidato \(ordinal) da linha \(line.index + 1)")
        }
        .padding(.leading, 8)
    }

    private func pageCount(_ total: Int) -> Int {
        max(1, (total + pageSize - 1) / pageSize)
    }

    private func currentPage(line: Int, total: Int, in comparison: Comparison) -> Int {
        min(comparison.candidatePages[line] ?? 0, pageCount(total) - 1)
    }

    private func turnPage(line: Int, to page: Int) {
        guard !loading, let total = comparison?.lines[line].candidates.count else { return }
        comparison?.candidatePages[line] = min(max(page, 0), pageCount(total) - 1)
    }

    /// Mostra o ordinal do candidato escolhido, mesmo quando ele está em outra página.
    private func decisionText(_ choice: PDFDecisions.Choice, line: PDFReconciliation.Line) -> String {
        switch choice {
        case .pending:
            return line.candidates.isEmpty ? "pendente, sem candidato" : "pendente"
        case .distinct:
            return "marcada sem vínculo local"
        case .linked(let entryID):
            guard let position = line.candidates.firstIndex(where: { $0.id == entryID }) else {
                return "vinculada a um candidato desta linha"
            }
            return "vinculada ao candidato \(position + 1) de \(line.candidates.count)"
        }
    }

    private func title(_ status: PDFReconciliation.Status) -> String {
        switch status {
        case .noMatch: return "Sem lançamento correspondente no histórico consultado"
        case .candidate: return "Candidato único com a mesma descrição"
        case .ambiguous: return "Ambígua: mais de um candidato ou disputa entre linhas"
        case .differentDescription: return "Data e valor coincidem; descrição diferente"
        }
    }

    private func symbol(_ status: PDFReconciliation.Status) -> String {
        switch status {
        case .noMatch: return "minus.circle"
        case .candidate: return "checkmark.circle"
        case .ambiguous: return "questionmark.circle"
        case .differentDescription: return "exclamationmark.circle"
        }
    }

    /// Cancela o trabalho em curso e limpa todo o estado, inclusive decisões e páginas. Respostas tardias são ignoradas.
    private func discard() {
        operation?.cancel()
        operation = nil
        generation += 1
        session = UUID()
        loading = false
        preview = nil
        ledger = nil
        accountID = ""
        originConfirmed = false
        comparison = nil
        message = nil
    }

    private func decide(_ choice: PDFDecisions.Choice, for index: Int) {
        guard !loading, comparison != nil else { return }
        do {
            try comparison?.decisions.set(choice, for: index)
            comparison?.sourceIDs[index] = nil
            comparison?.previewError = nil
            message = nil
            if let id = comparison?.id { refreshCompleteValidation(comparisonID: id) }
        } catch {
            message = "Esta escolha não pode ser aplicada. Confira se o candidato já está em outra linha."
        }
    }

    private func resetDecisions() {
        guard !loading, comparison != nil else { return }
        comparison?.decisions.reset()
        comparison?.sourceIDs.removeAll()
        comparison?.manifest = ""
        comparison?.completeDraft = nil
        comparison?.completeError = nil
        comparison?.previewError = nil
        message = nil
    }

    private func consult() {
        discard()
        loading = true
        let current = generation
        let token = session
        operation = Task {
            defer { if current == generation { loading = false } }
            do {
                let latest = try await repository.pdfTestHistory()
                try Task.checkCancellation()
                guard current == generation, token == session else { return }
                ledger = latest
            } catch {
                guard current == generation, token == session, !(error is CancellationError) else { return }
                discard()
                message = "Não foi possível consultar o histórico de teste. Nada foi gravado."
            }
        }
    }

    /// Limpa o resultado e as decisões, consulta o histórico de novo e calcula só sobre o retorno novo.
    /// Se versão, data de referência, cobertura ou conta mudarem, descarta tudo e pede nova consulta.
    private func compare() {
        guard !loading, let previous = ledger, previous.coverageReady == true,
              let account = selectedAccount, originConfirmed else { return }
        let pin = AccountPin(account)
        let version = previous.version
        let asOf = previous.asOf
        comparison = nil
        message = nil
        operation?.cancel()
        generation += 1
        let current = generation
        let token = session
        loading = true
        operation = Task {
            defer { if current == generation { loading = false } }
            do {
                let fresh = try await repository.pdfTestHistory()
                try Task.checkCancellation()
                guard current == generation, token == session else { return }
                guard fresh.coverageReady == true, fresh.version == version, fresh.asOf == asOf,
                      let again = fresh.accounts.first(where: { $0.id == pin.id }),
                      AccountPin(again) == pin else {
                    discard()
                    message = "O histórico de teste mudou ou perdeu cobertura. Consulte novamente."
                    return
                }
                let lines = try PDFReconciliation.compare(review: review, ledger: fresh, accountID: pin.id)
                let decisions = try PDFDecisions(lines: lines)
                ledger = fresh
                comparison = Comparison(version: fresh.version, accountID: pin.id, lines: lines, decisions: decisions)
                message = nil
            } catch {
                guard current == generation, token == session, !(error is CancellationError) else { return }
                discard()
                message = "Não foi possível comparar com o histórico atual. Consulte novamente."
            }
        }
    }
}
#endif
