import Foundation

/// Índices identificam linhas apenas enquanto o documento estiver aberto.
struct SantanderReview {
    private let statement: SantanderStatement
    private(set) var rows: [SantanderStatement.Row]
    private(set) var changed = Set<Int>()
    private(set) var possibleDuplicates = Set<Int>()

    init(statement: SantanderStatement) {
        self.statement = statement
        rows = statement.rows
        flagMatches()
    }

    enum Problem: Error { case date, text, index }

    mutating func correct(index: Int, date: String, description: String) throws {
        guard rows.indices.contains(index) else { throw Problem.index }
        let latest = index == 0 ? statement.end : rows[index - 1].date
        let earliest = index + 1 == rows.count ? statement.start : rows[index + 1].date
        guard date.utf8.count == 10, CivilDate.display(date) != nil,
              earliest <= date, date <= latest else { throw Problem.date }
        let text = description.trimmingCharacters(in: .whitespaces)
        let original = statement.rows[index]
        guard text == original.description || ((1...200).contains(text.count) &&
              text.utf8.count <= 2048 &&
              text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil)
        else { throw Problem.text }

        rows[index] = .init(page: original.page, date: date, description: text,
                            amount: original.amount, balance: original.balance)
        if date == original.date && text == original.description {
            changed.remove(index)
        } else {
            changed.insert(index)
        }
        flagMatches()
    }

    mutating func restoreAll() {
        self = Self(statement: statement)
    }

    private struct Match: Hashable {
        let date: String
        let amount: Decimal
    }

    private mutating func flagMatches() {
        let groups = Dictionary(grouping: rows.indices) {
            Match(date: rows[$0].date, amount: rows[$0].amount)
        }
        possibleDuplicates = Set(groups.values.filter { $0.count > 1 }.joined())
    }
}
