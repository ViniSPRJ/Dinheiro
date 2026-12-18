import Foundation

/// Candidato de conta ou posição já conhecida pelo razão patrimonial.
public struct IRPFCandidate: Hashable, Sendable {
    public let id: String
    public let name: String
    public let kind: Kind
    public enum Kind: Hashable, Sendable { case account, position }
    public init(id: String, name: String, kind: Kind) { self.id = id; self.name = name; self.kind = kind }
}

public struct IRPFMatch: Sendable {
    public let item: IRPFDeclaration.Item
    public let candidates: [IRPFCandidate]
    public let decision: Decision
    public enum Decision: Equatable, Sendable { case pending, linked(candidateID: String), declaredNew }
}

/// Todas as escolhas começam pendentes. Uma escolha de vínculo precisa ser explícita;
/// a mesma posição não pode ser usada para dois itens da declaração.
public struct IRPFMatching: Sendable {
    public private(set) var matches: [IRPFMatch]
    public enum Problem: Error, Equatable { case index, candidate, candidateAlreadyUsed }

    public init(items: [IRPFDeclaration.Item], candidates: [IRPFCandidate]) {
        matches = items.map { item in
            let needle = Self.normalize(item.description)
            let proposed = candidates.filter { candidate in
                let name = Self.normalize(candidate.name)
                return !name.isEmpty && (needle.contains(name) || name.contains(needle))
            }
            return IRPFMatch(item: item, candidates: proposed, decision: .pending)
        }
    }

    /// Constrói propostas diretamente das contas e posições conhecidas no razão.
    /// A comparação continua consultiva; nenhuma decisão é aplicada automaticamente.
    init(items: [IRPFDeclaration.Item], ledger: WealthLedger) {
        var byID: [String: IRPFCandidate] = [:]
        for account in ledger.accounts {
            byID[account.id] = IRPFCandidate(id: account.id, name: account.name, kind: .account)
        }
        for holding in ledger.holdings ?? [] {
            byID[holding.id] = IRPFCandidate(id: holding.id, name: holding.name, kind: .position)
        }
        for position in ledger.availablePurchases {
            byID[position.id] = IRPFCandidate(id: position.id, name: position.name, kind: .position)
        }
        self.init(items: items, candidates: byID.values.sorted { $0.id < $1.id })
    }

    public mutating func decide(index: Int, as decision: IRPFMatch.Decision) throws {
        guard matches.indices.contains(index) else { throw Problem.index }
        if case let .linked(id) = decision {
            guard matches[index].candidates.contains(where: { $0.id == id }) else { throw Problem.candidate }
            guard !matches.indices.contains(where: { $0 != index && matches[$0].decision == .linked(candidateID: id) }) else { throw Problem.candidateAlreadyUsed }
        }
        matches[index] = IRPFMatch(item: matches[index].item, candidates: matches[index].candidates, decision: decision)
    }

    private static func normalize(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// Cálculo conservador conforme M1 parcial: soma apenas novas linhas com avaliação
/// atual fornecida separadamente; vínculos não duplicam itens já contabilizados.
/// Qualquer valor ou cobertura de passivos pendente suspende o total completo.
public struct IRPFPortfolioSummary: Sendable {
    public let knownSubtotalCents: Int64
    public let completeTotalCents: Int64?
    public let pendingItemIdentities: [String]
    public let debtsCovered: Bool

    public enum Problem: Error, Equatable { case overflow, duplicateIdentity }

    public init(matches: [IRPFMatch], debtsCovered: Bool) throws {
        var subtotal: Int64 = 0
        var pending: [String] = []
        var identities = Set<String>()
        for match in matches {
            guard identities.insert(match.item.identity).inserted else { throw Problem.duplicateIdentity }
            switch match.decision {
            case .pending: pending.append(match.item.identity)
            case .linked: continue // já consta no razão
            case .declaredNew:
                guard match.item.currency == "BRL", let value = match.item.currentValuationCents else {
                    pending.append(match.item.identity)
                    continue
                }
                let (next, overflow) = match.item.section == .debts
                    ? subtotal.subtractingReportingOverflow(value)
                    : subtotal.addingReportingOverflow(value)
                guard !overflow else { throw Problem.overflow }
                subtotal = next
            }
        }
        if !debtsCovered { pending.append("cobertura-de-dividas") }
        knownSubtotalCents = subtotal
        completeTotalCents = pending.isEmpty ? subtotal : nil
        pendingItemIdentities = pending
        self.debtsCovered = debtsCovered
    }
}
