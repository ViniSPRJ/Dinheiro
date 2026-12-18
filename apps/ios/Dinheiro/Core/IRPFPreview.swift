/// Ensaio local e descartável. As decisões e avaliações existem apenas nesta prévia.
struct IRPFPreview: Sendable {
    let declaration: IRPFDeclaration
    var debtsCovered = false

    private var history = IRPFDeclarationHistory()
    private var matching: IRPFMatching
    private var valuedItems: [String: IRPFDeclaration.Item] = [:]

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

    init() throws {
        declaration = try Self.example(corrected: false)
        matching = IRPFMatching(items: declaration.items, candidates: [
            IRPFCandidate(id: "pos-horizonte", name: "Fundo Horizonte", kind: .position)
        ])
        _ = history.importDeclaration(declaration)
        try setValuation(index: 0, enabled: true)
        try setValuation(index: 2, enabled: true)
    }

    mutating func decide(index: Int, as decision: IRPFMatch.Decision) throws {
        // Neste exemplo, o único candidato é uma posição que já consta na carteira.
        guard matching.matches.indices.contains(index) else { throw IRPFMatching.Problem.index }
        if decision == .declaredNew, !matching.matches[index].candidates.isEmpty {
            throw IRPFMatching.Problem.candidate
        }
        try matching.decide(index: index, as: decision)
    }

    mutating func setValuation(index: Int, enabled: Bool) throws {
        guard declaration.items.indices.contains(index) else { throw IRPFMatching.Problem.index }
        let item = declaration.items[index]
        guard enabled else {
            valuedItems.removeValue(forKey: item.identity)
            return
        }
        let quote: (cents: Int64, source: String)
        switch item.description {
        case "Fundo Horizonte": quote = (300_000, "Corretora fictícia")
        case "Bicicleta Aurora": quote = (100_000, "Estimativa fictícia de revenda")
        case "Empréstimo Solar": quote = (30_000, "Saldo devedor fictício")
        default: throw IRPFDeclaration.Problem.invalidItem
        }
        guard let valued = item.withCurrentValuation(cents: quote.cents, source: quote.source, date: "2026-12-17")
        else { throw IRPFDeclaration.Problem.invalidValue }
        valuedItems[item.identity] = valued
    }

    mutating func reimport() throws {
        let original = try Self.example(corrected: false)
        var copy = history
        guard case .reimported(version: 1) = copy.importDeclaration(original)
        else { throw IRPFDeclaration.Problem.invalidItem }
        history = copy
    }

    func correction() throws -> IRPFDeclaration {
        try Self.example(corrected: true)
    }

    func comparison() throws -> IRPFDeclarationHistory.Comparison {
        var copy = history
        guard case .newVersion(_, let comparison?) = copy.importDeclaration(try correction())
        else { throw IRPFDeclaration.Problem.invalidItem }
        return comparison
    }

    private static func example(corrected: Bool) throws -> IRPFDeclaration {
        try IRPFDeclaration(text: """
        Exercício: 2026
        Ano-calendário: 2025
        Data-base: 31/12/2025
        CPF do titular: ***.***.***-42
        BENS E DIREITOS
        Grupo: 07
        Código: 01
        Discriminação: Fundo Horizonte
        Situação em 31/12/2024: R$ 2.000,00
        Situação em 31/12/2025: R$ \(corrected ? "2.650,00" : "2.500,00")
        Página: 2
        Grupo: 02
        Código: 99
        Discriminação: \(corrected ? "Câmera Boreal" : "Bicicleta Aurora")
        Situação em 31/12/2024: R$ 0,00
        Situação em 31/12/2025: R$ \(corrected ? "900,00" : "1.200,00")
        Página: 3
        DÍVIDAS E ÔNUS REAIS
        Grupo: 11
        Código: 01
        Discriminação: Empréstimo Solar
        Situação em 31/12/2024: R$ 800,00
        Situação em 31/12/2025: R$ 500,00
        Página: 4
        """, pageCount: 4)
    }
}
