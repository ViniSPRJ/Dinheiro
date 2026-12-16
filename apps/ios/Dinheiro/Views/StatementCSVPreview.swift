#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers

struct StatementCSVPreview: View {
    var repository: FinanceRepository? = nil
    var onImported: @MainActor () -> Void = {}
    @State private var importing = false
    @State private var correction: BankCorrection?
    @State private var beforeCorrections: [Int: String] = [:]

    /// Exemplo sintético de docs/apple/registros/importacao.md (cabeçalho + 5 linhas).
    static let sample = """
    origem;conta;data;descricao;moeda;valor
    a1;A;2026-12-10;Reembolso;BRL;20,00
    a2;C;2026-12-10;Livro;USD;-12,50
    a1;A;2026-12-10;Reembolso;BRL;20,00
    a3;A;2026-02-29;Data invalida;BRL;-5,00
    a4;C;2026-12-10;Moeda divergente;BRL;1,00
    """

    private static let prior = """
    origem;conta;data;descricao;moeda;valor
    a1;A;2026-12-10;Reembolso;BRL;20,00
    """
    @State private var mappingSource: String?
    @State private var mapping = false
    @State private var reference: String?
    @State private var confirmedOrigin = false
    @State private var revision = UUID()
    @State private var picking = false
    @State private var reading: Task<Void, Never>?
    @State private var document: LocalStatement.Document?
    @State private var origin = "Exemplo CSV"
    @State private var bundledExample = true
    @State private var comparePrevious = false
    private static let accounts: [String: String] = ["A": "BRL", "C": "USD"]

