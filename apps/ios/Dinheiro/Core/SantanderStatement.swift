import Foundation

/// Reconhece o layout textual em BRL. A conferência prova a aritmética interna,
/// não a autenticidade do documento ou a titularidade de uma conta.
struct SantanderStatement: Codable, Sendable {
    struct Row: Codable, Sendable {
        let page: Int
        let date, description: String
        let amount, balance: Decimal
    }

    let start, end: String
    let opening, closing, credits, debits: Decimal
    let rows: [Row] // ordem do documento, mais recente primeiro

    private static func day(_ raw: Substring) -> String? {
        guard let m = raw.wholeMatch(of: /([0-9]{2})\/([0-9]{2})\/([0-9]{4})/) else { return nil }
        let iso = "\(m.3)-\(m.2)-\(m.1)"
        return CivilDate.display(iso) == String(raw) ? iso : nil
    }

    private static func brl(_ raw: String) -> Decimal? {
        guard let m = raw.wholeMatch(of: /(-?)R\$ ((?:0|[1-9][0-9]{0,2}(?:\.[0-9]{3}){0,3}),[0-9]{2})/) else { return nil }
        return BankBalance.amount(String(m.1) + m.2.replacingOccurrences(of: ".", with: ""))
    }

    static func parse(_ pages: [String]) -> Self? {
        guard (1...12).contains(pages.count), pages.reduce(0, { $0 + $1.utf8.count }) <= 200_000 else { return nil }
        let tables = pages.map { page in
            page.split(whereSeparator: \.isNewline).map {
                $0.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            }.filter { !$0.isEmpty }
        }
        let head = tables[0]
        guard head.count >= 16, head[0] == "EXTRATO DE CONTA",
              head[1].wholeMatch(of: /Agência: [0-9.-]+ \| Conta: [\p{L}0-9.-]+/) != nil,
              head[3].wholeMatch(of: /Nome: [\p{L} .’'-]+/) != nil,
              head[12].wholeMatch(of: /\p{L}+ \p{L}+ \p{L}+/) != nil,
              let period = head[2].wholeMatch(of: /Período: (\S+) a (\S+)/),
              let start = day(period.1), let end = day(period.2), start <= end,
              head[4] == "Saldo inicial", let opening = brl(head[5]),
              head[6] == "Entradas", let credits = brl(head[7]), credits >= 0,
              head[8] == "Saídas", let debits = brl(head[9]), debits >= 0,
              head[10] == "Saldo final", let closing = brl(head[11]),
              opening + credits - debits == closing else { return nil }

        var rows: [Row] = []
        var balance = closing, lastDate = end
        var incoming: Decimal = 0, outgoing: Decimal = 0
        for (index, lines) in tables.enumerated() {
            let header = index == 0 ? 13 : 1
            guard lines.count >= header + 3, lines[header] == "Data Descrição Valor Saldo",
                  lines[header - 1] == head[12],
                  lines.last == "\(index + 1)/\(pages.count)" else { return nil }
            let previousCount = rows.count
            var pending = ""
            for line in lines.dropFirst(header + 1).dropLast() {
                if line == "Hoje" || line == "Ontem" ||
                    line.wholeMatch(of: /(?:Segunda|Terça|Quarta|Quinta|Sexta|Sábado|Domingo), [0-9]{1,2} de \p{L}+/) != nil {
                    guard pending.isEmpty else { return nil }
                    continue
                }
                let startsRow = line.prefixMatch(of: /[0-9]{2}\/[0-9]{2}\/[0-9]{4}(?: |$)/) != nil
                guard startsRow == pending.isEmpty else { return nil }
                pending += (pending.isEmpty ? "" : " ") + line
                guard pending.utf8.count <= 2048 else { return nil }
                if !pending.contains("R$") { continue }
                guard let m = pending.wholeMatch(of: /(\S+) (.+?) (-?R\$ [0-9.,]+) (-?R\$ [0-9.,]+)/),
                      let date = day(m.1), date >= start, date <= lastDate,
                      !m.2.contains("R$"), !m.2.hasSuffix("-"),
                      let amount = brl(String(m.3)), amount != 0,
                      let reported = brl(String(m.4)), reported == balance else { return nil }
                rows.append(Row(page: index + 1, date: date, description: String(m.2),
                                amount: amount, balance: reported))
                // Desfaz o movimento para conferir também a passagem entre páginas.
                balance -= amount
                if amount > 0 { incoming += amount } else { outgoing -= amount }
                pending = ""
                lastDate = date
            }
            guard pending.isEmpty, rows.count > previousCount else { return nil }
        }
        guard balance == opening, incoming == credits, outgoing == debits else { return nil }
        return Self(start: start, end: end, opening: opening, closing: closing,
                    credits: credits, debits: debits, rows: rows)
    }
}
