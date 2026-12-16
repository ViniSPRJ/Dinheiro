import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

struct PDFDecisionsTests {
    private func entry(_ id: String) -> WealthLedger.Entry {
        WealthLedger.Entry(
            id: id, date: "2026-05-03", description: "Movimento sintético", kind: "Saída",
            currency: "BRL", amount: Money(10), from: "checking-synthetic", to: nil, interest: Money(0)
        )
    }

    private func lines(_ candidateIDs: [[String]]) -> [PDFReconciliation.Line] {
        candidateIDs.enumerated().map { index, ids in
            PDFReconciliation.Line(index: index, status: ids.isEmpty ? .noMatch : .candidate,
                                   candidates: ids.map(entry))
        }
    }

    @Test func beginsPendingAndNeverChoosesCandidatesAutomatically() throws {
        let decisions = try PDFDecisions(lines: lines([["entry-a"], ["entry-b", "entry-c"], []]))

        #expect((0..<3).map { decisions.choice(for: $0) } == [.pending, .pending, .pending])
        #expect(decisions.linkedCount == 0)
        #expect(decisions.distinctCount == 0)
        #expect(decisions.pendingCount == 3)
        #expect(decisions.owner(of: "entry-a") == nil)
    }

    @Test func distinctIsAllowedWithoutCandidatesAndCountersTrackAllChoices() throws {
        var decisions = try PDFDecisions(lines: lines([["entry-a"], []]))

        try decisions.set(.distinct, for: 1)
        try decisions.set(.linked("entry-a"), for: 0)

        #expect(decisions.choice(for: 0) == .linked("entry-a"))
        #expect(decisions.choice(for: 1) == .distinct)
        #expect(decisions.owner(of: "entry-a") == 0)
        #expect(decisions.linkedCount == 1)
        #expect(decisions.distinctCount == 1)
        #expect(decisions.pendingCount == 0)
    }

    @Test func candidateCannotBeLinkedByTwoRowsEvenAcrossPages() throws {
        var decisions = try PDFDecisions(lines: lines([["shared-entry"], ["shared-entry"]]))
        try decisions.set(.linked("shared-entry"), for: 0)

        #expect(throws: APIError.invalidResponse) { try decisions.set(.linked("shared-entry"), for: 1) }
        #expect(decisions.choice(for: 0) == .linked("shared-entry"))
        #expect(decisions.choice(for: 1) == .pending)
        #expect(decisions.owner(of: "shared-entry") == 0)
        #expect(decisions.linkedCount == 1)
        #expect(decisions.pendingCount == 1)
    }

    @Test func changingLinkReleasesOldCandidateAndFailedChangeIsAtomic() throws {
        var decisions = try PDFDecisions(lines: lines([["entry-a", "entry-b"], ["entry-a"]]))
        try decisions.set(.linked("entry-a"), for: 0)

        #expect(throws: APIError.invalidResponse) { try decisions.set(.linked("entry-a"), for: 1) }
        #expect(decisions.choice(for: 0) == .linked("entry-a"))
        #expect(decisions.owner(of: "entry-a") == 0)

        try decisions.set(.linked("entry-b"), for: 0)
        #expect(decisions.choice(for: 0) == .linked("entry-b"))
        #expect(decisions.owner(of: "entry-a") == nil)
        #expect(decisions.owner(of: "entry-b") == 0)
        try decisions.set(.linked("entry-a"), for: 1)
        #expect(decisions.owner(of: "entry-a") == 1)
        #expect(decisions.linkedCount == 2)
    }

