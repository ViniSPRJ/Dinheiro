import Foundation

/// Parser puro do texto já extraído de uma declaração fictícia do IRPF.
/// Valores declarados são históricos e nunca são copiados para currentValuation.
public struct IRPFDeclaration: Sendable {
    public let exercise: Int
    public let calendarYear: Int
    public let baseDate: String
    public let maskedTaxpayer: String
    public let pageCount: Int
    public let items: [Item]

    public enum Section: String, Hashable, Sendable { case assets = "Bens e Direitos", debts = "Dívidas e Ônus Reais" }

    public struct Item: Hashable, Sendable {
        public let exercise: Int
        public let baseDate: String
        public let maskedTaxpayer: String
        public let section: Section
        public let group: String
        public let code: String
        public let description: String
        /// nil indica que o texto não declarou moeda; não se presume BRL.
        public let currency: String?
        public let previousYearCents: Int64
        public let baseYearCents: Int64
        public let page: Int
        public let currentValuationCents: Int64?
        public let currentValuationSource: String?
        public let currentValuationDate: String?

        /// Identidade estável: exercício + titular mascarado + grupo/código + discriminação
        /// normalizada (Unicode canônico, sem diacríticos, caixa ignorada e espaços colapsados).
        public var identity: String {
            let normalized = description.precomposedStringWithCanonicalMapping
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return [String(exercise), maskedTaxpayer, group, code, normalized].joined(separator: "|")
        }

        public func withCurrentValuation(cents: Int64, source: String, date: String) -> Item? {
            guard cents >= 0, !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  Self.validDate(date) else { return nil }
            return Item(exercise: exercise, baseDate: baseDate, maskedTaxpayer: maskedTaxpayer,
                        section: section, group: group, code: code, description: description,
                        currency: currency, previousYearCents: previousYearCents, baseYearCents: baseYearCents,
                        page: page, currentValuationCents: cents,
                        currentValuationSource: source, currentValuationDate: date)
        }

        private static func validDate(_ date: String) -> Bool {
            date.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil && CivilDate.display(date) != nil
        }
    }

    public enum Problem: Error, Equatable, Sendable {
        case missingSheets, malformedHeader, exercise(expected: Int, actual: Int)
        case invalidBaseDate, unmaskedTaxpayer, invalidPageRange, invalidItem
        case ambiguousCurrency, invalidValue
    }

    /// Texto sintético esperado: cabeçalho e fichas com linhas `Página: N`; cada item
    /// contém Grupo, Código, Discriminação e as duas situações de 31/12. Somente BRL
    /// explícito é aceito; sem símbolo, moeda permanece ausente. Não lê arquivos nem PDFs.
    public init(text: String, pageCount: Int, requiredExercise: Int = 2026) throws {
        guard (1...500).contains(pageCount) else { throw Problem.invalidPageRange }
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.contains(where: { $0.caseInsensitiveCompare("BENS E DIREITOS") == .orderedSame }),
              lines.contains(where: { $0.caseInsensitiveCompare("DÍVIDAS E ÔNUS REAIS") == .orderedSame || $0.caseInsensitiveCompare("DIVIDAS E ONUS REAIS") == .orderedSame })
        else { throw Problem.missingSheets }
        guard let exerciseLine = lines.first(where: { $0.hasPrefix("Exercício:") }),
              let exercise = Int(exerciseLine.dropFirst("Exercício:".count).trimmingCharacters(in: .whitespaces)),
              let yearLine = lines.first(where: { $0.hasPrefix("Ano-calendário:") }),
              let year = Int(yearLine.dropFirst("Ano-calendário:".count).trimmingCharacters(in: .whitespaces)),
              let dateLine = lines.first(where: { $0.hasPrefix("Data-base:") }),
              let taxpayerLine = lines.first(where: { $0.hasPrefix("CPF do titular:") })
        else { throw Problem.malformedHeader }
        guard exercise == requiredExercise else { throw Problem.exercise(expected: requiredExercise, actual: exercise) }
        guard year == exercise - 1, dateLine == "Data-base: 31/12/\(year)" else { throw Problem.invalidBaseDate }
        let taxpayer = String(taxpayerLine.dropFirst("CPF do titular:".count)).trimmingCharacters(in: .whitespaces)
        guard taxpayer.wholeMatch(of: /\*{3}\.\*{3}\.\*{3}-[0-9]{2}/) != nil else { throw Problem.unmaskedTaxpayer }

        var section: Section?
        var fields: [String: String] = [:]
        var parsed: [Item] = []
        func emit(_ fields: [String: String], section: Section?) throws {
            guard !fields.isEmpty else { return }
            guard let section, let group = fields["Grupo"], group.wholeMatch(of: /[0-9]{2}/) != nil,
                  let code = fields["Código"], code.wholeMatch(of: /[0-9]{2}/) != nil,
                  let description = fields["Discriminação"], !description.isEmpty,
                  let pageText = fields["Página"], let page = Int(pageText),
                  let previous = fields["Anterior"], let base = fields["Base"] else { throw Problem.invalidItem }
            guard (1...pageCount).contains(page) else { throw Problem.invalidPageRange }
            let prev = try Self.parseAmount(previous)
            let current = try Self.parseAmount(base)
            guard prev.currency == current.currency else { throw Problem.ambiguousCurrency }
            parsed.append(Item(exercise: exercise, baseDate: "31/12/\(year)", maskedTaxpayer: taxpayer,
                               section: section, group: group, code: code, description: description,
                               currency: prev.currency, previousYearCents: prev.cents, baseYearCents: current.cents,
                               page: page, currentValuationCents: nil, currentValuationSource: nil,
                               currentValuationDate: nil))
        }

        for line in lines {
            if line.caseInsensitiveCompare("BENS E DIREITOS") == .orderedSame {
                try emit(fields, section: section); fields = [:]; section = .assets; continue
            }
            if line.caseInsensitiveCompare("DÍVIDAS E ÔNUS REAIS") == .orderedSame || line.caseInsensitiveCompare("DIVIDAS E ONUS REAIS") == .orderedSame {
                try emit(fields, section: section); fields = [:]; section = .debts; continue
            }
            guard section != nil, let separator = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<separator]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: separator)...]).trimmingCharacters(in: .whitespaces)
            if key == "Grupo", fields["Grupo"] != nil { try emit(fields, section: section); fields = [:] }
            switch key {
            case "Grupo", "Código", "Discriminação", "Página": fields[key] = value
            case "Situação em 31/12/\(year - 1)": fields["Anterior"] = value
            case "Situação em 31/12/\(year)": fields["Base"] = value
            default: break
            }
        }
        try emit(fields, section: section)
        guard !parsed.isEmpty else { throw Problem.invalidItem }
        guard Set(parsed.map(\.identity)).count == parsed.count else { throw Problem.invalidItem }
        self.exercise = exercise; calendarYear = year; baseDate = "31/12/\(year)"
        maskedTaxpayer = taxpayer; self.pageCount = pageCount; items = parsed
    }

    private static func parseAmount(_ raw: String) throws -> (cents: Int64, currency: String?) {
        let value = raw.trimmingCharacters(in: .whitespaces)
        let currency: String?
        let number: String
        if value.hasPrefix("R$ ") { currency = "BRL"; number = String(value.dropFirst(3)) }
        else if value.contains("$") || value.localizedCaseInsensitiveContains("USD") || value.localizedCaseInsensitiveContains("EUR") {
            throw Problem.ambiguousCurrency
        } else { currency = nil; number = value }
        guard number.wholeMatch(of: /(?:[0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+),[0-9]{2}/) != nil else { throw Problem.invalidValue }
        let digits = number.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "")
        guard let cents = Int64(digits) else { throw Problem.invalidValue }
        return (cents, currency)
    }
}

