import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private func sampleAdvisor() -> AdvisorContext {
    AdvisorContext(scope: .init(user: UUID(), server: UUID(), session: UUID()))
}

private let sampleTime = Date(timeIntervalSince1970: 10)

@Test func advisorRequiresLocalConsentBeforeOfferingCloud() throws {
    var demo = sampleAdvisor()
    let scope = demo.scope
    demo.preview(cloudRequested: false, id: UUID())
    #expect(demo.pending == nil)
    demo.enabled = true
    demo.preview(cloudRequested: true, id: UUID())
    #expect(demo.pending == nil)
    demo.preview(cloudRequested: false, id: UUID())
    let first = try #require(demo.pending)
    #expect(demo.history.isEmpty)
    let payload = demo.confirm(first, for: scope, at: sampleTime)
    #expect(payload == ["rendaFixaPct": 60, "acoesPct": 40])
    #expect(demo.confirm(first, for: scope, at: sampleTime) == nil)
    let answer = try #require(demo.localAnswer)
    demo.preview(cloudRequested: true, id: UUID())
    let second = try #require(demo.pending)
    demo.cancel()
    #expect(demo.confirm(second, for: scope, at: sampleTime) == nil)
    #expect(demo.localAnswer == answer)
    #expect(demo.history.count == 1)
    #expect(demo.dailyCents == 6)
}

@Test func advisorRejectsStaleApprovals() throws {
    var demo = sampleAdvisor()
    demo.enabled = true
    demo.mode = .cloud
    let scope = demo.scope
    demo.preview(cloudRequested: true, id: UUID())
    let first = try #require(demo.pending)
    demo.cloud = .compatible
    #expect(demo.confirm(first, for: scope, at: sampleTime) == nil)
    demo.preview(cloudRequested: true, id: UUID())
    let second = try #require(demo.pending)
    demo.scenario = .incomplete
    #expect(demo.confirm(second, for: scope, at: sampleTime) == nil)
    demo.preview(cloudRequested: true, id: UUID())
    #expect(demo.pending == nil)
    demo.scenario = .regular
    for changed in [
        AdvisorContext.Scope(user: UUID(), server: scope.server, session: scope.session),
        .init(user: scope.user, server: UUID(), session: scope.session),
        .init(user: scope.user, server: scope.server, session: UUID())
    ] {
        var copy = demo
        copy.preview(cloudRequested: true, id: UUID())
        let review = try #require(copy.pending)
        #expect(copy.confirm(review, for: changed, at: sampleTime) == nil)
        #expect(!copy.enabled && copy.history.isEmpty && copy.mode == .hybrid)
    }
}

@Test func advisorNeverEscalatesLocalFailure() throws {
    var demo = sampleAdvisor()
    demo.enabled = true
    let scope = demo.scope
    demo.scenario = .offline
    demo.preview(cloudRequested: false, id: UUID())
    #expect(demo.notice != nil && demo.pending == nil)
    demo.preview(cloudRequested: true, id: UUID())
    #expect(demo.pending == nil)
    demo.mode = .local
    demo.scenario = .unsafe
    demo.preview(cloudRequested: false, id: UUID())
    let first = try #require(demo.pending)
    demo.confirm(first, for: scope, at: sampleTime)
    #expect(demo.notice != nil && demo.localAnswer == nil)
    demo.preview(cloudRequested: true, id: UUID())
    #expect(demo.pending == nil)
    #expect(demo.history.count == 1)
}

@Test func advisorTimeoutRetainsBothReservations() throws {
    let scope = sampleAdvisor().scope
    for limits in [(2, 10), (6, 2)] {
        var demo = AdvisorContext(scope: scope, dailyCents: limits.0, monthlyCents: limits.1)
        demo.enabled = true
        demo.mode = .cloud
        demo.scenario = .timeout
        demo.preview(cloudRequested: true, id: UUID())
        let preview = try #require(demo.pending)
        #expect(demo.confirm(preview, for: scope, at: sampleTime) == ["rendaFixaPct": 60, "acoesPct": 40])
        #expect(demo.cloudAnswer == nil && demo.notice != nil)
        #expect(demo.confirm(preview, for: scope, at: sampleTime) == nil)
        #expect(demo.history.count == 1)
        demo.clearHistory()
        #expect(demo.dailyCents == limits.0 - 2 && demo.monthlyCents == limits.1 - 2)
        demo.preview(cloudRequested: true, id: UUID())
        #expect(demo.pending == nil)
        demo.mode = .local
        demo.preview(cloudRequested: false, id: UUID())
        #expect(demo.pending != nil)
    }
}
