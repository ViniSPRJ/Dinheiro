import Foundation

/// Conversão de uma única conta fictícia. Nenhuma moeda é inferida do valor.
struct BankMapping: Equatable {
    var date = -1
    var description = -1
    var amount = -1
    var id = -1
    var account = ""
    var decimalComma = true
    var dayFirst = true

    private struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ reason: String) { errorDescription = reason }
    }

    private static func key(_ header: String) -> String {
        header.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .trimmingCharacters(in: .whitespaces).lowercased()
    }

    private static let labels = [
        ["data", "data lancamento", "data de lancamento", "date", "posted date"],
        ["descricao", "desc", "historico", "lancamento", "description", "memo"],
        ["valor", "valor lancamento", "valor do lancamento", "amount"],
        ["id", "origem", "fitid", "documento", "transaction id"]
    ]

    static func suggested(_ headers: [String]) -> BankMapping {
        var mapping = BankMapping()
        let keys = headers.map(key)
        func unique(_ role: Int) -> Int {
            let matches = keys.indices.filter { labels[role].contains(keys[$0]) }
            return matches.count == 1 ? matches[0] : -1
        }
        mapping.date = unique(0)
        mapping.description = unique(1)
        mapping.amount = unique(2)
        mapping.id = unique(3)
        return mapping
    }

    func convert(_ text: String) throws -> String {
        guard text.utf8.count <= 262144, !text.contains("\"") else {
            throw Problem("Use até 256 KiB sem aspas.")
        }
        let raw = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        var lines = raw.replacing("\r\n", with: "\n").components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        guard (2...1001).contains(lines.count), lines.allSatisfy({
            $0.utf8.count <= 2048 && $0.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
        }) else { throw Problem("Use um cabeçalho e até 1.000 linhas de até 2 KiB cada.") }
        let keys = lines[0].components(separatedBy: ";").map(Self.key)
        let selected = [date, description, amount] + (id == -1 ? [] : [id])
        guard (3...12).contains(keys.count), Set(keys).count == keys.count,
              !keys.contains(""), selected.allSatisfy(keys.indices.contains),
              Set(selected).count == selected.count else {
            throw Problem("Escolha colunas diferentes. Use de 3 a 12 cabeçalhos únicos.")
        }
        guard let currency = ["A": "BRL", "C": "USD"][account] else {
            throw Problem("Escolha a conta e confira a moeda.")
        }
        for (index, key) in keys.enumerated() {
            if let role = Self.labels.firstIndex(where: { $0.contains(key) }) {
                guard [date, description, amount, id][role] == index else {
                    throw Problem("O mapeamento diverge do cabeçalho da coluna \(index + 1).")
                }
            } else if !["categoria", "category", "observacao", "notas", "notes", "referencia"].contains(key) {
                guard selected.contains(index),
                      !key.contains(/conta|account|moeda|currency|saldo|balance|debito|credito|debit|credit|tipo|type|sinal|natureza|brl|usd|\$|d\/c|c\/d/),
                      !["dc", "cd", "d", "c"].contains(key) else {
                    throw Problem("Coluna \(index + 1) incompatível. Use um extrato de uma conta com valor assinado.")
                }
            }
        }
        var output = ["origem;conta;data;descricao;moeda;valor"]
        for index in 1..<lines.count {
            let fields = lines[index].components(separatedBy: ";")
            let failure = Problem("Linha \(index + 1) inválida. Confira as colunas, a data e o valor com dois decimais.")
            guard fields.count == keys.count else { throw failure }
            var civil = fields[date]
            if dayFirst {
                guard civil.wholeMatch(of: /[0-9]{2}\/[0-9]{2}\/[0-9]{4}/) != nil else { throw failure }
                civil = civil.components(separatedBy: "/").reversed().joined(separator: "-")
            }
            let rawValue = fields[amount]
            let negative = rawValue.hasPrefix("-")
            let unsigned = negative ? String(rawValue.dropFirst()) : rawValue
            let parts = unsigned.components(separatedBy: decimalComma ? "," : ".")
            guard parts.count == 2, parts[1].wholeMatch(of: /[0-9]{2}/) != nil else { throw failure }
            let whole = decimalComma ? parts[0] : parts[0].replacing(",", with: ".")
            guard decimalComma || !parts[0].contains("."),
                  EntryDraft.parseAmount(whole + "," + parts[1]) != nil,
                  EntryDraft.isCivilDate(civil) else { throw failure }
            let value = (negative ? "-" : "") + whole.replacing(".", with: "") + "," + parts[1]
            output.append([id == -1 ? "" : fields[id], account, civil, fields[description], currency, value].joined(separator: ";"))
        }
        let csv = output.joined(separator: "\n")
        let report = try StatementCSV.preview(csv, accounts: [account: currency])
        if let row = report.rows.first(where: { $0.status == .rejected }) {
            throw Problem("Linha \(row.line) — " + (row.reason ?? "Confira os dados."))
        }
        return csv
    }
}
