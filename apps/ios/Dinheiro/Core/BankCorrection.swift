import Foundation

/// Uma correção local conserva a identidade bancária e só vale para o texto revisado.
struct BankCorrection: Identifiable {
    let id: Int
    let original: String
    private let snapshot: String
    private let source: String
    private let account: String
    var date: String
    var description: String
    var currency: String
    var amount: String

    enum Problem: LocalizedError {
        case stale, format, rejected(String)
        var errorDescription: String? {
            switch self {
            case .stale: "A prévia mudou. Feche e reveja as linhas."
            case .format: "Confira os campos, sem aspas, ponto e vírgula ou quebras de linha."
            case .rejected(let reason): reason
            }
        }
    }

    init?(row: StatementCSV.Row, text: String) {
        let fields = row.original.components(separatedBy: ";")
        guard fields.count == 6, row.line >= 2 else { return nil }
        id = row.line
        original = row.original
        snapshot = text
        source = fields[0]
        account = fields[1]
        date = fields[2]
        description = fields[3]
        currency = fields[4]
        amount = fields[5]
    }

    func applying(to text: String, accounts: [String: String]) throws -> String {
        guard snapshot.utf8.elementsEqual(text.utf8) else { throw Problem.stale }
        var lines = text.replacing("\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.indices.contains(id - 1), lines[id - 1] == original else { throw Problem.stale }
        let fields = [source, account, date, description, currency, amount]
        guard fields.allSatisfy({ !$0.contains(";") && !$0.contains("\"") && !$0.contains(where: \.isNewline) })
        else { throw Problem.format }
        lines[id - 1] = fields.joined(separator: ";")
        let revised = lines.joined(separator: "\n")
        let report: StatementCSV.Report
        do { report = try StatementCSV.preview(revised, accounts: accounts) }
        catch { throw Problem.format }
        guard let row = report.rows.first(where: { $0.line == id }) else { throw Problem.stale }
        if row.status == .rejected { throw Problem.rejected(row.reason ?? "Confira os campos.") }
        // Conflitos e repetições continuam visíveis e bloqueiam a importação.
        return revised
    }
}
