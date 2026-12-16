import Foundation

/// Lote de importação de uma única conta, pronto para prévia ou confirmação.
struct BankImportDraft: Codable, Sendable, Equatable {
    let source: String
    let accountId: String
    let currency: String
    let rows: [BankImportRow]
    var pdfVersion: String? = nil
}

/// Linha de extrato. `amount` usa ponto decimal, dois dígitos e sinal negativo para débito.
struct BankImportRow: Codable, Sendable, Equatable {
    let sourceId: String
    let date: String
    let description: String
    let amount: String
}

/// Resultado do servidor, na mesma ordem das linhas enviadas.
struct BankImportResult: Codable, Sendable {
    let batchId: String
    let confirmed: Bool
    let rows: [BankImportOutcome]
    var reversed: Bool? = nil
}

struct BankImportOutcome: Codable, Sendable, Equatable {
    let status: String
    let transactionId: String?
}

enum BankImportError: Error, Equatable {
    case missingAccount
    case rowCount
    case notAccepted
    case malformedRow
    case mixedAccounts
    case mixedCurrencies
    case unsupportedCurrency
    case missingSourceId
    case sourceIdTooLong
    case duplicateSourceId
    case invalidDate
    case invalidDescription
    case invalidAmount
}

extension BankImportDraft {
    /// Converte um relatório totalmente aceito em lote de uma conta. Não aceita linhas pendentes,
    /// repetidas, rejeitadas ou em conflito, nem mistura de contas ou moedas.
    static func make(report: StatementCSV.Report, accountId: String, source: String) throws -> BankImportDraft {
        guard source.wholeMatch(of: /[a-z0-9_.-]{1,48}/) != nil else { throw BankImportError.missingSourceId }
        guard !accountId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BankImportError.missingAccount
        }
        guard (1...200).contains(report.rows.count) else {
            throw BankImportError.rowCount
        }
        guard report.rows.allSatisfy({ $0.status == .accepted }) else {
            throw BankImportError.notAccepted
        }

        // Linha aceita tem seis colunas: origem;conta;data;descricao;moeda;valor.
        var sourceAccounts = Set<String>()
        var currencies = Set<String>()
        var parsed: [[String]] = []
        for row in report.rows {
            let parts = row.original.components(separatedBy: ";")
            guard parts.count == 6 else { throw BankImportError.malformedRow }
            sourceAccounts.insert(parts[1])
            currencies.insert(parts[4])
            parsed.append(parts)
        }
        guard sourceAccounts.count == 1 else { throw BankImportError.mixedAccounts }
        guard currencies.count == 1 else { throw BankImportError.mixedCurrencies }
        guard let currency = currencies.first, ["BRL", "USD"].contains(currency) else {
            throw BankImportError.unsupportedCurrency
        }

        var rows: [BankImportRow] = []
        rows.reserveCapacity(parsed.count)
        for parts in parsed {
            let sourceId = parts[0]
            guard !sourceId.isEmpty else { throw BankImportError.missingSourceId }
            guard sourceId.count <= 100 else { throw BankImportError.sourceIdTooLong }

            let date = parts[2]
            guard EntryDraft.isCivilDate(date), date.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil else {
                throw BankImportError.invalidDate
            }

            let description = parts[3]
            guard !description.isEmpty, description.count <= 500, EntryDraft.isValidDescription(description) else {
                throw BankImportError.invalidDescription
            }

            // Valor de origem: sinal opcional, vírgula decimal e dois dígitos. Saída: ponto decimal.
            let raw = parts[5]
            let debit = raw.hasPrefix("-")
            let unsigned = debit ? String(raw.dropFirst()) : raw
            guard unsigned.wholeMatch(of: /[0-9]{1,12},[0-9]{2}/) != nil else {
                throw BankImportError.invalidAmount
            }
            let amount = (debit ? "-" : "") + unsigned.replacing(",", with: ".")
            guard amount.wholeMatch(of: /-?[0-9]{1,12}\.[0-9]{2}/) != nil else {
                throw BankImportError.invalidAmount
            }

            rows.append(BankImportRow(sourceId: sourceId, date: date, description: description, amount: amount))
        }

        guard Set(rows.map(\.sourceId)).count == rows.count else {
            throw BankImportError.duplicateSourceId
        }
        return BankImportDraft(source: source, accountId: accountId, currency: currency, rows: rows)
    }
}