    @Environment(\.dismiss) private var dismiss
    @State private var text = StatementCSVPreview.sample
    @State private var bank: BankReview?
    @State private var sampleReport: StatementCSV.Report?
    private var report: StatementCSV.Report? { bank?.additions ?? sampleReport }
    @State private var formatMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            HStack {
                Button("Abrir arquivo…", systemImage: "folder") { picking = true }
                    .disabled(reading != nil)
                if reading != nil { ProgressView().controlSize(.small) }
                Text(origin).foregroundStyle(.secondary)
                Spacer()
                if mappingSource != nil {
                    Button("Mapear colunas") { mapping = true }
                }
            }
            if let document {
                DocumentReview(preview: document, repository: repository, onImported: onImported).id(revision)
                actions
            } else {
                editor.disabled(reading != nil)
                if bundledExample {
                    Toggle("Comparar com reembolso anterior fictício de R$ 20,00 na conta A", isOn: $comparePrevious)
                        .onChange(of: comparePrevious) { _, _ in if !text.isEmpty { review() } }
                } else if reference != nil {
                    HStack {
                        Toggle("Confirmo a mesma origem e conta para comparar", isOn: Binding(get: { confirmedOrigin }, set: { confirmedOrigin = $0; review() }))
                            .disabled(reading != nil || text.isEmpty)
                        Spacer()
                        Button("Descartar referência") {
                            reference = nil
                            confirmedOrigin = false
                            if !text.isEmpty { review() }
                            else { clearResult(); origin = "Abra um extrato" }
                        }
                    }
                } else if let bank, let currency = bank.currency {
                    HStack {
                        Button("Usar como referência · \(currency)") {
                            beforeCorrections = [:]
                            reference = text
                            text = ""
                            mappingSource = nil
                            origin = "Abra o segundo extrato"
                            clearResult()
                            formatMessage = "Referência em memória. Abra outro arquivo da mesma origem para comparar."
                        }
                        Text("Mantida só até fechar a prévia.").font(.caption)
                    }
                }
                actions
                results
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .task {
            if let repository, (try? await repository.pendingImport()) != nil { importing = true }
        }
        .sheet(item: $correction) { draft in
            BankCorrectionPanel(draft: draft) { updated in
                let revised = try updated.applying(to: text, accounts: Self.accounts)
                if beforeCorrections[updated.id] == nil { beforeCorrections[updated.id] = updated.original }
                text = revised
                confirmedOrigin = false
                review()
            }
        }
        .sheet(isPresented: $importing) {
            if let repository {
                BankImportPanel(repository: repository, report: bank?.statement, onImported: onImported)
            }
        }
        .sheet(isPresented: $mapping) {
            if let source = mappingSource {
                BankMappingPanel(source: source, onApply: { csv in
                    mapping = false
                    beforeCorrections = [:]
                    text = csv
                    origin = "Colunas mapeadas"
                    confirmedOrigin = false
                    review()
                }, onCancel: { mapping = false })
                .frame(width: 680, height: 560)
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes:
            ["csv", "ofx", "xlsx", "pdf", "png", "jpg", "jpeg"].compactMap { UTType(filenameExtension: $0) }
        ) { result in
            switch result {
            case .success(let url): load(url)
            case .failure: clearResult(); document = nil; formatMessage = "Não foi possível abrir o arquivo."
            }
        }
        .padding(16)
        .frame(minWidth: 560, idealWidth: 720, minHeight: 580, idealHeight: 740)
        .background(Color.bg)
        .foregroundColor(.text)
        .onAppear { review() }
        .onDisappear {
            beforeCorrections = [:]
            correction = nil
            bundledExample = true
            mappingSource = nil
            mapping = false
            reference = nil
            confirmedOrigin = false
            reading?.cancel()
            reading = nil
            document = nil
            origin = "Exemplo CSV"
            comparePrevious = false
            text = Self.sample
            clearResult()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Prévia de documentos e planilhas")
                .font(.headline)
            Text(document != nil ? "O PDF fica neste dispositivo. Só linhas normalizadas escolhidas, com IDs informados, saem após consentimento explícito em perfil de teste; o arquivo não é enviado."
                 : repository == nil ? "Prévia local com dados fictícios. Nenhum lançamento será criado."
                 : "Use uma conta de teste. A importação envia as linhas revisadas para prévia e só grava após sua confirmação.")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.warning)
            Text("CSV e OFX XML até 256 KiB. XLSX com uma aba, PDF de até 12 páginas, PNG ou JPEG até 5 MiB. Mapeie 3 a 12 colunas de uma conta. A em BRL ou C em USD.")
                .font(.caption)
                .foregroundColor(.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private var editor: some View {
        TextEditor(text: Binding(get: { text }, set: { value in
            beforeCorrections = [:]
            text = value
            bundledExample = false
            comparePrevious = false
            origin = "CSV editado"
            confirmedOrigin = false
            clearResult()
        }))
            .font(.system(.body, design: .monospaced))
            .scrollContentBackground(.hidden)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 8))
            .frame(minHeight: 120, maxHeight: 180)
            .accessibilityLabel("Texto CSV de demonstração")
            .accessibilityHint("Edite localmente. Use Rever para recalcular.")
    }

    private var actions: some View {
        HStack {
            Button("Restaurar exemplo") {
                reading?.cancel()
                reading = nil
                document = nil
                mappingSource = nil
                reference = nil
                confirmedOrigin = false
                bundledExample = true
                origin = "Exemplo CSV"
                comparePrevious = false
                beforeCorrections = [:]
                text = Self.sample
                review()
            }
            Spacer()
            if document == nil, repository != nil, !bundledExample, let bank, bank.currency != nil, reference == nil {
                Button("Conciliar com histórico…") { importing = true }
                    .disabled(reading != nil)
            }
            Button("Fechar") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            if document == nil {
                Button("Rever") {
                    review()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityHint("Recalcula a prévia com o texto atual. Atalho Command Return.")
            }
        }
    }

    @ViewBuilder private var results: some View {
        if let formatMessage {
            Label(formatMessage, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundColor(.danger)
                .accessibilityAddTraits(.isStaticText)
        } else if let report {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if reference != nil && !confirmedOrigin {
                        Label("Comparação suspensa. A prévia mostra só o segundo extrato. Confira as linhas, a conta e a moeda antes de confirmar a origem novamente.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let bank, let currency = bank.currency {
                        BankBalancePanel(review: bank, currency: currency).id(revision)
                        if bank.comparing && report.rows.contains(where: { $0.status == .conflict || $0.status == .review }) {
                            Text("Comparação pendente. Confira as linhas sinalizadas antes de usar o total de lançamentos novos.")
                                .foregroundStyle(Color.warning)
                        }
                        Text(bank.comparing ? "Lançamentos novos" : "Movimentos do extrato").font(.headline)
                    } else {
                        Text("Conferência de saldo indisponível. Use uma conta e resolva as linhas pendentes.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(summary(report)).font(.subheadline.bold())
                    totals(report)
                    ForEach(report.rows, id: \.line) { row in
                        VStack(alignment: .leading, spacing: 6) {
                            rowView(row)
                            if let original = beforeCorrections[row.line], original != row.original {
                                Text("Antes da correção · \(original)")
                                    .font(.caption.monospaced()).textSelection(.enabled)
                            }
                            if row.original.components(separatedBy: ";").count == 6 {
                                Button("Corrigir linha \(row.line)…") {
                                    correction = BankCorrection(row: row, text: text)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Text("Nenhum resultado. Clique em Rever para ver a prévia. Editar o texto oculta o resultado anterior.")
                .font(.callout)
                .foregroundColor(.muted)
        }
    }

    private func summary(_ report: StatementCSV.Report) -> String {
        let counts = Dictionary(grouping: report.rows, by: { $0.status })
        return [StatementCSV.Status.accepted, .duplicate, .review, .conflict, .rejected]
            .compactMap { status in counts[status].map { status.rawValue + " · " + String($0.count) } }
            .joined(separator: "     ")
    }

    private func totals(_ report: StatementCSV.Report) -> some View {
        HStack(alignment: .top, spacing: 32) {
            amountsColumn(title: "Créditos", amounts: report.credits)
            amountsColumn(title: "Débitos", amounts: report.debits)
        }
    }

    private func amountsColumn(title: String, amounts: [String: Decimal]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundColor(.muted)
            if amounts.isEmpty {
                Text("Nenhum")
                    .font(.body)
            }
            ForEach(amounts.sorted { $0.key < $1.key }, id: \.key) { entry in
                Text(Money(entry.value).formatted(entry.key))
                    .font(.body)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func rowView(_ row: StatementCSV.Row) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Linha \(row.line)")
                    .font(.caption.bold())
                Text(row.status.rawValue)
                    .font(.callout.weight(.semibold))
            }
            Text(row.original)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.muted)
                .textSelection(.enabled)
            if let normalized = row.normalized {
                Text("Normalizada: \(normalized)")
                    .font(.caption)
            }
            if let reason = row.reason {
                Text("Motivo: \(reason)")
                    .font(.caption)
                    .foregroundColor(.warning)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(rowLabel(row))
    }

    private func rowLabel(_ row: StatementCSV.Row) -> String {
        var parts = ["Linha \(row.line)", row.status.rawValue, row.original]
        if let normalized = row.normalized {
            parts.append("normalizada \(normalized)")
        }
        if let reason = row.reason {
            parts.append("motivo \(reason)")
        }
        return parts.joined(separator: ", ")
    }

    private func load(_ url: URL) {
        beforeCorrections = [:]
        reading?.cancel()
        mappingSource = nil
        confirmedOrigin = false
        comparePrevious = false
        clearResult()
        document = nil
        text = ""
        bundledExample = false
        origin = "Lendo no Mac…"
        let job = Task.detached(priority: .userInitiated) { try await LocalStatement.read(url) }
        reading = Task {
            defer { if !Task.isCancelled { reading = nil } }
            do {
                let output = try await withTaskCancellationHandler {
                    try await job.value
                } onCancel: { job.cancel() }
                try Task.checkCancellation()
                switch output {
                case .table(let csv, let source):
                    origin = source
                    guard !csv.isEmpty, csv.utf8.count <= 262144,
                          csv.prefix(2049).prefix(while: { !$0.isNewline }).utf8.count <= 2048 else {
                        formatMessage = "Confira o tamanho do arquivo e do cabeçalho."
                        return
                    }
                    if csv.hasPrefix("origem;conta;data;descricao;moeda;valor") ||
                        csv.hasPrefix("\u{FEFF}origem;conta;data;descricao;moeda;valor") {
                        text = csv
                        review()
                    } else {
                        mappingSource = csv
                        mapping = true
                        formatMessage = "Mapeie as colunas para preparar a prévia."
                    }
                case .failure(let reason):
                    origin = "Arquivo recusado"
                    formatMessage = reason
                case .document(let extracted):
                    origin = extracted.ocr ? "OCR local · confira a leitura" : "PDF com texto selecionável"
                    document = extracted
                }
            } catch {
                guard !Task.isCancelled else { return }
                origin = "Arquivo recusado"
                formatMessage = (error as? DocumentTextError)?.errorDescription
                    ?? "Confira o formato e o tamanho. Use OFX XML ou uma aba XLSX visível, sem fórmulas e com 3 a 12 colunas."
            }
        }
    }

    /// Se a comparação falhar, conserva as linhas do segundo extrato para correção.
    nonisolated static func reviewStatement(_ text: String, accounts: [String: String],
                                            confirmedReference: String?) throws -> BankReview {
        do {
            return try BankReview(text, accounts: accounts, reference: confirmedReference,
                                  sameSourceConfirmed: confirmedReference != nil)
        } catch BankReview.Problem.reference {
            return try BankReview(text, accounts: accounts)
        }
    }

    private func review() {
        do {
            clearResult()
            if bundledExample && comparePrevious {
                sampleReport = try StatementCSV.preview(text, accounts: Self.accounts, existing: Self.prior)
            } else {
                let confirmed = confirmedOrigin ? reference : nil
                confirmedOrigin = false
                let result = try Self.reviewStatement(text, accounts: Self.accounts, confirmedReference: confirmed)
                bank = result
                confirmedOrigin = result.comparing
            }
            formatMessage = nil
        } catch StatementCSV.Problem.size {
            formatMessage = "Use 1 a 1.000 linhas de dados, até 2 KiB por linha e 256 KiB no total."
        } catch {
            formatMessage = "Confira o cabeçalho e use ponto e vírgula, sem aspas ou campos de várias linhas."
        }
    }

    private func clearResult() {
        bank = nil
        sampleReport = nil
        revision = UUID()
        formatMessage = nil
    }
}
#endif
