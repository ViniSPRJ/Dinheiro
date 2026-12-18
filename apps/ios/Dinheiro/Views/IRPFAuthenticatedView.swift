#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers

/// Conciliação local do IRPF com o razão autenticado. Somente leitura: consulta
/// `loadLedger` (GET), lê arquivos só em memória e descarta tudo ao desmontar.
struct IRPFAuthenticatedView: View {
    let initialDeclaration: IRPFDeclaration
    let loadLedger: @Sendable () async throws -> WealthLedger

    private enum ImportTarget { case open, compare }
    private struct ReadFailure: Error { let message: String }

    @State private var session: IRPFReconciliation?
    @State private var rectification: IRPFReconciliation.RectificationReport?
    @State private var sourceLabel = "Exemplo sintético"
    @State private var loading = true
    @State private var reloading = false
    @State private var errorMessage: String?
    @State private var notice: String?
    @State private var loadTask: Task<Void, Never>?
    @State private var fileTask: Task<Void, Never>?
    @State private var importerVisible = false
    @State private var importTarget = ImportTarget.open
    @State private var editing: Int?
    @State private var valueText = ""
    @State private var sourceText = ""
    @State private var dateText = ""
    @State private var valuationError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let session {
                loaded(session)
            } else if loading {
                HStack(spacing: 12) {
                    ProgressView("Consultando razão autenticado…")
                    Button("Cancelar consulta") { cancelLoad() }
                        .accessibilityIdentifier("irpf-auth-cancel")
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Label(errorMessage ?? "Não foi possível consultar o razão autenticado.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.warning)
                    Button("Tentar novamente") { startLoad() }
                        .accessibilityIdentifier("irpf-auth-retry")
                }
            }
            Text("Leitura local em memória e consulta somente leitura ao razão de teste. Nada é gravado ou enviado.")
                .font(.callout).foregroundStyle(Color.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { if session == nil && loadTask == nil { startLoad() } }
        .fileImporter(isPresented: $importerVisible, allowedContentTypes: [.plainText, .pdf]) { result in
            handleImport(result)
        }
        .onDisappear {
            loadTask?.cancel(); loadTask = nil
            fileTask?.cancel(); fileTask = nil
            session = nil
            rectification = nil
            errorMessage = nil
            notice = nil
            editing = nil
            loading = true
            reloading = false
            valueText = ""
            sourceText = ""
            dateText = ""
            valuationError = nil
            sourceLabel = "Exemplo sintético"
        }
    }

    // MARK: - Conteúdo carregado

    @ViewBuilder private func loaded(_ session: IRPFReconciliation) -> some View {
        summaryHeader(session)
        actionBar
        if let errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(Color.warning)
        }
        if let notice {
            Label(notice, systemImage: "info.circle").foregroundStyle(Color.muted)
        }
        if let rectification { comparisonCard(rectification, session: session) }
        ForEach(Array(session.matches.enumerated()), id: \.element.item.identity) { index, match in
            card(match, index: index, session: session)
        }
        reconciliation(session)
    }