    @Test func refusingOccupiedLinkPreservesBothOwnersAndDistinctReleasesCandidate() throws {
        var decisions = try PDFDecisions(lines: lines([["entry-a", "entry-b"], ["entry-b"], ["entry-a"]]))
        try decisions.set(.linked("entry-a"), for: 0)
        try decisions.set(.linked("entry-b"), for: 1)

        #expect(throws: APIError.invalidResponse) { try decisions.set(.linked("entry-b"), for: 0) }
        #expect(decisions.choice(for: 0) == .linked("entry-a"))
        #expect(decisions.choice(for: 1) == .linked("entry-b"))
        #expect(decisions.owner(of: "entry-a") == 0)
        #expect(decisions.owner(of: "entry-b") == 1)

        try decisions.set(.distinct, for: 0)
        #expect(decisions.owner(of: "entry-a") == nil)
        #expect(decisions.owner(of: "entry-b") == 1)
        try decisions.set(.linked("entry-a"), for: 2)
        #expect(decisions.owner(of: "entry-a") == 2)
        #expect(decisions.choice(for: 0) == .distinct)
        #expect(decisions.linkedCount == 2)
        #expect(decisions.distinctCount == 1)
        #expect(decisions.pendingCount == 0)
    }

    @Test func pendingAndResetUndoDecisionsAndReleaseOwnership() throws {
        var decisions = try PDFDecisions(lines: lines([["entry-a"], []]))
        try decisions.set(.linked("entry-a"), for: 0)
        try decisions.set(.distinct, for: 1)
        try decisions.set(.pending, for: 0)

        #expect(decisions.owner(of: "entry-a") == nil)
        #expect(decisions.pendingCount == 1)
        #expect(decisions.distinctCount == 1)

        try decisions.set(.linked("entry-a"), for: 0)
        decisions.reset()
        #expect(decisions.choice(for: 0) == .pending)
        #expect(decisions.choice(for: 1) == .pending)
        #expect(decisions.owner(of: "entry-a") == nil)
        #expect(decisions.linkedCount == 0)
        #expect(decisions.distinctCount == 0)
        #expect(decisions.pendingCount == 2)
    }

    @Test func rejectsNoncontiguousInputIndexesAndInvalidLineIndexes() throws {
        let invalidLines = [
            PDFReconciliation.Line(index: 1, status: .candidate, candidates: [entry("entry-a")]),
            PDFReconciliation.Line(index: 0, status: .candidate, candidates: [entry("entry-b")])
        ]
        #expect(throws: APIError.invalidResponse) { _ = try PDFDecisions(lines: invalidLines) }

        var decisions = try PDFDecisions(lines: lines([["entry-a"]]))
        #expect(throws: APIError.invalidResponse) { try decisions.set(.distinct, for: -1) }
        #expect(throws: APIError.invalidResponse) { try decisions.set(.distinct, for: 1) }
        #expect(decisions.choice(for: 0) == .pending)
        #expect(decisions.choice(for: -1) == .pending)
        #expect(decisions.choice(for: 1) == .pending)
    }

    @Test func rejectsUnknownOrEmptyCandidateIDsWithoutChangingState() throws {
        var decisions = try PDFDecisions(lines: lines([["entry-a"], []]))

        #expect(throws: APIError.invalidResponse) { try decisions.set(.linked("unknown-entry"), for: 0) }
        #expect(throws: APIError.invalidResponse) { try decisions.set(.linked(""), for: 0) }
        #expect(throws: APIError.invalidResponse) { try decisions.set(.linked("entry-a"), for: 1) }
        #expect(decisions.choice(for: 0) == .pending)
        #expect(decisions.choice(for: 1) == .pending)
        #expect(decisions.owner(of: "unknown-entry") == nil)
        #expect(decisions.owner(of: "") == nil)
    }

    @Test func rejectsCandidateWhoseOwnIDContainsOnlyWhitespace() throws {
        var decisions = try PDFDecisions(lines: lines([["   "]]))

        #expect(throws: APIError.invalidResponse) { try decisions.set(.linked("   "), for: 0) }
        #expect(decisions.choice(for: 0) == .pending)
        #expect(decisions.owner(of: "   ") == nil)
        #expect(decisions.pendingCount == 1)
    }
}
