import Foundation

/// Hipótese local de orçamento. O saldo livre informado é uma conferência independente.
enum GoalBudgetInput {
    static let header = "data;moeda;renda;essenciais;discricionarias;compromissos;reservas;livre"

    enum Problem: LocalizedError {
        case unconfirmed, format, dates, row(Int), mismatch(Int)

        var errorDescription: String? {
            switch self {
            case .unconfirmed: "Confirme que os dados fictícios estão completos e as categorias não se sobrepõem."
            case .format: "Confira o cabeçalho, o separador e o limite de 256 KiB."
            case .dates: "Informe uma única linha para cada data de aporte da projeção, sem datas adicionais."
            case .row(let line): "Linha \(line) inválida. Confira a moeda da meta, as oito colunas e os centavos."
            case .mismatch(let line): "Linha \(line) com saldo livre divergente. Confira a renda, os gastos e as reservas."
            }
        }
    }

    static func assess(_ text: String, result: GoalSimulation.Result, confirmed: Bool) throws -> GoalCashFlow {
        guard confirmed else { throw Problem.unconfirmed }
        guard text.utf8.count <= 262_144 else { throw Problem.format }
        var lines = text.replacing("\r\n", with: "\n").components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        guard let first = lines.first else { throw Problem.format }
        let separator = first.contains("\t") ? "\t" : ";"
        guard first == header.replacing(";", with: separator) else { throw Problem.format }
        guard lines.count == result.points.count, lines.count > 1 else { throw Problem.dates }

        var months = [GoalCashFlow.Month]()
        for (index, line) in lines.enumerated().dropFirst() {
            let fields = line.components(separatedBy: separator)
            guard fields.count == 8, fields[1] == result.currency,
                  let income = LedgerProof.amount(fields[2]), let essential = LedgerProof.amount(fields[3]),
                  let discretionary = LedgerProof.amount(fields[4]), let commitments = LedgerProof.amount(fields[5]),
                  let reserved = LedgerProof.amount(fields[6]), let free = LedgerProof.amount(fields[7]),
                  [income, essential, discretionary, commitments, reserved].allSatisfy(GoalSimulation.valid)
            else { throw Problem.row(index + 1) }
            let month = GoalCashFlow.Month(date: fields[0], currency: fields[1], income: income,
                essential: essential, discretionary: discretionary, commitments: commitments,
                reserved: reserved, complete: confirmed, residual: 0)
            guard month.free == free else { throw Problem.mismatch(index + 1) }
            months.append(month)
        }
        guard let flow = GoalCashFlow.assess(result, currency: result.currency, months: months)
        else { throw Problem.dates }
        return flow
    }
}
