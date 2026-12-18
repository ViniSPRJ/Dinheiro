import Foundation

/// Validação pura e local do texto ou das páginas já extraídos de arquivos sintéticos do IRPF.
/// Nunca lê disco, nunca acessa a rede e só aceita CPF mascarado (a regra fica em `IRPFDeclaration`).
public enum IRPFLocalDocument: Sendable {
    public enum Problem: Error, Equatable, Sendable {
        case empty, nullByte, tooLarge, tooManyPages, textTooLong, invalidEncoding
    }

    public static let maxTextBytes = 262_144
    public static let maxPDFPages = 12
    public static let maxCharacters = 50_000

    public static func parseText(_ data: Data, requiredExercise: Int = 2026) throws -> IRPFDeclaration {
        guard !data.isEmpty else { throw Problem.empty }
        guard data.count <= maxTextBytes else { throw Problem.tooLarge }
        guard !data.contains(0) else { throw Problem.nullByte }
        guard let text = String(bytes: data, encoding: .utf8) else { throw Problem.invalidEncoding }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Problem.empty }
        guard text.count <= maxCharacters else { throw Problem.textTooLong }

        var pageCount = 1
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("Página:"),
                  let number = Int(trimmed.dropFirst("Página:".count).trimmingCharacters(in: .whitespaces))
            else { continue }
            // Números não positivos são rejeitados por IRPFDeclaration (faixa de páginas).
            if number > maxPDFPages { throw Problem.tooManyPages }
            if number > pageCount { pageCount = number }
        }
        try rejectUnmaskedCPF(text)
        return try IRPFDeclaration(text: text, pageCount: pageCount, requiredExercise: requiredExercise)
    }

    /// Rejeita CPF sem máscara em qualquer linha (formatado ou 11 dígitos isolados, inclusive em `Discriminação:`).
    private static func rejectUnmaskedCPF(_ text: String) throws {
        func hasIsolatedMatch(_ regex: Regex<Substring>) -> Bool {
            text.matches(of: regex).contains { match in
                let beforeOK: Bool
                if match.range.lowerBound > text.startIndex {
                    let prev = text[text.index(before: match.range.lowerBound)]
                    beforeOK = !prev.isASCII || !prev.isNumber
                } else {
                    beforeOK = true
                }
                let afterOK: Bool
                if match.range.upperBound < text.endIndex {
                    let next = text[match.range.upperBound]
                    afterOK = !next.isASCII || !next.isNumber
                } else {
                    afterOK = true
                }
                return beforeOK && afterOK
            }
        }
        if hasIsolatedMatch(/[0-9]{3}\.[0-9]{3}\.[0-9]{3}-[0-9]{2}/) || hasIsolatedMatch(/[0-9]{11}/) {
            throw IRPFDeclaration.Problem.unmaskedTaxpayer
        }
    }

    public static func parsePages(_ pages: [String], requiredExercise: Int = 2026) throws -> IRPFDeclaration {
        guard !pages.isEmpty else { throw Problem.empty }
        guard pages.count <= maxPDFPages else { throw Problem.tooManyPages }
        guard !pages.contains(where: { $0.contains("\0") }) else { throw Problem.nullByte }
        let joined = pages.joined(separator: "\n")
        guard !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Problem.empty }
        guard joined.count <= maxCharacters else { throw Problem.textTooLong }
        guard joined.utf8.count <= maxTextBytes else { throw Problem.tooLarge }
        try rejectUnmaskedCPF(joined)
        return try IRPFDeclaration(text: joined, pageCount: pages.count, requiredExercise: requiredExercise)
    }

    /// Valor brasileiro sem sinal nem símbolo: "1000,00", "1.000,00" ou "0,00".
    /// No máximo 12 dígitos inteiros e exatamente 2 decimais.
    public static func parseBRLCents(_ raw: String) -> Int64? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.wholeMatch(of: /(?:[0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+),[0-9]{2}/) != nil else { return nil }
        let parts = value.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let integer = parts[0].replacingOccurrences(of: ".", with: "")
        guard integer.count <= 12 else { return nil }
        return Int64(integer + parts[1])
    }
}

/// Se uma posição de carteira já integra o saldo da conta de corretora consolidada.
enum BrokerageInclusion: Equatable, Sendable {
    case unconfirmed
    case includedInBrokerage
    case separateFromBrokerage
}

