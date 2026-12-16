#if os(macOS)
import SwiftUI

/// Importa uma prévia local para uma conta real. Nada chega ao servidor antes da revisão;
/// a gravação exige confirmação explícita e, se o resultado ficar incerto, só o recibo é consultado.
struct BankImportPanel: View {
    private static let reservedPDFSource = "santander-pdf-test"
    let repository: FinanceRepository
    let report: StatementCSV.Report?
    let onImported: @MainActor () -> Void
    private enum Phase {
        case loading, choosing, failed(String)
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
    @State private var accounts: [AccountsDTO.Account] = []
    @State private var accountId: String?
    @State private var newName = ""
    @State private var opening = ""
    @State private var confirmAccount = false
    @State private var creating = false
    @State private var source = ""
    @State private var agreed = false
    @State private var message: String?
    @State private var job: Task<Void, Never>?
    @State private var recoveringPDFImport = false
    private var currency: String? { guard let report else { return nil }; let codes = Set(report.credits.keys).union(report.debits.keys); return codes.count == 1 ? codes.first : nil }
    var body: some View {
        Group {
            if recoveringPDFImport {
                PDFImportPanel(repository: repository, draft: nil, accountName: "Conta do lote de teste", onImported: onImported)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Importar extrato").font(.title2.bold())
                    VStack(alignment: .leading, spacing: 10) { content }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    if let message { Label(message, systemImage: "exclamationmark.triangle").foregroundColor(.danger) }
                    HStack {
                        Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction).disabled(isConfirming)
                        Spacer()
                        actions
                    }
                }
                .padding(20).frame(width: 640, height: 520)
                .background(Color.bg).foregroundColor(.text)
            }
        }
        .interactiveDismissDisabled(isConfirming)
        .task { await loadAccounts() }
        .onDisappear { job?.cancel(); job = nil }
    }
    private var isConfirming: Bool { if case .confirming = phase { return true }; return creating }
    @ViewBuilder private var content: some View {
        switch phase {
        case .loading: ProgressView("Carregando contas…")
        case .failed(let text): Text(text).foregroundColor(.muted)
        case .choosing:
            Picker("Conta de destino", selection: $accountId) {
                Text("Escolha uma conta").tag(String?.none)
                ForEach(accounts) { Text("\($0.name) · \($0.currency)").tag(Optional($0.id)) }
            }
            TextField("Código da origem, por exemplo banco-a", text: $source)
            Text("Use sempre o mesmo código para o mesmo emissor. Use até 48 letras minúsculas sem acento, números, ponto, hífen ou sublinhado. Não inclua dados pessoais.")
                .font(.caption).foregroundColor(.muted)
            if accounts.isEmpty, let currency {
                Divider()
                Text("Nenhuma conta ativa em \(currency). Crie a primeira conta corrente de teste.")
                TextField("Nome da conta", text: $newName)
                TextField("Saldo antes do primeiro lançamento, por exemplo 10,00", text: $opening)
                Button("Criar conta corrente…") { confirmAccount = true }
                    .disabled(cleanName.isEmpty || cleanName.utf16.count > 100 || BankBalance.amount(opening) == nil || creating)
                    .alert("Criar \(cleanName) com saldo de \(currency) \(opening)?", isPresented: $confirmAccount) {
                        Button("Cancelar", role: .cancel) {}
                        Button("Criar conta") { createAccount(currency) }
                    } message: {
                        Text("A conta será salva no servidor mesmo se você cancelar a importação.")
                    }
            }
        case .reviewing(let draft):
            Text("\(accountName(draft)) · \(draft.currency) · Origem \(draft.source)").bold()
            Text("Revise as \(draft.rows.count) linhas. Enviar gera só uma prévia no servidor, sem gravar.").foregroundColor(.muted)
            rows(draft, nil)
        case .sending: ProgressView("Consultando prévia autenticada…")
        case .previewed(let draft, let result):
            Text(summary(result)).font(.headline)
            rows(draft, result)
            if canConfirm(result) {
                Toggle("Confirmo importar \(count(result, "new")) lançamentos novos em \(accountName(draft)) · \(draft.source)", isOn: $agreed)
            } else {
                Text("Importação indisponível: há conflitos, linhas a conferir ou nada novo.").foregroundColor(.warning)
            }
        case .confirming: ProgressView("Importando… não feche esta janela.")
        case .uncertain(_, let batchId, let note):
            Text("Não foi possível confirmar o resultado. A importação pode ter ocorrido. Consulte o recibo. Se o lote ainda não foi gravado, a consulta cancela esse lote e impede uma gravação tardia.")
            Text("Lote \(batchId)").textSelection(.enabled).font(.caption.monospaced()).foregroundColor(.muted)
            if let note { Text(note).foregroundColor(.warning) }
        case .done(let draft, let result):
            Text("Importação confirmada · \(summary(result))").font(.headline).foregroundColor(.success)
            rows(draft, result)
        }
    }
    @ViewBuilder private var actions: some View {
        switch phase {
        case .choosing:
            Button("Revisar") { review() }.buttonStyle(.borderedProminent).disabled(accountId == nil || source == Self.reservedPDFSource || source.wholeMatch(of: /[a-z0-9_.-]{1,48}/) == nil)
        case .reviewing(let draft):
            Button("Voltar para corrigir") { dismiss() }
            Button("Trocar conta") { back() }
            Button("Enviar para prévia") { preview(draft) }.buttonStyle(.borderedProminent)
        case .previewed(let draft, let result):
            Button("Voltar para corrigir") { dismiss() }
            Button("Trocar conta") { back() }
            Button("Importar") { confirm(draft, batchId: result.batchId) }
                .buttonStyle(.borderedProminent).disabled(!agreed || !canConfirm(result))
        case .uncertain(let draft, let batchId, _):
            Button("Consultar recibo") { receipt(draft, batchId: batchId) }.buttonStyle(.borderedProminent).disabled(job != nil)
        default: EmptyView()
        }
    }
    private func rows(_ draft: BankImportDraft, _ result: BankImportResult?) -> some View {
        List(Array(draft.rows.enumerated()), id: \.offset) { index, row in
            HStack {
                Text("Linha \(index + 2)").font(.caption)
                Text(row.date).monospacedDigit(); Text(row.description).lineLimit(2).help(row.description)
                Spacer()
                Text("\(row.amount) \(draft.currency)").monospacedDigit()
                if let status = result?.rows[index].status {
                    Text(Self.labels[status] ?? status).bold().frame(width: 76, alignment: .trailing)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .scrollContentBackground(.hidden)
    }
    private func count(_ result: BankImportResult, _ status: String) -> Int { result.rows.filter { $0.status == status }.count }
    private func summary(_ result: BankImportResult) -> String {
        ["new", "imported", "duplicate", "review", "conflict"].filter { count(result, $0) > 0 }
            .map { "\(Self.labels[$0] ?? $0): \(count(result, $0))" }.joined(separator: " · ")
    }
    private func canConfirm(_ result: BankImportResult) -> Bool { count(result, "new") > 0 && count(result, "conflict") + count(result, "review") == 0 }
    private func accountName(_ draft: BankImportDraft) -> String { accounts.first { $0.id == draft.accountId }?.name ?? "conta escolhida" }
    private static func text(_ error: Error) -> String { (error as? LocalizedError)?.errorDescription ?? "Não foi possível concluir. Tente de novo." }
    /// Uma linha por linha enviada, na mesma ordem, com lote de 64 hexadecimais.
    private static func valid(_ result: BankImportResult, _ draft: BankImportDraft, _ allowed: Set<String>) -> Bool {
        result.batchId.wholeMatch(of: /[0-9a-f]{64}/) != nil && result.rows.count == draft.rows.count &&
            result.rows.allSatisfy { allowed.contains($0.status) && ($0.status != "imported" || $0.transactionId != nil) }
    }
    private var cleanName: String { newName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func createAccount(_ currency: String) {
        guard job == nil, let amount = BankBalance.amount(opening) else { return }
        let name = cleanName
        creating = true
        phase = .loading
        job = Task {
            defer { creating = false; job = nil }
            do {
                try await repository.createCheckingAccount(name: name, currency: currency, opening: amount)
                try Task.checkCancellation()
                await loadAccounts()
            } catch {
                phase = .failed("Não foi possível confirmar a criação. Confira a lista de contas antes de tentar novamente.")
            }
        }
    }

    private func loadAccounts() async {
        if let pending = try? await repository.pendingImport() {
            if pending.draft.source == Self.reservedPDFSource {
                recoveringPDFImport = true
                return
            }
            phase = .uncertain(pending.draft, pending.batchId, nil)
            return
        }
        guard let currency else { phase = .failed("A prévia precisa ter linhas aceitas em uma única moeda."); return }
        do {
            let list = try await repository.accounts().accounts
            accounts = list.filter { $0.isActive && !$0.isArchived && $0.currency == currency }
            phase = .choosing
        } catch { if !Task.isCancelled { phase = .failed(Self.text(error)) } }
    }
    private func back() { if job == nil { agreed = false; message = nil; phase = .choosing } }
    private func review() {
        guard job == nil, source != Self.reservedPDFSource,
              let report, let accountId, accounts.contains(where: { $0.id == accountId }) else { return }
        do {
            let draft = try BankImportDraft.make(report: report, accountId: accountId, source: source)
            guard draft.accountId == accountId, draft.currency == currency, !draft.rows.isEmpty else { throw Unexpected() }
            message = nil; phase = .reviewing(draft)
        } catch { message = "Use até 200 linhas aceitas, com identificadores de origem únicos e uma única moeda." }
    }
    private func preview(_ draft: BankImportDraft) {
        guard job == nil, draft.source != Self.reservedPDFSource else { return }
        agreed = false; message = nil; phase = .sending(draft)
        job = Task {
            defer { job = nil }
            do {
                let result = try await repository.previewImport(draft)
                try Task.checkCancellation()
                guard !result.confirmed, Self.valid(result, draft, Self.previewStatuses) else { throw Unexpected() }
                phase = .previewed(draft, result)
            } catch {
                guard !Task.isCancelled else { return }
                message = Self.text(error); phase = .reviewing(draft)
            }
        }
    }
    private func confirm(_ draft: BankImportDraft, batchId: String) {
        guard job == nil, agreed, draft.source != Self.reservedPDFSource else { return }
        message = nil; phase = .confirming
        job = Task {
            defer { job = nil }
            do {
                let result = try await repository.confirmImport(draft, batchId: batchId)
                guard result.confirmed, result.batchId == batchId, Self.valid(result, draft, Self.finalStatuses) else { throw Unexpected() }
                try Task.checkCancellation()
                await finish(draft, result)
            } catch API.ImportFailure.rejected {
                agreed = false
                phase = .reviewing(draft)
                message = "Confirmação recusada. Confira a conta, a sessão e refaça a prévia."
            } catch API.ImportFailure.pending {
                await loadAccounts()
            } catch {
                // Depois do envio, qualquer falha ou cancelamento deixa o resultado incerto.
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
                try Task.checkCancellation()
                guard result.batchId == batchId else { throw Unexpected() }
                if result.confirmed {
                    guard Self.valid(result, draft, Self.finalStatuses) else { throw Unexpected() }
                    await finish(draft, result)
                } else {
                    guard result.rows.isEmpty else { throw Unexpected() }
                    await repository.acknowledgeImport(batchId)
                    phase = .failed("Lote cancelado sem gravação de lançamentos. Feche e refaça a prévia.")
                }
            } catch { if !Task.isCancelled { message = Self.text(error) } }
        }
    }
    private func finish(_ draft: BankImportDraft, _ result: BankImportResult) async {
        await repository.acknowledgeImport(result.batchId)
        if case .done = phase { return }
        phase = .done(draft, result)
        onImported()
    }
}
#endif
