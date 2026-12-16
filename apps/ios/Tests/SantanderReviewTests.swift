import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

struct SantanderReviewTests {
    private let statement = SantanderStatement(
        start: "2026-02-01", end: "2026-03-31",
        opening: 100, closing: 80, credits: 10, debits: 30,
        rows: [
            .init(page: 1, date: "2026-03-02", description: "Padaria", amount: -10, balance: 80),
            .init(page: 1, date: "2026-03-02", description: "Estorno", amount: 10, balance: 90),
            .init(page: 2, date: "2026-03-02", description: "Farmácia", amount: -10, balance: 80),
            .init(page: 2, date: "2026-02-20", description: "Ônibus", amount: -10, balance: 90)
        ]
    )

    @Test func flagsSignedMatchesAcrossPagesWithoutRemovingRows() throws {
        var review = SantanderReview(statement: statement)
        #expect(review.changed.isEmpty)
        #expect(review.possibleDuplicates == [0, 2])

        try review.correct(index: 2, date: "2026-02-20", description: "  Feira  ")
        #expect(review.changed == [2])
        #expect(review.possibleDuplicates == [2, 3])
        #expect(review.rows.map(\.description) == ["Padaria", "Estorno", "Feira", "Ônibus"])
        #expect(review.rows.map(\.page) == statement.rows.map(\.page))
        #expect(review.rows.map(\.amount) == statement.rows.map(\.amount))
        #expect(review.rows.map(\.balance) == statement.rows.map(\.balance))

        try review.correct(index: 2, date: "2026-02-21", description: "Farmácia")
        #expect(review.possibleDuplicates.isEmpty)
        #expect(review.changed == [2])
        try review.correct(index: 2, date: "2026-03-02", description: "Farmácia")
        #expect(review.changed.isEmpty)
        #expect(review.possibleDuplicates == [0, 2])
    }

    @Test func acceptsInclusiveLimitsAndRestoresAllPages() throws {
        var review = SantanderReview(statement: statement)
        let longest = String(repeating: "á", count: 200)
        try review.correct(index: 0, date: statement.end, description: "A")
        try review.correct(index: 3, date: statement.start, description: longest)
        try review.correct(index: 1, date: "2026-03-02", description: "Crédito")
        #expect(review.changed == [0, 1, 3])
        #expect(review.rows[3].description == longest)
        #expect(review.possibleDuplicates.isEmpty)

        review.restoreAll()
        #expect(review.changed.isEmpty)
        #expect(review.possibleDuplicates == [0, 2])
        #expect(review.rows.map(\.date) == statement.rows.map(\.date))
        #expect(review.rows.map(\.description) == statement.rows.map(\.description))
        #expect(review.rows.map(\.balance) == statement.rows.map(\.balance))
    }

    @Test func rejectsInvalidEditsAtomicallyUsingCurrentNeighbors() throws {
        var review = SantanderReview(statement: statement)
        try review.correct(index: 2, date: "2026-02-20", description: "Feira")
        let before = review.rows
        for (index, date, description) in [
            (-1, "2026-03-02", "A"), (4, "2026-02-20", "B"),
            (0, "2026-04-01", "A"), (3, "2026-01-31", "B"),
            (2, "2026-03-03", "A"), (2, "2026-02-19", "B"),
            (3, "2026-02-21", "C"), // Seria válido antes da correção da linha anterior.
            (2, "2026-02-29", "A"), (2, "2026-3-01", "B"), (2, "01/03/2026", "C"),
            (2, "2026-03-01", "   "), (2, "2026-03-01", String(repeating: "A", count: 201)),
            (2, "2026-03-01", "A\nB"), (2, "2026-03-01", "A\u{0}B")
        ] {
            #expect(throws: (any Error).self) {
                try review.correct(index: index, date: date, description: description)
            }
            #expect(review.rows.map(\.date) == before.map(\.date))
            #expect(review.rows.map(\.description) == before.map(\.description))
            #expect(review.changed == [2])
            #expect(review.possibleDuplicates == [2, 3])
        }
    }
}