/// Sessão descartável em memória: concilia uma declaração com um razão autenticado.
/// Somente leitura; nada é gravado no razão nem fora da memória.
struct IRPFReconciliation: Sendable {
    enum Problem: Error, Equatable, Sendable { case incompatibleDeclaration }

    struct LedgerCandidateInfo: Equatable, Sendable {
        let id: String
        let name: String
        let kind: IRPFCandidate.Kind
        let currency: String?
        let closingCents: Int64?
        let detail: String
    }

    struct WealthRow: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let origin: String
        let currency: String?
        let observedCents: Int64?
        let linkedItemIdentity: String?
        let issue: String?
    }

    struct ForeignBalance: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let currency: String
        let closingCents: Int64
        let issue: String?
    }

    struct Snapshot: Equatable, Sendable {
        let asOf: String
        let ledgerVersion: String
        let rows: [WealthRow]
        let foreignBalances: [ForeignBalance]
        let brlSubtotalCents: Int64
        let brlCompleteTotalCents: Int64?
        let ledgerIssues: [String]
        let pendingCount: Int
    }

    struct RectificationReport: Equatable, Sendable {
        let versionCount: Int
        let isReimport: Bool
        let comparison: IRPFDeclarationHistory.Comparison?
        let perimeterChanged: Bool
        let comparedDeclaration: IRPFDeclaration

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.versionCount == rhs.versionCount && lhs.isReimport == rhs.isReimport
                && lhs.comparison?.changes == rhs.comparison?.changes
                && lhs.perimeterChanged == rhs.perimeterChanged
                && lhs.comparedDeclaration.exercise == rhs.comparedDeclaration.exercise
                && lhs.comparedDeclaration.maskedTaxpayer == rhs.comparedDeclaration.maskedTaxpayer
                && lhs.comparedDeclaration.items == rhs.comparedDeclaration.items
        }
    }

    let declaration: IRPFDeclaration
    private(set) var ledger: WealthLedger
    private(set) var asOf: String
    var debtsCovered = false

    private var history = IRPFDeclarationHistory()
    private var matching: IRPFMatching
    private var valuedItems: [String: IRPFDeclaration.Item] = [:]
    private var brokerageInclusion: [String: BrokerageInclusion] = [:]

    /// Mensagens que a própria folha resolve; o servidor as adiciona depois de calcular `coverageReady`.
    private static let resolvableLedgerIssues: Set<String> = [
        "Custos de aquisição não são preços de mercado. Posições fora da soma para evitar dupla contagem.",
        "Ausência de passivos não confirmada."
    ]

    var versionCount: Int { history.versions.count }

    var matches: [IRPFMatch] {
        matching.matches.map { match in
            IRPFMatch(item: valuedItems[match.item.identity] ?? match.item,
                      candidates: match.candidates, decision: match.decision)
        }
    }

    var summary: IRPFPortfolioSummary {
        get throws { try IRPFPortfolioSummary(matches: matches, debtsCovered: debtsCovered) }
    }

    init(declaration: IRPFDeclaration, ledger: WealthLedger) throws {
        let validated = try PDFReconciliation.validatedHistory(ledger)
        self.declaration = declaration
        self.ledger = validated
        asOf = validated.asOf ?? ""
        matching = IRPFMatching(items: declaration.items, ledger: validated)
        _ = history.importDeclaration(declaration)
    }

    mutating func decide(index: Int, as decision: IRPFMatch.Decision) throws {
        try matching.decide(index: index, as: decision)
    }

    mutating func setValuation(index: Int, cents: Int64, source: String, date: String) throws {
        guard declaration.items.indices.contains(index) else { throw IRPFMatching.Problem.index }
        let item = declaration.items[index]
        guard let valued = item.withCurrentValuation(cents: cents, source: source, date: date)
        else { throw IRPFDeclaration.Problem.invalidValue }
        valuedItems[item.identity] = valued
    }

    mutating func clearValuation(index: Int) throws {
        guard declaration.items.indices.contains(index) else { throw IRPFMatching.Problem.index }
        valuedItems.removeValue(forKey: declaration.items[index].identity)
    }

    /// Compara uma declaração recebida sem substituir a atual nem as decisões e avaliações.
    mutating func compareIncoming(_ incoming: IRPFDeclaration) throws -> RectificationReport {
        guard incoming.exercise == declaration.exercise,
              incoming.maskedTaxpayer == declaration.maskedTaxpayer
        else { throw Problem.incompatibleDeclaration }
        var trial = history
        switch trial.importDeclaration(incoming) {
        case .reimported(let version):
            history = trial
            return RectificationReport(versionCount: version, isReimport: true, comparison: nil,
                                       perimeterChanged: false, comparedDeclaration: incoming)
        case .newVersion(let version, let comparison):
            let changed = comparison?.changes.contains { change in
                switch change {
                case .included, .removed: return true
                default: return false
                }
            } ?? false
            return RectificationReport(versionCount: version, isReimport: false, comparison: comparison,
                                       perimeterChanged: changed, comparedDeclaration: incoming)
        }
    }

    /// Recarrega o razão. Mesma versão preserva as decisões; versão nova preserva só
    /// `.declaredNew` e devolve a quantidade de vínculos limpos.
    mutating func reloadLedger(_ newLedger: WealthLedger) throws -> Int {
        let validated = try PDFReconciliation.validatedHistory(newLedger)
        var rebuilt = IRPFMatching(items: declaration.items, ledger: validated)
        let sameVersion = validated.version == ledger.version
        var cleared = 0
        for (index, old) in matching.matches.enumerated() {
            switch old.decision {
            case .pending: continue
            case .declaredNew:
                try rebuilt.decide(index: index, as: .declaredNew)
            case .linked:
                if sameVersion {
                    try? rebuilt.decide(index: index, as: old.decision)
                } else {
                    cleared += 1
                }
            }
        }
        if !sameVersion { brokerageInclusion = [:] }
        ledger = validated
        asOf = validated.asOf ?? asOf
        matching = rebuilt
        return sameVersion ? 0 : cleared
    }

    func requiresBrokerageConfirmation(for positionID: String) -> Bool {
        guard let holding = (ledger.holdings ?? []).first(where: { $0.id == positionID }),
              let brokerID = holding.brokerageId else { return false }
        return ledger.accounts.contains { $0.id == brokerID && $0.kind == "INVESTMENT" }
    }

    func brokerageInclusion(for positionID: String) -> BrokerageInclusion {
        brokerageInclusion[positionID] ?? .unconfirmed
    }

    mutating func setBrokerageInclusion(positionID: String, _ choice: BrokerageInclusion) throws {
        guard requiresBrokerageConfirmation(for: positionID) else { throw IRPFMatching.Problem.candidate }
        if choice == .unconfirmed {
            brokerageInclusion.removeValue(forKey: positionID)
        } else {
            brokerageInclusion[positionID] = choice
        }
    }

    func candidateInfo(for candidateID: String) -> LedgerCandidateInfo? {
        if let position = ledger.availablePurchases.first(where: { $0.id == candidateID }) {
            return LedgerCandidateInfo(
                id: position.id, name: position.name, kind: .position, currency: position.currency,
                closingCents: nil,
                detail: "Posição disponível · custo \(position.cost.formatted(position.currency))")
        }
        if let holding = (ledger.holdings ?? []).first(where: { $0.id == candidateID }) {
            let broker = holding.brokerageId.map { " · corretora \($0)" } ?? ""
            return LedgerCandidateInfo(id: holding.id, name: holding.name, kind: .position, currency: nil,
                                       closingCents: nil, detail: "Posição em carteira\(broker)")
        }
        if let account = ledger.accounts.first(where: { $0.id == candidateID }) {
            let cents = try? Self.cents(account.closing.value)
            return LedgerCandidateInfo(
                id: account.id, name: account.name, kind: .account, currency: account.currency,
                closingCents: cents,
                detail: "\(Self.kindLabel(account.kind)) · \(account.currency) · saldo \(account.closing.formatted(account.currency))")
        }
        return nil
    }

    func snapshot() throws -> Snapshot {
        let current = matches
        var linkedByCandidateID: [String: IRPFMatch] = [:]
        for match in current {
            if case .linked(let id) = match.decision { linkedByCandidateID[id] = match }
        }

        var rows: [WealthRow] = []
        var foreign: [ForeignBalance] = []

        var accountCurrencyByID: [String: String] = [:]
        for account in ledger.accounts {
            accountCurrencyByID[account.id] = account.currency
            let closing = try Self.cents(account.closing.value)
            if account.currency == "BRL" {
                rows.append(WealthRow(
                    id: account.id, name: account.name,
                    origin: "Razão · \(Self.kindLabel(account.kind))", currency: "BRL",
                    observedCents: closing,
                    linkedItemIdentity: linkedByCandidateID[account.id]?.item.identity,
                    issue: account.difference.value != 0 ? "Diferença de saldo no razão" : nil))
            } else {
                foreign.append(ForeignBalance(id: account.id, name: account.name,
                                              currency: account.currency, closingCents: closing,
                                              issue: account.difference.value != 0 ? "Diferença de saldo no razão" : nil))
            }
        }

        let purchaseCurrencyByID = Dictionary(ledger.availablePurchases.map { ($0.id, $0.currency) },
                                              uniquingKeysWith: { first, _ in first })
        let investmentAccountIDs = Set(ledger.accounts.filter { $0.kind == "INVESTMENT" }.map(\.id))
        let holdings = (ledger.holdings ?? []).sorted { $0.id < $1.id }
        let holdingIDs = Set(holdings.map(\.id))
        let extras = ledger.availablePurchases.filter { !holdingIDs.contains($0.id) }.sorted { $0.id < $1.id }
        let positions: [(id: String, name: String, currency: String?, hasBrokerage: Bool)] =
            holdings.map { holding in
                let currency = holding.brokerageId.flatMap { accountCurrencyByID[$0] } ?? purchaseCurrencyByID[holding.id]
                let hasBrokerage = holding.brokerageId.map { investmentAccountIDs.contains($0) } ?? false
                return (holding.id, holding.name, currency, hasBrokerage)
            }
            + extras.map { ($0.id, $0.name, $0.currency, false) }
        for position in positions {
            let match = linkedByCandidateID[position.id]
            let positionIsBRL = position.currency == nil || position.currency == "BRL"
            if position.hasBrokerage {
                let choice = brokerageInclusion(for: position.id)
                if choice != .separateFromBrokerage {
                    if match?.item.section == .debts {
                        rows.append(WealthRow(id: position.id, name: position.name,
                                              origin: "Razão · Posição em carteira",
                                              currency: position.currency ?? match?.item.currency, observedCents: nil,
                                              linkedItemIdentity: match?.item.identity,
                                              issue: "Dívida vinculada a posição de carteira"))
                    } else if !positionIsBRL {
                        rows.append(WealthRow(id: position.id, name: position.name,
                                              origin: "Razão · Posição em carteira",
                                              currency: position.currency, observedCents: nil,
                                              linkedItemIdentity: match?.item.identity,
                                              issue: "Posição em corretora fora de BRL"))
                    } else if choice == .includedInBrokerage {
                        rows.append(WealthRow(id: position.id, name: position.name,
                                              origin: "Já incluída no saldo da corretora · não somar novamente",
                                              currency: position.currency, observedCents: 0,
                                              linkedItemIdentity: match?.item.identity, issue: nil))
                    } else {
                        rows.append(WealthRow(id: position.id, name: position.name,
                                              origin: "Razão · Posição em carteira",
                                              currency: position.currency, observedCents: nil,
                                              linkedItemIdentity: match?.item.identity,
                                              issue: "Confirme se a posição já integra o saldo da corretora"))
                    }
                    continue
                }
            }
            guard let match else {
                let issue = !positionIsBRL
                    ? "Posição fora de BRL sem avaliação em moeda de origem"
                    : "Posição sem avaliação atual"
                rows.append(WealthRow(id: position.id, name: position.name, origin: "Razão · Posição em carteira",
                                      currency: position.currency, observedCents: nil, linkedItemIdentity: nil,
                                      issue: issue))
                continue
            }
            let item = match.item
            let identity = item.identity
            if item.section == .debts {
                rows.append(WealthRow(id: position.id, name: position.name, origin: "Razão · Posição em carteira",
                                      currency: position.currency ?? item.currency, observedCents: nil,
                                      linkedItemIdentity: identity,
                                      issue: "Dívida vinculada a posição de carteira"))
                continue
            }
            if let cents = item.currentValuationCents {
                if positionIsBRL, item.currency == "BRL", item.currentValuationDate == asOf {
                    rows.append(WealthRow(id: position.id, name: position.name,
                                          origin: item.currentValuationSource ?? "Avaliação atual",
                                          currency: "BRL", observedCents: cents,
                                          linkedItemIdentity: identity, issue: nil))
                } else {
                    rows.append(WealthRow(id: position.id, name: position.name,
                                          origin: item.currentValuationSource ?? "Fonte indisponível",
                                          currency: position.currency ?? item.currency, observedCents: nil,
                                          linkedItemIdentity: identity,
                                          issue: "Avaliação fora da data ou moeda do razão"))
                }
            } else {
                rows.append(WealthRow(id: position.id, name: position.name, origin: "Razão · Posição em carteira",
                                      currency: position.currency ?? item.currency, observedCents: nil,
                                      linkedItemIdentity: identity, issue: "Posição sem avaliação atual"))
            }
        }

        var pendingCount = 0
        for match in current {
            let item = match.item
            switch match.decision {
            case .linked: continue
            case .pending:
                pendingCount += 1
                rows.append(WealthRow(id: item.identity, name: item.description, origin: "IRPF · Decisão pendente",
                                      currency: item.currency, observedCents: nil, linkedItemIdentity: nil,
                                      issue: "Decisão pendente"))
            case .declaredNew:
                var observed: Int64?
                var issue: String?
                if item.currency != "BRL" {
                    issue = "Moeda fora de BRL ou não informada"
                } else if let cents = item.currentValuationCents {
                    if item.currentValuationDate == asOf {
                        observed = item.section == .debts ? try Self.negated(cents) : cents
                    } else {
                        issue = "Avaliação fora da data do razão"
                    }
                } else {
                    issue = "Sem avaliação atual"
                }
                rows.append(WealthRow(id: item.identity, name: item.description,
                                      origin: observed != nil ? (item.currentValuationSource ?? "Avaliação atual")
                                                              : "IRPF · Item novo",
                                      currency: item.currency, observedCents: observed,
                                      linkedItemIdentity: nil, issue: issue))
            }
        }

        var subtotal: Int64 = 0
        for cents in rows.compactMap(\.observedCents) {
            let (next, overflow) = subtotal.addingReportingOverflow(cents)
            guard !overflow else { throw IRPFPortfolioSummary.Problem.overflow }
            subtotal = next
        }
        let holdingsComplete = (ledger.holdings.map {
            $0.count == ledger.positions.count && Set($0.map(\.id)).count == $0.count
        } ?? ledger.positions.isEmpty) && extras.isEmpty
        let blockingLedgerIssues = ledger.issues.filter { !Self.resolvableLedgerIssues.contains($0) }
        let complete = ledger.coverageReady == true && !ledger.accounts.isEmpty && holdingsComplete
            && blockingLedgerIssues.isEmpty
            && ledger.totals.allSatisfy { $0.unsplitDebt.value == 0 && $0.pendingCredits.value == 0 && $0.pendingDebits.value == 0 }
            && debtsCovered && pendingCount == 0
            && rows.allSatisfy { $0.issue == nil } && foreign.allSatisfy { $0.issue == nil }
        return Snapshot(asOf: asOf, ledgerVersion: ledger.version, rows: rows, foreignBalances: foreign,
                        brlSubtotalCents: subtotal, brlCompleteTotalCents: complete ? subtotal : nil,
                        ledgerIssues: ledger.issues, pendingCount: pendingCount)
    }

    // MARK: - Auxiliares

    /// Conversão exata para centavos; escala acima de 2 casas ou fora de Int64 é overflow.
    static func cents(_ value: Decimal) throws -> Int64 {
        var scaled = value * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        guard rounded == scaled, rounded >= Decimal(Int64.min), rounded <= Decimal(Int64.max)
        else { throw IRPFPortfolioSummary.Problem.overflow }
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    static func negated(_ cents: Int64) throws -> Int64 {
        let (result, overflow) = Int64(0).subtractingReportingOverflow(cents)
        guard !overflow else { throw IRPFPortfolioSummary.Problem.overflow }
        return result
    }

    private static func kindLabel(_ kind: String) -> String {
        switch kind {
        case "CHECKING": return "Conta corrente"
        case "SAVINGS": return "Poupança"
        case "CREDIT_CARD": return "Cartão de crédito"
        case "INVESTMENT": return "Investimento"
        case "CASH": return "Dinheiro"
        case "LOAN": return "Empréstimo"
        case "PROPERTY": return "Imóvel"
        case "OTHER": return "Outros"
        default: return kind
        }
    }
}
