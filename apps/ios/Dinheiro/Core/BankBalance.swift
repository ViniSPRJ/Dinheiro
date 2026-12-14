import Foundation

/// Conferência do saldo de uma única conta sintética, em BRL ou USD, a partir de um relatório já revisado.
/// expected = opening + créditos − débitos; difference = closing − expected.
struct BankBalance: Equatable, Sendable {
    let expected: Decimal
    let difference: Decimal

    private static let currencies: Set<String> = ["BRL", "USD"]

    /// Retorna nil quando algo impede a conferência: moeda fora de BRL/USD, saldo fora do formato,
    /// relatório vazio, linha que não esteja aceita (pendente, repetida, rejeitada ou em conflito),
    /// linha de outra moeda ou de mais de uma conta.
    static func check(opening: String, closing: String, report: StatementCSV.Report, currency: String) -> BankBalance? {
        guard currencies.contains(currency),
              let start = amount(opening),
              let end = amount(closing),
              !report.rows.isEmpty,
              report.rows.allSatisfy({ $0.status == .accepted })
        else { return nil }

        // Linha aceita tem seis colunas: origem;conta;data;descricao;moeda;valor.
        var accounts = Set<String>()
        for row in report.rows {
            let parts = row.original.components(separatedBy: ";")
            guard parts.count == 6, parts[4] == currency else { return nil }
            accounts.insert(parts[1])
        }
        guard accounts.count == 1 else { return nil }

        guard report.credits.keys.allSatisfy({ $0 == currency }),
              report.debits.keys.allSatisfy({ $0 == currency })
        else { return nil }

        let credits = report.credits[currency] ?? 0
        let debits = report.debits[currency] ?? 0
        let expected = start + credits - debits
        return BankBalance(expected: expected, difference: end - expected)
    }

    /// Saldo com sinal opcional, vírgula decimal, dois dígitos decimais e até 12 inteiros, sem milhar.
    private static func amount(_ text: String) -> Decimal? {
        guard text.wholeMatch(of: /-?[0-9]{1,12},[0-9]{2}/) != nil else { return nil }
        return Decimal(string: text.replacing(",", with: "."))
    }
}
