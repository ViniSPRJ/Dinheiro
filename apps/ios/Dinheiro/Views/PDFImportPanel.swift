#if os(macOS)
import SwiftUI

/// Envio de teste de um lote do PDF. Com `draft`, mostra a revisão local e pede consentimento antes da prévia.
/// Com `draft` nil, recupera só a pendência de teste do PDF. Gravar exige um segundo consentimento após a prévia assinada.
/// Depois do envio, falha, tempo esgotado ou resposta inválida deixam o resultado incerto: só o recibo é consultado, sem reenvio.
struct PDFImportPanel: View {
    private static let testSource = "santander-pdf-test"
    let repository: FinanceRepository
    let draft: BankImportDraft?
    let accountName: String
    var completeNewCount: Int? = nil
    var completeLinkedCount: Int? = nil
    let onImported: @MainActor () -> Void

    private enum Phase {
        case loading, failed(String)
        case reviewing(BankImportDraft), sending(BankImportDraft)
        case previewed(BankImportDraft, BankImportResult)
        case confirming, uncertain(BankImportDraft, String, String?)
        case done(BankImportDraft, BankImportResult)
    }
    private struct Unexpected: LocalizedError { var errorDescription: String? { "Resposta inesperada do servidor." } }
    private static let labels = ["new": "Nova", "duplicate": "Repetida", "conflict": "Conflito", "review": "Conferir", "imported": "Importada"]
    private static let previewStatuses: Set<String> = ["new", "duplicate", "conflict", "review"]
    private static let finalStatuses: Set<String> = ["imported", "duplicate"]

    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.loading
    @State private var sourceConsent = false
    @State private var writeConsent = false
    @State private var reversing = false
    @State private var reverted = false
    /// Verdadeiro após falha de reversão: o estado do lote fica incerto até o recibo confirmar.
    @State private var reversalUncertain = false
    @State private var confirmReversal = false
    @State private var confirmClose = false
    @State private var message: String?
    @State private var job: Task<Void, Never>?
    /// Metadados integrais pertencem somente ao rascunho escolhido, nunca a uma pendência recuperada.
    @State private var selectedCompleteDraft = false
    @State private var selectedDraft = false

    private var isBusy: Bool { job != nil }

    /// Fechar fica bloqueado durante gravação ou reversão. Nenhum desses casos cancela a tarefa.
    private var isWriting: Bool {
        if reversing { return true }
        if case .confirming = phase { return true }
        return false
    }

