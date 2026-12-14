import Foundation

enum OverviewTrend {
    struct Sample {
        let month: String
        let balance: Decimal
        let ordinal: Int
    }

    /// Janela civil ancorada na última observação, sem transformar lacunas em zeros.
    static func series(_ points: [CashFlowDTO.Point], months: Int) -> [Sample]? {
        guard months == 3 || months == 6, points.count <= 6 else { return nil }
        var samples = [Sample]()
        for point in points {
            guard CivilDate.monthKey(point.month) == point.month,
                  let year = Int(point.month.prefix(4)), let month = Int(point.month.suffix(2))
            else { return nil }
            let ordinal = year * 12 + month
            let balance = point.income.value - point.expenses.value
            guard ordinal > (samples.last?.ordinal ?? 0), balance.isFinite else { return nil }
            samples.append(Sample(month: point.month, balance: balance, ordinal: ordinal))
        }
        guard let last = samples.last else { return [] }
        return samples.filter { last.ordinal - $0.ordinal < months }
    }
}