/// Snapshot imutável em memória; reimportações exatas são idempotentes e retificações
/// acrescentam versão e comparação item a item, sem substituir a anterior.
public struct IRPFDeclarationHistory: Sendable {
    public enum Change: Equatable, Sendable {
        case included(String), removed(String)
        case valueChanged(String, oldPreviousCents: Int64, newPreviousCents: Int64, oldBaseCents: Int64, newBaseCents: Int64)
    }
    public struct Comparison: Sendable { public let changes: [Change] }
    public private(set) var versions: [IRPFDeclaration] = []
    public enum ImportResult { case reimported(version: Int), newVersion(version: Int, comparison: Comparison?) }

    public init() {}
    public mutating func importDeclaration(_ declaration: IRPFDeclaration) -> ImportResult {
        if let exact = versions.firstIndex(where: { $0.exercise == declaration.exercise && $0.items.map(\.identity).sorted() == declaration.items.map(\.identity).sorted() && Self.sameValues($0.items, declaration.items) }) {
            return .reimported(version: exact + 1)
        }
        let previous = versions.last(where: { $0.exercise == declaration.exercise })
        let comparison = previous.map { old in Self.compare(old.items, declaration.items) }
        versions.append(declaration)
        return .newVersion(version: versions.count, comparison: comparison)
    }

    private struct Values: Equatable { let previous: Int64; let base: Int64 }
    private static func sameValues(_ a: [IRPFDeclaration.Item], _ b: [IRPFDeclaration.Item]) -> Bool {
        let left = Dictionary(uniqueKeysWithValues: a.map { ($0.identity, Values(previous: $0.previousYearCents, base: $0.baseYearCents)) })
        let right = Dictionary(uniqueKeysWithValues: b.map { ($0.identity, Values(previous: $0.previousYearCents, base: $0.baseYearCents)) })
        return left == right
    }
    private static func compare(_ old: [IRPFDeclaration.Item], _ new: [IRPFDeclaration.Item]) -> Comparison {
        let before = Dictionary(uniqueKeysWithValues: old.map { ($0.identity, $0) })
        let after = Dictionary(uniqueKeysWithValues: new.map { ($0.identity, $0) })
        var changes = after.keys.filter { before[$0] == nil }.sorted().map(Change.included)
        changes += before.keys.filter { after[$0] == nil }.sorted().map(Change.removed)
        for key in Set(before.keys).intersection(Set(after.keys)).sorted() {
            if before[key]!.previousYearCents != after[key]!.previousYearCents || before[key]!.baseYearCents != after[key]!.baseYearCents {
                changes.append(.valueChanged(key,
                    oldPreviousCents: before[key]!.previousYearCents, newPreviousCents: after[key]!.previousYearCents,
                    oldBaseCents: before[key]!.baseYearCents, newBaseCents: after[key]!.baseYearCents))
            }
        }
        return Comparison(changes: changes)
    }
}