    /// Recibo gravado e ainda não revertido: fechar exige confirmação, porque a reversão some com a janela.
    private var awaitingCloseDecision: Bool {
        if case .done = phase { return !reverted }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Importação de teste").font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    content
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(maxHeight: .infinity)
            if let message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Fechar") { requestClose() }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
                    .disabled(isWriting || isBusy)
                    .confirmationDialog("Fechar o recibo sem reverter?", isPresented: $confirmClose, titleVisibility: .visible) {
                        Button("Fechar recibo") { dismiss() }
                        Button("Continuar aqui", role: .cancel) {}
                    } message: {
                        Text("A opção de reverter este lote só fica disponível nesta janela. Depois de fechar, este recibo não oferece reversão nesta sessão.")
                    }
                Spacer()
                actions
            }
        }
        .padding(20)
        .frame(width: 680, height: 620)
        .interactiveDismissDisabled(isWriting || isBusy || awaitingCloseDecision)
        .task { await start() }
        .onDisappear { if !isWriting { job?.cancel() } }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading:
            ProgressView("Verificando lotes pendentes…")
        case .failed(let text):
            Text(text)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .reviewing(let draft):
            header(draft)
            Toggle("Confirmo que todos os dados são fictícios e que os IDs de origem são estáveis.", isOn: $sourceConsent)
                .fixedSize(horizontal: false, vertical: true)
            rows(draft, nil)
        case .sending:
            ProgressView("Consultando prévia de teste…")
        case .previewed(let draft, let result):
            Text("Prévia assinada · \(resultSummary(result))")
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            if selectedCompleteDraft { completeTotals(draft, result: result, confirmed: false, reverted: false) }
            header(draft)
            if canConfirm(result) {
                Toggle("Confirmo gravar \(count(result, "new")) \(count(result, "new") == 1 ? "lançamento novo" : "lançamentos novos") em \(selectedDraft ? accountName : "a conta do lote") como teste\(selectedCompleteDraft ? " (\(completeLinkedCount ?? 0) vinculadas no PDF)" : "")", isOn: $writeConsent)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Gravação indisponível: há conflitos, linhas a conferir ou nada novo.")
                    .foregroundStyle(Color.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            rows(draft, result)
        case .confirming:
            ProgressView("Gravando… não feche esta janela.")
        case .uncertain(_, let batchId, let note):
            Text("Não foi possível confirmar o resultado. A gravação pode ter ocorrido. Consulte o recibo; não há reenvio automático.")
                .fixedSize(horizontal: false, vertical: true)
            Text("Lote \(batchId)")
                .textSelection(.enabled)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let note {
                Text(note)
                    .foregroundStyle(Color.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .done(let draft, let result):
            Text(reverted ? "Lote revertido" : reversalUncertain ? "Estado da reversão incerto" : "Gravação confirmada · \(resultSummary(result))")
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Text("Recibo do lote \(result.batchId)")
                .textSelection(.enabled)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if selectedCompleteDraft { completeTotals(draft, result: result, confirmed: !reverted, reverted: reverted) }
            header(draft)
            if !reverted {
                Text("A opção de reverter este lote só fica disponível nesta janela. Antes de fechar, confirme se o lote deve permanecer gravado.")
                    .foregroundStyle(Color.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            rows(draft, result)
        }
    }

    @ViewBuilder private var actions: some View {
        switch phase {
        case .reviewing(let draft):
            Button("Enviar para prévia de teste") { preview(draft) }
                .buttonStyle(.borderedProminent)
                .disabled(!sourceConsent || isBusy)
        case .previewed(let draft, let result):
            Button("Voltar") {
                writeConsent = false
                message = nil
                phase = .reviewing(draft)
            }
            .buttonStyle(.bordered)
            .disabled(isBusy)
            Button("Gravar lote de teste") { confirm(draft, batchId: result.batchId) }
                .buttonStyle(.borderedProminent)
                .disabled(!writeConsent || !canConfirm(result) || isBusy)
        case .uncertain(let draft, let batchId, _):
            Button("Consultar recibo") { receipt(draft, batchId: batchId) }
                .buttonStyle(.borderedProminent)
                .disabled(isBusy)
        case .done(let draft, let original):
            if !reverted {
                if reversalUncertain {
                    Button("Consultar recibo") { checkReversal(batchId: original.batchId) }
                        .buttonStyle(.bordered)
                        .disabled(isBusy)
                }
                Button("Reverter lote…") { confirmReversal = true }
                    .buttonStyle(.bordered)
                    .disabled(isBusy)
                    .confirmationDialog("Reverter este lote de teste?", isPresented: $confirmReversal, titleVisibility: .visible) {
                        Button("Reverter lote", role: .destructive) { reverse(draft, original) }
                        Button("Cancelar", role: .cancel) {}
                    } message: {
                        Text("O servidor de teste vai desfazer este lote. Se a reversão falhar, o estado fica incerto e você pode consultar o recibo.")
                    }
            }
        case .loading, .failed, .sending, .confirming:
            EmptyView()
        }
    }

    /// Conta, versão do histórico e totais das linhas selecionadas. Nada além do lote escolhido é listado.
    private func header(_ draft: BankImportDraft) -> some View {
        let amounts = draft.rows.map { Decimal(string: $0.amount) ?? 0 }
        let credits = amounts.filter { $0 > 0 }.reduce(Decimal.zero, +)
        let debits = amounts.filter { $0 < 0 }.reduce(Decimal.zero, +)
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(selectedDraft ? accountName : "Lote PDF recuperado") · \(draft.currency) · \(draft.rows.count) \(draft.rows.count == 1 ? "linha" : "linhas")")
                .bold()
                .fixedSize(horizontal: false, vertical: true)
            Text(selectedCompleteDraft ? "Manifesto integral validado localmente. Linhas vinculadas são conciliadas e não enviadas neste lote." : "Somente linhas selecionadas entram neste lote. As demais linhas do PDF ficam fora.")
                .fixedSize(horizontal: false, vertical: true)
            Text("Versão do histórico: \(draft.pdfVersion ?? "não informada")")
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Text("Créditos \(Money(credits).formatted("BRL")) · Débitos \(Money(debits).formatted("BRL")) · Líquido \(Money(credits + debits).formatted("BRL"))")
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            Text("Só os dados normalizados destas linhas e os identificadores seguem ao servidor de teste. O PDF não é enviado.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func completeTotals(_ draft: BankImportDraft, result: BankImportResult,
                                confirmed: Bool, reverted: Bool) -> some View {
        let classifiedNew = completeNewCount ?? draft.rows.count
        let linked = completeLinkedCount ?? 0
        let label: String
        if reverted {
            label = "Lote revertido"
        } else if confirmed {
            label = "Novas confirmadas no recibo: \(count(result, "imported"))"
        } else {
            label = "Novas na prévia do servidor: \(count(result, "new"))"
        }
        return Text("\(label) · Novas no manifesto: \(classifiedNew) · Vinculadas no PDF: \(linked)")
            .font(.headline.monospacedDigit())
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Uma entrada por linha enviada, na ordem do lote. Textos quebram linha em vez de truncar.
    private func rows(_ draft: BankImportDraft, _ result: BankImportResult?) -> some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(Array(draft.rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { Divider() }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(CivilDate.display(row.date) ?? row.date).monospacedDigit()
                        Spacer()
                        Text("\(row.amount) \(draft.currency)").monospacedDigit()
                        if let result, index < result.rows.count {
                            Text(label(result.rows[index].status))
                                .bold()
                                .frame(width: 84, alignment: .trailing)
                        }
                    }
                    Text(row.description)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("ID de origem: \(row.sourceId)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Após reversão confirmada, linhas gravadas aparecem como revertidas.
    private func label(_ status: String) -> String {
        if reverted && status == "imported" { return "Revertida" }
        return Self.labels[status] ?? status
    }

    private func count(_ result: BankImportResult, _ status: String) -> Int {
        result.rows.filter { $0.status == status }.count
    }

    private func resultSummary(_ result: BankImportResult) -> String {
        ["new", "imported", "duplicate", "review", "conflict"].filter { count(result, $0) > 0 }
            .map { "\(Self.labels[$0] ?? $0): \(count(result, $0))" }
            .joined(separator: " · ")
    }

    private func canConfirm(_ result: BankImportResult) -> Bool {
        count(result, "new") > 0 && count(result, "conflict") + count(result, "review") == 0
    }

    /// Uma linha por linha enviada, na mesma ordem, com lote de 64 hexadecimais.
    private static func valid(_ result: BankImportResult, _ draft: BankImportDraft, _ allowed: Set<String>) -> Bool {
        result.batchId.wholeMatch(of: /[0-9a-f]{64}/) != nil && result.rows.count == draft.rows.count &&
            result.rows.allSatisfy { allowed.contains($0.status) && ($0.status != "imported" || $0.transactionId != nil) }
    }

    private static func text(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "Não foi possível concluir. Tente de novo."
    }

    private func requestClose() {
        if awaitingCloseDecision {
            confirmClose = true
        } else {
            dismiss()
        }
    }

    /// Verifica a pendência antes de qualquer ação. Pendência comum não é tratada aqui.
    private func start() async {
        selectedDraft = false
        selectedCompleteDraft = false
        do {
            if let pending = try await repository.pendingImport() {
                phase = pending.draft.source == Self.testSource
                    ? .uncertain(pending.draft, pending.batchId, nil)
                    : .failed("Há outra importação pendente. Resolva-a na importação comum antes de enviar o PDF.")
                return
            }
        } catch {
            phase = .failed(Self.text(error))
            return
        }
        if let draft, draft.source == Self.testSource {
            selectedDraft = true
            selectedCompleteDraft = completeNewCount != nil && completeLinkedCount != nil
            phase = .reviewing(draft)
        } else {
            phase = .failed("Nenhum envio de teste do PDF está disponível.")
        }
    }

    private func preview(_ draft: BankImportDraft) {
        guard job == nil, sourceConsent, draft.source == Self.testSource else { return }
        writeConsent = false
        message = nil
        phase = .sending(draft)
        job = Task {
            defer { job = nil }
            do {
                let result = try await repository.previewImport(draft)
                try Task.checkCancellation()
                guard !result.confirmed, Self.valid(result, draft, Self.previewStatuses) else { throw Unexpected() }
                phase = .previewed(draft, result)
            } catch API.ImportFailure.pending {
                await start()
            } catch {
                guard !Task.isCancelled else { return }
                message = Self.text(error)
                phase = .reviewing(draft)
            }
        }
    }

    private func confirm(_ draft: BankImportDraft, batchId: String) {
        guard job == nil, writeConsent, draft.source == Self.testSource else { return }
        message = nil
        phase = .confirming
        job = Task {
            defer { job = nil }
            do {
                let result = try await repository.confirmImport(draft, batchId: batchId)
                guard result.confirmed, result.batchId == batchId, Self.valid(result, draft, Self.finalStatuses) else {
                    throw Unexpected()
                }
                await finish(draft, result)
            } catch API.ImportFailure.rejected {
                writeConsent = false
                message = "Gravação recusada pelo servidor. Refaça a prévia."
                phase = .reviewing(draft)
            } catch API.ImportFailure.pending {
                await start()
            } catch {
                // Depois do envio, qualquer falha ou tempo esgotado deixa o resultado incerto. Não há reenvio.
                phase = .uncertain(draft, batchId, Self.text(error))
            }
        }
    }

    private func receipt(_ draft: BankImportDraft, batchId: String) {
        guard job == nil else { return }
        message = nil
        job = Task {
            defer { job = nil }
            do {
                let result = try await repository.importReceipt(batchId)
                guard result.batchId == batchId else { throw Unexpected() }
                if result.confirmed {
                    guard Self.valid(result, draft, Self.finalStatuses) else { throw Unexpected() }
                    await finish(draft, result)
                } else {
                    guard result.rows.isEmpty else { throw Unexpected() }
                    await repository.acknowledgeImport(batchId)
                    phase = .failed("Lote cancelado sem gravação de lançamentos. Refaça a prévia.")
                }
            } catch {
                guard !Task.isCancelled else { return }
                message = Self.text(error)
            }
        }
    }

    /// Reverte o lote gravado. Falha deixa o estado explicitamente incerto e permite consultar o recibo ou tentar de novo.
    private func reverse(_ draft: BankImportDraft, _ original: BankImportResult) {
        guard job == nil, !reverted, draft.source == Self.testSource,
              original.batchId.wholeMatch(of: /[a-f0-9]{64}/) != nil else { return }
        message = nil
        reversing = true
        job = Task {
            defer {
                job = nil
                reversing = false
            }
            do {
                let result = try await repository.reversePDFImport(draft, receipt: original)
                // Sucesso exige o mesmo lote e as mesmas linhas do recibo confirmado original.
                guard result.batchId == original.batchId, result.reversed == true, result.rows == original.rows else {
                    throw Unexpected()
                }
                reverted = true
                reversalUncertain = false
                onImported()
            } catch {
                reversalUncertain = true
                message = "Reversão não confirmada: o estado do lote está incerto. Não presuma que ele foi revertido nem que continua gravado. Consulte o recibo antes de tentar de novo."
            }
        }
    }

    /// Consulta o recibo depois de uma reversão incerta. Só o recibo define se o lote foi revertido.
    /// Usa o rascunho atual e compara as linhas com o recibo confirmado original.
    private func checkReversal(batchId: String) {
        guard job == nil, !reverted, case .done(let draft, let original) = phase else { return }
        message = nil
        job = Task {
            defer { job = nil }
            do {
                let receipt = try await repository.pdfReceipt(draft, batchId: batchId)
                guard receipt.batchId == batchId else { throw Unexpected() }
                guard receipt.rows == original.rows else {
                    message = "O recibo não confere com o lote gravado. O estado segue incerto; não tente reverter sem conferir."
                    return
                }
                if receipt.reversed == true {
                    reverted = true
                    reversalUncertain = false
                    onImported()
                } else {
                    message = "O recibo ainda não mostra a reversão. Não presuma que o lote foi revertido; você pode tentar de novo."
                }
            } catch {
                guard !Task.isCancelled else { return }
                message = "Não foi possível consultar o recibo. O estado do lote segue incerto."
            }
        }
    }

    private func finish(_ draft: BankImportDraft, _ result: BankImportResult) async {
        await repository.acknowledgeImport(result.batchId)
        reverted = result.reversed == true
        phase = .done(draft, result)
        onImported()
    }
}
#endif
