import Foundation

/// In-memory preview for one synthetic account directory and source namespace.
/// Restricted dialect: UTF-8, semicolon, decimal comma, one physical line per record.
enum StatementCSV {
    enum Problem: Error { case size, header, unsupportedFormat }
    enum Status: String, Sendable {
        case accepted = "Aceita", duplicate = "Repetida", rejected = "Rejeitada"
        case review = "Conferir", conflict = "Conflito"
    }
    struct Row: Sendable {
        let line: Int
        let original: String
        let status: Status
        let reason: String?
        let normalized: String?
    }
    struct Report: Sendable {
        let rows: [Row]
        let credits: [String: Decimal]
        let debits: [String: Decimal]
    }

    private struct Identity: Hashable {
        let account: String
        let source: String
    }
    private struct Content: Hashable {
        let account: String
        let date: String
        let description: String
        let currency: String
        let amount: Decimal
    }
    private struct Record {
        let identity: Identity?
        let content: Content
        var fingerprint: Content {
            let name = content.description.split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ").lowercased()
            return Content(account: content.account, date: content.date, description: name,
                           currency: content.currency, amount: content.amount)
        }
    }

    private static func parse(_ text: String) throws -> [String] {
        guard text.utf8.count <= 256 * 1024 else { throw Problem.size }
        let input = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        // Reject ambiguous multiline or quoted records as a whole. Never parse their fragments.
        guard !input.contains("\"") else { throw Problem.unsupportedFormat }
        var lines = input.replacing("\r\n", with: "\n").components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        guard lines.first == "origem;conta;data;descricao;moeda;valor" else { throw Problem.header }
        guard (2...1001).contains(lines.count), lines.allSatisfy({ $0.utf8.count <= 2048 }) else {
            throw Problem.size
        }
        return Array(lines.dropFirst())
    }

    private static func record(_ raw: String, accounts: [String: String]) -> (Record?, String?) {
        let parts = raw.components(separatedBy: ";")
        guard parts.count == 6 else { return (nil, "Esperadas seis colunas.") }
        let id = parts[0], account = parts[1], date = parts[2], name = parts[3], code = parts[4]
        guard raw.rangeOfCharacter(from: .controlCharacters) == nil,
              id.wholeMatch(of: /[a-zA-Z0-9_.:-]{0,100}/) != nil else {
            return (nil, "Identificador ou caractere inválido.")
        }
        guard let currency = accounts[account] else { return (nil, "Conta desconhecida.") }
        guard code == currency, EntryDraft.supportedCurrencies.contains(code) else {
            return (nil, "Moeda incompatível com a conta.")
        }
        guard EntryDraft.isCivilDate(date) else { return (nil, "Data inválida.") }
        guard EntryDraft.isValidDescription(name), !["=", "+", "-", "@"].contains(String(name.prefix(1))) else {
            return (nil, "Descrição inválida ou fórmula.")
        }
        let debit = parts[5].hasPrefix("-")
        let amount = debit ? String(parts[5].dropFirst()) : parts[5]
        guard amount.wholeMatch(of: /[0-9]{1,12},[0-9]{2}/) != nil,
              let magnitude = EntryDraft.parseAmount(amount) else {
            return (nil, "Informe valor não nulo com vírgula e dois decimais.")
        }
        let content = Content(account: account, date: date, description: name,
                              currency: code, amount: debit ? -magnitude : magnitude)
        return (Record(identity: id.isEmpty ? nil : Identity(account: account, source: id),
                       content: content), nil)
    }

    /// Existing rows must come from the same synthetic owner, server and origin.
    static func preview(_ text: String, accounts: [String: String], existing: String? = nil) throws -> Report {
        let lines = try parse(text)
        let records = lines.map { record($0, accounts: accounts) }
        let previous = try existing.map { try parse($0) } ?? []
        var known = Set<Identity>()
        var contents = [Identity: Set<Content>]()
        var counts = [Content: Int]()
        var previousWithoutID = Set<Content>()
        func index(_ item: Record) {
            counts[item.fingerprint, default: 0] += 1
            if let id = item.identity { contents[id, default: []].insert(item.content) }

        }
        for raw in previous {
            guard let item = record(raw, accounts: accounts).0 else { throw Problem.unsupportedFormat }
            index(item)
            if let id = item.identity { known.insert(id) }
            else { previousWithoutID.insert(item.fingerprint) }
        }
        for (item, _) in records { if let item { index(item) } }

        var credits = [String: Decimal](), debits = [String: Decimal]()
        let rows = lines.indices.map { offset -> Row in
            let (item, issue) = records[offset]
            func row(_ status: Status, _ reason: String? = nil) -> Row {
                let normalized = item.map {
                    $0.content.date + " · " + $0.content.account + " · " + Money($0.content.amount).formatted($0.content.currency)
                }
                return Row(line: offset + 2, original: lines[offset], status: status,
                           reason: reason, normalized: normalized)
            }
            guard let item else { return row(.rejected, issue) }
            if let id = item.identity, contents[id, default: []].count > 1 {
                return row(.conflict, "Mesma origem e conta com dados divergentes.")
            }
            if let id = item.identity, !known.insert(id).inserted {
                return row(.duplicate, "Origem e conteúdo já encontrados nesta conta.")
            }
            if previousWithoutID.contains(item.fingerprint) ||
                (item.identity == nil && counts[item.fingerprint, default: 0] > 1) {
                return row(.review, "Coincidência sem identificador confirmado.")
            }
            let value = item.content
            if value.amount > 0 { credits[value.currency, default: 0] += value.amount }
            else { debits[value.currency, default: 0] -= value.amount }
            return row(.accepted)
        }
        return Report(rows: rows, credits: credits, debits: debits)
    }
}
