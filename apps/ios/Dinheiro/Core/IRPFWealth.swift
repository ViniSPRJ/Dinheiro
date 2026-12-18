/// Conferência descartável do exemplo em BRL. A referência é independente das
/// avaliações e dos valores históricos da declaração.
struct IRPFWealth: Sendable {
    struct Row: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let source: String
        let cents: Int64?
        let referenceCents: Int64
        let deltaCents: Int64?
        let issue: String?
    }

    /// Data civil fixa da conferência; só avaliações e posições dessa data, em BRL, valem.
    static let asOf = "2026-12-17"

    let rows: [Row]
    let subtotalCents: Int64
    let totalCents: Int64?

    init(preview: IRPFPreview, simulateMismatch: Bool = false) throws {
        let matches = preview.matches
        let reference: [(name: String, cents: Int64)] = [
            ("Fundo Horizonte", 300_000),
            ("Bicicleta Aurora", 100_000),
            ("Empréstimo Solar", -30_000)
        ]
        guard matches.count == reference.count else { throw IRPFDeclaration.Problem.invalidItem }
        rows = try reference.map { entry in
            guard let match = matches.first(where: { $0.item.description == entry.name })
            else { throw IRPFDeclaration.Problem.invalidItem }
            return try Self.row(match, reference: entry.cents, simulateMismatch: simulateMismatch)
        }
        let subtotal = try rows.compactMap(\.cents).reduce(Int64(0)) { try Self.adding($0, $1) }
        subtotalCents = subtotal
        totalCents = preview.debtsCovered && rows.allSatisfy { $0.issue == nil } ? subtotal : nil
    }

    static func row(_ match: IRPFMatch, reference: Int64, simulateMismatch: Bool,
                    position: IRPFExamplePosition = .horizonte) throws -> Row {
        let item = match.item
        let positionID = position.id
        let isFund = match.candidates.contains { $0.kind == .position && $0.id == positionID }
        var issues: [String] = []
        var observed: Int64?
        // Valida data e moeda da avaliação e, no fundo, também da posição, só nesta linha.
        let valuationValid = item.currentValuationCents != nil
            && item.currency == "BRL" && item.currentValuationDate == asOf
        let positionValid = !isFund || (position.currency == "BRL" && position.date == asOf)
        if isFund {
            // A carteira já detém o fundo, mesmo antes da confirmação do vínculo.
            if match.decision != .linked(candidateID: positionID) { issues.append("Vínculo pendente") }
            // Saldo da posição fictícia, independente do texto do item e da referência.
            if valuationValid && positionValid { observed = position.cents }
        } else if match.decision == .declaredNew {
            // Reutiliza o sinal e as regras de avaliação dos itens novos da prévia.
            if valuationValid {
                observed = try IRPFPortfolioSummary(matches: [match], debtsCovered: true).completeTotalCents
            }
        } else {
            issues.append("Decisão pendente")
        }
        if item.currentValuationCents == nil {
            issues.append("Sem avaliação atual")
        } else if !valuationValid {
            issues.append("Avaliação fora da data ou moeda da conferência")
        }
        if !positionValid { issues.append("Posição fora da data ou moeda da conferência") }

        if simulateMismatch, let cents = observed {
            if isFund { observed = try Self.adding(cents, 1_000) }
            if item.section == .debts { observed = try Self.adding(cents, -1_000) }
        }
        let delta = try observed.map { value in
            let (difference, overflow) = value.subtractingReportingOverflow(reference)
            guard !overflow else { throw IRPFPortfolioSummary.Problem.overflow }
            return difference
        }
        if let delta, delta != 0 { issues.append("Divergência com a referência") }
        return Row(id: isFund ? positionID : item.identity, name: item.description,
                   source: isFund && observed != nil ? position.source : (item.currentValuationSource ?? "Fonte indisponível"),
                   cents: observed, referenceCents: reference, deltaCents: delta,
                   issue: issues.isEmpty ? nil : issues.joined(separator: " · "))
    }

    private static func adding(_ lhs: Int64, _ rhs: Int64) throws -> Int64 {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        guard !overflow else { throw IRPFPortfolioSummary.Problem.overflow }
        return sum
    }
}
