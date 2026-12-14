import Foundation

/// Cobertura de reserva de emergência, em unidades monetárias exatas de uma
/// mesma moeda (no máximo duas casas decimais). Sem preencher lacunas:
/// qualquer entrada fora do contrato devolve `nil`.
struct ReserveCoverage {
    /// Meses cobertos pelo valor disponível, sem arredondar.
    let months: Decimal
    /// Valor da meta: monthly * goalMonths, na mesma moeda.
    let target: Decimal
    /// max(0, target - available), sem passar por divisão.
    let gap: Decimal
    /// min(1, available / target), razão entre 0 e 1.
    let progress: Decimal

    /// Arredonda a média uma única vez, para cima, antes de calcular a meta.
    static func monthlyBudget(_ expenses: [Decimal]) -> Decimal? {
        guard !expenses.isEmpty, expenses.allSatisfy(validAmount) else { return nil }
        var mean = expenses.reduce(0, +) / Decimal(expenses.count)
        var budget = Decimal()
        NSDecimalRound(&budget, &mean, 2, .up)
        return budget > 0 ? budget : nil
    }

    private static func validAmount(_ value: Decimal) -> Bool {
        guard value.isFinite, value >= 0, value < Decimal(1 << 46) else { return false }
        var amount = value, rounded = Decimal()
        NSDecimalRound(&rounded, &amount, 2, .plain)
        return rounded == value
    }

    /// `available` e `monthly` são unidades monetárias da mesma moeda, não
    /// negativos, cada um abaixo de 2^46, com no máximo duas casas decimais
    /// (verificadas por arredondamento NSDecimalRound e isFinite). A meta é
    /// 1...24 meses. Quando a revisão estiver completa (`complete == true`),
    /// calcula a cobertura; qualquer outra condição devolve `nil` em vez de
    /// estimar.
    static func calculate(available: Decimal, monthly: Decimal, goalMonths: Int, complete: Bool) -> ReserveCoverage? {
        guard complete, validAmount(available), validAmount(monthly), monthly > 0,
              (1...24).contains(goalMonths) else { return nil }

        let target = monthly * Decimal(goalMonths)
        let months = available / monthly
        let gap = max(0, target - available)
        let progress = min(1, available / target)
        return ReserveCoverage(months: months, target: target, gap: gap, progress: progress)
    }
}