    private func summaryHeader(_ session: IRPFReconciliation) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Carteira autenticada · base do razão \(CivilDate.display(session.asOf) ?? session.asOf)")
                .font(.title3.bold())
            Text("Declaração \(String(session.declaration.exercise)) · base \(session.declaration.baseDate) · CPF \(session.declaration.maskedTaxpayer)")
                .foregroundStyle(Color.muted).monospacedDigit()
            Text("Razão \(String(session.ledger.version.prefix(8))) · Origem: \(sourceLabel)")
                .foregroundStyle(Color.muted).monospacedDigit()
            ForEach(session.ledger.issues, id: \.self) { issue in
                Label(issue, systemImage: "exclamationmark.circle").foregroundStyle(Color.warning)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var actionBar: some View {
        HStack {
            Button("Abrir declaração local…") { importTarget = .open; importerVisible = true }
                .accessibilityIdentifier("irpf-auth-open-file")
            Button("Comparar retificação…") { importTarget = .compare; importerVisible = true }
                .accessibilityIdentifier("irpf-auth-compare-file")
            Button("Recarregar razão") { reload() }
                .disabled(reloading)
                .accessibilityIdentifier("irpf-auth-reload")
            if reloading { ProgressView().controlSize(.small) }
            Spacer()
        }
    }

    // MARK: - Cartões

    private func card(_ match: IRPFMatch, index: Int, session: IRPFReconciliation) -> some View {
        let item = match.item
        let year = session.declaration.calendarYear
        let linked = Set(session.matches.compactMap { other -> String? in
            if case .linked(let id) = other.decision { return id }
            return nil
        })
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(item.description, systemImage: item.section == .debts ? "minus.circle" : "plus.circle")
                    .font(.headline)
                Spacer()
                Text("\(item.section.rawValue)  ·  pág. \(item.page)  ·  \(item.currency ?? "Moeda pendente")")
                    .foregroundStyle(Color.muted)
            }
            Text("Declarado \(String(year - 1)) → \(String(year)): \(amount(item.previousYearCents)) → \(amount(item.baseYearCents))")
                .foregroundStyle(Color.muted).monospacedDigit()
            decisionControls(match, index: index, linked: linked, session: session)
            valuation(item, index: index, session: session)
        }
        .padding(12)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func decisionControls(_ match: IRPFMatch, index: Int, linked: Set<String>,
                                               session: IRPFReconciliation) -> some View {
        switch match.decision {
        case .pending:
            if match.candidates.isEmpty {
                Text("Sem correspondência no razão").foregroundStyle(Color.muted)
            }
            ForEach(match.candidates, id: \.id) { candidate in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(candidate.name)
                        if let info = session.candidateInfo(for: candidate.id) {
                            Text(info.detail).font(.callout).foregroundStyle(Color.muted)
                        }
                    }
                    Spacer()
                    Button("Vincular") { decide(index, .linked(candidateID: candidate.id)) }
                        .disabled(linked.contains(candidate.id))
                        .accessibilityIdentifier("irpf-auth-link-\(index)-\(candidate.id)")
                        .accessibilityLabel("Vincular · \(candidate.name)")
                }
            }
            HStack {
                Spacer()
                Button("Marcar como novo") { decide(index, .declaredNew) }
                    .accessibilityIdentifier("irpf-auth-new-\(index)")
                    .accessibilityLabel("Marcar como novo · \(match.item.description)")
            }
        case .linked(let id):
            HStack {
                Label("Vinculado a \(session.candidateInfo(for: id)?.name ?? "posição do razão") · não somar novamente",
                      systemImage: "link")
                Spacer()
                undo(index)
            }
        case .declaredNew:
            HStack {
                Label("Declarado como novo", systemImage: "plus.square")
                Spacer()
                undo(index)
            }
        }
    }

    private func undo(_ index: Int) -> some View {
        Button("Desfazer") { decide(index, .pending) }
            .accessibilityIdentifier("irpf-auth-undo-\(index)")
    }

    @ViewBuilder private func valuation(_ item: IRPFDeclaration.Item, index: Int,
                                        session: IRPFReconciliation) -> some View {
        HStack {
            if let cents = item.currentValuationCents, let source = item.currentValuationSource,
               let date = item.currentValuationDate {
                Text("Avaliação atual · \(amount(cents)) · \(source) · \(CivilDate.display(date) ?? date)").bold()
            } else {
                Text("Sem avaliação atual").foregroundStyle(Color.warning)
            }
            Spacer()
            Button(item.currentValuationCents == nil ? "Informar avaliação" : "Editar avaliação") {
                valueText = item.currentValuationCents.map(brl) ?? ""
                sourceText = item.currentValuationSource ?? ""
                dateText = item.currentValuationDate ?? session.asOf
                valuationError = nil
                editing = index
            }
            .accessibilityIdentifier("irpf-auth-val-\(index)")
            if item.currentValuationCents != nil {
                Button("Retirar avaliação") {
                    mutate { try $0.clearValuation(index: index) }
                    if editing == index { editing = nil }
                }
                .accessibilityIdentifier("irpf-auth-val-clear-\(index)")
            }
        }
        .monospacedDigit()
        if editing == index {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    TextField("Valor em BRL (ex.: 1.000,00)", text: $valueText)
                        .accessibilityIdentifier("irpf-auth-val-value-\(index)")
                    TextField("Fonte (ex.: Corretora fictícia)", text: $sourceText)
                        .accessibilityIdentifier("irpf-auth-val-source-\(index)")
                    TextField("Data AAAA-MM-DD", text: $dateText)
                        .accessibilityIdentifier("irpf-auth-val-date-\(index)")
                        .frame(maxWidth: 140)
                }
                if let valuationError { Text(valuationError).foregroundStyle(Color.warning) }
                HStack {
                    Spacer()
                    Button("Cancelar") { editing = nil; valuationError = nil }
                    Button("Aplicar") { applyValuation(index) }
                        .accessibilityIdentifier("irpf-auth-val-save-\(index)")
                }
            }
            .textFieldStyle(.roundedBorder)
        }
    }

    // MARK: - Retificação

    private func comparisonCard(_ report: IRPFReconciliation.RectificationReport,
                                session: IRPFReconciliation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Comparação de retificação").font(.headline)
                Spacer()
                Button("Fechar comparação") { rectification = nil }
                    .accessibilityIdentifier("irpf-auth-close-diff")
            }
            if report.perimeterChanged {
                Text("A composição mudou. Revise a comparabilidade entre fechamentos.")
                    .foregroundStyle(Color.warning)
            }
            let changes = report.comparison?.changes ?? []
            if changes.isEmpty {
                Text("Sem diferenças por item.").foregroundStyle(Color.muted)
            }
            ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                changeRow(change, incoming: report.comparedDeclaration, active: session.declaration)
            }
            Text("A declaração ativa e as decisões não foram alteradas.").foregroundStyle(Color.muted)
        }
        .padding(12)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    private func changeRow(_ change: IRPFDeclarationHistory.Change, incoming: IRPFDeclaration,
                           active: IRPFDeclaration) -> some View {
        let label: String
        let key: String
        let value: String
        switch change {
        case .included(let id):
            label = "Incluído"; key = id
            value = incoming.items.first { $0.identity == id }.map { amount($0.baseYearCents) } ?? "—"
        case .removed(let id):
            label = "Removido"; key = id
            value = active.items.first { $0.identity == id }.map { amount($0.baseYearCents) } ?? "—"
        case .valueChanged(let id, let oldPrev, let newPrev, let oldBase, let newBase):
            label = "Alterado"; key = id
            let year = active.calendarYear
            if oldPrev != newPrev {
                value = "\(year - 1): \(amount(oldPrev)) → \(amount(newPrev)) · \(year): \(amount(oldBase)) → \(amount(newBase))"
            } else {
                value = "\(amount(oldBase)) → \(amount(newBase))"
            }
        case .metadataChanged(let id):
            label = "Origem alterada"; key = id; value = ""
        }
        let item = (incoming.items + active.items).first { $0.identity == key }
        return HStack {
            Text(label).foregroundStyle(Color.muted).frame(width: 110, alignment: .leading)
            Text(item?.description ?? "Item").bold()
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    // MARK: - Conciliação

    @ViewBuilder private func reconciliation(_ session: IRPFReconciliation) -> some View {
        Divider()
        Toggle("Todas as dívidas foram incluídas", isOn: Binding(
            get: { session.debtsCovered },
            set: { value in mutate { $0.debtsCovered = value } }
        ))
        .accessibilityIdentifier("irpf-auth-debts")
        if let snapshot = try? session.snapshot() {
            HStack(alignment: .firstTextBaseline) {
                Text(snapshot.brlCompleteTotalCents != nil ? "Patrimônio líquido (BRL)" : "Subtotal conhecido (BRL)")
                    .foregroundStyle(Color.muted)
                Spacer()
                Text(amount(snapshot.brlCompleteTotalCents ?? snapshot.brlSubtotalCents))
                    .font(.title2.bold()).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("irpf-auth-total")
            VStack(alignment: .leading, spacing: 8) {
                ForEach(snapshot.rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(row.name).bold()
                            if row.linkedItemIdentity != nil {
                                Label("Vinculado ao IRPF", systemImage: "link")
                                    .font(.callout).foregroundStyle(Color.success)
                            }
                            Spacer()
                            Text(row.observedCents.map(amount) ?? "—").monospacedDigit()
                        }
                        Text(row.origin).font(.callout).foregroundStyle(Color.muted)
                        if session.requiresBrokerageConfirmation(for: row.id) {
                            Picker("Posição e saldo da corretora", selection: Binding(
                                get: { session.brokerageInclusion(for: row.id) },
                                set: { newChoice in
                                    mutate { try $0.setBrokerageInclusion(positionID: row.id, newChoice) }
                                }
                            )) {
                                Text("A confirmar").tag(BrokerageInclusion.unconfirmed)
                                Text("No saldo da corretora").tag(BrokerageInclusion.includedInBrokerage)
                                Text("Separada").tag(BrokerageInclusion.separateFromBrokerage)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .accessibilityIdentifier("irpf-auth-brokerage-\(row.id)")
                        }
                        if let issue = row.issue {
                            Text(issue).font(.callout).foregroundStyle(Color.warning)
                        }
                    }
                }
            }
            .padding(12)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
            if !snapshot.foreignBalances.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Saldos em moeda estrangeira (não somados em BRL)").font(.headline)
                    ForEach(snapshot.foreignBalances) { balance in
                        HStack {
                            Text(balance.name)
                            Spacer()
                            Text(Money(Decimal(balance.closingCents) / 100).formatted(balance.currency))
                                .monospacedDigit()
                        }
                        if let issue = balance.issue {
                            Text(issue).font(.callout).foregroundStyle(Color.warning)
                        }
                    }
                }
                .padding(12)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
            }
        } else {
            Text("Não foi possível calcular a conciliação.").foregroundStyle(Color.warning)
        }
    }

    // MARK: - Ações

    private func startLoad() {
        loadTask?.cancel()
        errorMessage = nil
        loading = true
        let declaration = initialDeclaration
        let fetch = loadLedger
        loadTask = Task {
            do {
                let ledger = try await fetch()
                try Task.checkCancellation()
                let created = try IRPFReconciliation(declaration: declaration, ledger: ledger)
                session = created
                loading = false
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = Self.message(for: error)
                loading = false
            }
        }
    }

    private func cancelLoad() {
        loadTask?.cancel(); loadTask = nil
        errorMessage = "Consulta cancelada."
        loading = false
    }

    private func reload() {
        guard session != nil, !reloading else { return }
        loadTask?.cancel()
        reloading = true
        errorMessage = nil
        notice = nil
        let fetch = loadLedger
        loadTask = Task {
            do {
                let ledger = try await fetch()
                try Task.checkCancellation()
                guard var current = session else { return }
                let sameVersion = ledger.version == current.ledger.version
                let cleared = try current.reloadLedger(ledger)
                session = current
                if cleared > 0 {
                    notice = "Razão atualizado. \(cleared) vínculo(s) voltaram a pendente."
                } else if !sameVersion {
                    notice = "Razão atualizado para nova versão."
                } else {
                    notice = "Razão conferido na mesma versão."
                }
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = Self.message(for: error)
            }
            reloading = false
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        guard session != nil else { return }
        let url: URL
        switch result {
        case .success(let selected): url = selected
        case .failure: errorMessage = "Não foi possível abrir o arquivo."; return
        }
        let target = importTarget
        let ext = url.pathExtension.lowercased()
        fileTask?.cancel()
        errorMessage = nil
        notice = nil
        fileTask = Task {
            do {
                let document = try await LocalIRPFDocument.read(url)
                try Task.checkCancellation()
                let parsed = try Self.parse(document)
                guard var current = session else { return }
                switch target {
                case .open:
                    session = try IRPFReconciliation(declaration: parsed, ledger: current.ledger)
                    sourceLabel = "Arquivo local · \(ext)"
                    rectification = nil
                    editing = nil
                case .compare:
                    let report = try current.compareIncoming(parsed)
                    session = current
                    if report.isReimport {
                        rectification = nil
                        notice = "Declaração repetida. Versão e escolhas preservadas."
                    } else {
                        rectification = report
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = Self.fileMessage(for: error)
            }
        }
    }

    private func decide(_ index: Int, _ decision: IRPFMatch.Decision) {
        mutate { try $0.decide(index: index, as: decision) }
    }

    private func applyValuation(_ index: Int) {
        guard let cents = IRPFLocalDocument.parseBRLCents(valueText) else {
            valuationError = "Valor inválido. Use o formato 1.000,00."
            return
        }
        let source = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { valuationError = "Informe a fonte da avaliação."; return }
        let date = dateText.trimmingCharacters(in: .whitespaces)
        guard var current = session else { return }
        do {
            try current.setValuation(index: index, cents: cents, source: source, date: date)
            session = current
            editing = nil
            valuationError = nil
        } catch {
            valuationError = "Data inválida. Use AAAA-MM-DD."
        }
    }

    private func mutate(_ action: (inout IRPFReconciliation) throws -> Void) {
        guard var current = session else { return }
        do {
            try action(&current)
            session = current
        } catch {
            errorMessage = "Não foi possível aplicar a alteração."
        }
    }

    // MARK: - Auxiliares

    private func amount(_ cents: Int64) -> String { Money(Decimal(cents) / 100).formatted("BRL") }

    private func brl(_ cents: Int64) -> String {
        let reais = cents / 100
        let digits = String(reais)
        var grouped = ""
        for (offset, char) in digits.reversed().enumerated() {
            if offset > 0 && offset % 3 == 0 { grouped.append(".") }
            grouped.append(char)
        }
        return String(grouped.reversed()) + "," + String(format: "%02d", Int(cents % 100))
    }

    private static func parse(_ document: LocalIRPFDocument) throws -> IRPFDeclaration {
        switch document {
        case .text(let raw): return try IRPFLocalDocument.parseText(Data(raw.utf8))
        case .pdfPages(let pages): return try IRPFLocalDocument.parsePages(pages)
        case .failure(let message): throw ReadFailure(message: message)
        }
    }

    private static func message(for error: Error) -> String {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return "Consulta cancelada." }
        switch error as? APIError {
        case .expired?: return "Sessão expirada ou bloqueada. Entre novamente."
        case .forbidden?: return "Acesso de teste do IRPF não habilitado para esta sessão."
        case .invalidResponse?: return "O razão retornado não passou na conferência de integridade."
        default: return "Não foi possível consultar o razão autenticado."
        }
    }

    private static func fileMessage(for error: Error) -> String {
        switch error {
        case let failure as ReadFailure: return failure.message
        case let problem as IRPFDeclaration.Problem:
            switch problem {
            case .unmaskedTaxpayer: return "CPF sem máscara. Use o formato ***.***.***-NN."
            case .exercise(let expected, let actual): return "Exercício \(actual) não aceito. Use o exercício \(expected)."
            case .missingSheets: return "Faltam as fichas Bens e Direitos ou Dívidas e Ônus Reais."
            case .malformedHeader: return "Cabeçalho da declaração ausente ou repetido."
            case .invalidBaseDate: return "Data-base inválida para o exercício."
            case .invalidPageRange: return "Número de página fora do intervalo do arquivo."
            case .invalidItem: return "Item da declaração incompleto ou repetido."
            case .ambiguousCurrency: return "Moeda ambígua. Use apenas R$ explícito."
            case .invalidValue: return "Valor inválido na declaração."
            }
        case let problem as IRPFLocalDocument.Problem:
            switch problem {
            case .empty: return "O arquivo não contém texto."
            case .nullByte: return "O arquivo contém bytes inválidos."
            case .tooLarge: return "Arquivo grande demais para leitura local."
            case .tooManyPages: return "A declaração passa do limite de 12 páginas."
            case .textTooLong: return "O texto passa do limite de 50.000 caracteres."
            case .invalidEncoding: return "O arquivo não está em UTF-8 válido."
            }
        case let problem as DocumentTextError:
            switch problem {
            case .unsupportedExtension: return "Formato não suportado. Use TXT UTF-8 ou PDF textual."
            case .fileTooLarge: return "Arquivo grande demais para leitura local."
            case .timeLimitExceeded: return "A leitura do arquivo passou do tempo limite."
            default: return "Não foi possível ler o arquivo local."
            }
        case IRPFReconciliation.Problem.incompatibleDeclaration:
            return "A declaração recebida é de outro titular ou exercício."
        case is StatementCSV.Problem: return "Arquivo vazio, grande demais ou inválido."
        default: return "Não foi possível ler o arquivo local."
        }
    }
}
#endif
