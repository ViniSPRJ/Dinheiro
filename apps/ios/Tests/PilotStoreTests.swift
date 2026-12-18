import Foundation
import Testing
import CryptoKit
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private let server1 = "https://piloto.example.invalid/api"
private let server2 = "https://outro.example.invalid/api"
private let hexA = String(repeating: "a", count: 64)
private let hexB = String(repeating: "b", count: 64)

private func scope(_ owner: String = "a@example.invalid", _ server: String = server1) throws -> PilotScope {
    try PilotScope(owner: owner, server: server)
}

private func vault(_ s: PilotScope, key: SymmetricKey, storage: InMemoryPilotCipherStore,
                   auth: @escaping @Sendable () -> Bool = { true }) throws -> PilotVault {
    try PilotVault(scope: s, key: key, storage: storage, isAuthenticated: auth)
}

private func consent(retention: Int = 90) -> PilotConsent {
    PilotConsent(grantedAt: "2026-01-01", retentionDays: retention,
                 allowedCategories: ["fechamentos", "metas", "revisões"], noModelTraining: true, revokedAt: nil)
}

private func closing(id: String = "c1", date: String = "2026-03-01", complete: Bool = true,
                     matched: Bool = true, note: String? = nil, sources: [String: String] = ["bank": "v1"]) -> PilotClosingRecord {
    PilotClosingRecord(id: id, date: date, version: hexA, sourceVersions: sources, brlNetCents: 123_456,
                       usdNetCents: nil, complete: complete, referenceMatched: matched, note: note)
}

private let goal = PilotGoalRecord(id: "g1", name: "Reserva secreta de viagem", currency: "BRL",
                                   targetCents: 100_000, reservedCents: 150_000, monthlyCents: 0, deadline: "2027-01-01")
private let review = PilotReviewRecord(id: "r1", weekDate: "2026-03-02", closingVersion: hexA,
                                       decision: .maintainPlan, summary: "Resumo confidencial da semana")

@Test func gravacaoSemAceiteERecusada() throws {
    let s = try scope(), store = InMemoryPilotCipherStore()
    let v = try vault(s, key: SymmetricKey(size: .bits256), storage: store)
    #expect(throws: PilotStoreError.consentRequired) {
        try v.write(.goal(goal), requestID: "q1", confirmed: true)
    }
    #expect(store.hasData(partitionKey: s.partitionKey) == false)
}

@Test func trocaDeTitularOuServidorNaoCruza() throws {
    let key = SymmetricKey(size: .bits256), store = InMemoryPilotCipherStore()
    let sA = try scope(), sB = try scope("b@example.invalid"), sS2 = try scope("a@example.invalid", server2)
    let vA = try vault(sA, key: key, storage: store)
    try vA.grantConsent(consent(), confirmed: true)
    _ = try vA.write(.goal(goal), requestID: "q1", confirmed: true)
    _ = try vA.write(.review(review), requestID: "q2", confirmed: true)

    for other in [sB, sS2] {
        let snap = try vault(other, key: key, storage: store).load(asOf: "2026-03-05")
        #expect(snap.goals.isEmpty && snap.reviews.isEmpty && snap.consent == nil)
    }
    let cipher = try #require(store.rawCiphertext(partitionKey: sA.partitionKey))
    #expect(throws: PilotStoreError.decryptionFailed) { try PilotVault.open(cipher, key: key, scope: sB) }
    #expect(throws: PilotStoreError.decryptionFailed) { try PilotVault.open(cipher, key: key, scope: sS2) }
    #expect(throws: PilotStoreError.decryptionFailed) {
        try PilotVault.open(cipher, key: SymmetricKey(size: .bits256), scope: sA)
    }
    // Chave fora de 256 bits é recusada na criação e nas primitivas criptográficas.
    #expect(throws: PilotStoreError.invalidKey) {
        try PilotVault(scope: sA, key: SymmetricKey(size: .bits128), storage: store, isAuthenticated: { true })
    }
    #expect(throws: PilotStoreError.invalidKey) {
        try PilotVault.seal(Data("x".utf8), key: SymmetricKey(size: .bits192), scope: sA)
    }
    #expect(throws: PilotStoreError.invalidKey) {
        try PilotVault.open(cipher, key: SymmetricKey(size: .bits128), scope: sA)
    }
    #expect(cipher.range(of: Data("Reserva secreta".utf8)) == nil)
    #expect(cipher.range(of: Data("confidencial".utf8)) == nil)
    #expect(cipher.range(of: Data("a@example.invalid".utf8)) == nil)
    #expect(sA.partitionKey.count == 64 && sA.partitionKey != sB.partitionKey && sA.partitionKey != sS2.partitionKey)
}

@Test func revogacaoParaGravacoesMasDescartePermanece() throws {
    let s = try scope(), store = InMemoryPilotCipherStore(), key = SymmetricKey(size: .bits256)
    let v = try vault(s, key: key, storage: store)
    try v.grantConsent(consent(), confirmed: true)
    _ = try v.write(.goal(goal), requestID: "q1", confirmed: true)
    #expect(throws: PilotStoreError.confirmationRequired) { try v.revokeConsent(on: "2026-02-01", confirmed: false) }
    #expect(throws: PilotStoreError.invalidConsent) { try v.revokeConsent(on: "2025-12-31", confirmed: true) }
    try v.revokeConsent(on: "2026-02-01", confirmed: true)
    #expect(throws: PilotStoreError.consentRevoked) { try v.revokeConsent(on: "2026-02-02", confirmed: true) }
    #expect(throws: PilotStoreError.invalidConsent) {
        try v.grantConsent(PilotConsent(grantedAt: "2026-01-15", retentionDays: 30,
                                        allowedCategories: ["metas"], noModelTraining: true, revokedAt: nil), confirmed: true)
    }
    #expect(throws: PilotStoreError.consentRevoked) { try v.write(.review(review), requestID: "q2", confirmed: true) }
    let snap = try v.load(asOf: "2026-02-02")
    #expect(snap.goals.count == 1 && snap.reviews.isEmpty && snap.consent?.revokedAt == "2026-02-01")
    // Reconceder em data posterior não permite retroagir em uma concessão seguinte para antes da revogação.
    try v.grantConsent(PilotConsent(grantedAt: "2026-02-10", retentionDays: 30,
                                    allowedCategories: ["metas"], noModelTraining: true, revokedAt: nil), confirmed: true)
    #expect(throws: PilotStoreError.invalidConsent) {
        try v.grantConsent(PilotConsent(grantedAt: "2026-01-20", retentionDays: 30,
                                        allowedCategories: ["metas"], noModelTraining: true, revokedAt: nil), confirmed: true)
    }
    #expect(throws: PilotStoreError.invalidConsent) {
        try v.grantConsent(PilotConsent(grantedAt: "2026-02-05", retentionDays: 30,
                                        allowedCategories: ["metas"], noModelTraining: true, revokedAt: nil), confirmed: true)
    }
    try v.discardAll(confirmed: true)
    #expect(store.hasData(partitionKey: s.partitionKey) == false)
}

@Test func reaberturaRestauraEstadoSemAlertasTemporarios() throws {
    let s = try scope(), store = InMemoryPilotCipherStore(), key = SymmetricKey(size: .bits256)
    let v1 = try vault(s, key: key, storage: store)
    try v1.grantConsent(consent(), confirmed: true)
    _ = try v1.write(.closing(closing()), requestID: "q1", confirmed: true)
    _ = try v1.write(.goal(goal), requestID: "q2", confirmed: true)
    _ = try v1.write(.review(review), requestID: "q3", confirmed: true)
    try v1.addEphemeralAlert("Hipótese V2-06 temporária")
    let before = try v1.load(asOf: "2026-03-05", activeSourceVersions: ["bank": "v1"])
    #expect(before.ephemeralAlerts == ["Hipótese V2-06 temporária"])

    let cipher = try #require(store.rawCiphertext(partitionKey: s.partitionKey))
    #expect(cipher.range(of: Data("Hipótese".utf8)) == nil)

    let v2 = try vault(s, key: key, storage: store)
    let after = try v2.load(asOf: "2026-03-05", activeSourceVersions: ["bank": "v1"])
    #expect(after.ephemeralAlerts == [])
    #expect(after.consent == before.consent && after.closings == before.closings
            && after.goals == before.goals && after.reviews == before.reviews)
    #expect(after.closings.first?.health == .valid)
}

@Test func timeoutNaoDuplicaEIdempotenciaDetectaConflito() throws {
    let s = try scope(), store = InMemoryPilotCipherStore()
    let v = try vault(s, key: SymmetricKey(size: .bits256), storage: store)
    try v.grantConsent(consent(), confirmed: true)
    #expect(throws: PilotStoreError.writeTimeout) {
        try v.write(.goal(goal), requestID: "req-1", confirmed: true, simulateTimeoutAfterCommit: true)
    }
    #expect(try v.write(.goal(goal), requestID: "req-1", confirmed: true) == .alreadyCommitted)
    #expect(try v.write(.goal(goal), requestID: "req-1", confirmed: true, simulateTimeoutAfterCommit: true) == .alreadyCommitted)
    #expect(try v.load(asOf: "2026-03-05").goals.count == 1)
    var other = goal
    other = PilotGoalRecord(id: "g1", name: "Outro nome", currency: "BRL", targetCents: 1,
                            reservedCents: 0, monthlyCents: 0, deadline: "2027-01-01")
    #expect(throws: PilotStoreError.idempotencyConflict) {
        try v.write(.goal(other), requestID: "req-1", confirmed: true)
    }
    #expect(throws: PilotStoreError.confirmationRequired) { try v.write(.goal(goal), requestID: "req-2", confirmed: false) }
    // Atualização por ID não duplica.
    #expect(try v.write(.goal(other), requestID: "req-3", confirmed: true) == .committed)
    #expect(try v.load(asOf: "2026-03-05").goals == [other])
}

@Test func descarteTotalExigeConfirmacaoEPreservaOutraParticao() throws {
    let key = SymmetricKey(size: .bits256), store = InMemoryPilotCipherStore()
    let sA = try scope(), sB = try scope("b@example.invalid")
    let vA = try vault(sA, key: key, storage: store), vB = try vault(sB, key: key, storage: store)
    for v in [vA, vB] {
        try v.grantConsent(consent(), confirmed: true)
        _ = try v.write(.goal(goal), requestID: "q1", confirmed: true)
    }
    try vA.addEphemeralAlert("alerta")
    #expect(throws: PilotStoreError.confirmationRequired) { try vA.discardAll(confirmed: false) }
    #expect(store.hasData(partitionKey: sA.partitionKey))
    try vA.discardAll(confirmed: true)
    #expect(store.hasData(partitionKey: sA.partitionKey) == false)
    #expect(vA.ephemeralAlerts.isEmpty)
    #expect(store.hasData(partitionKey: sB.partitionKey))
    #expect(try vB.load(asOf: "2026-03-05").goals.count == 1)
}

@Test func semAutenticacaoNadaEhLidoNemGravado() throws {
    let s = try scope(), store = InMemoryPilotCipherStore(), key = SymmetricKey(size: .bits256)
    let on = try vault(s, key: key, storage: store)
    try on.grantConsent(consent(), confirmed: true)
    let before = store.rawCiphertext(partitionKey: s.partitionKey)
    let off = try vault(s, key: key, storage: store, auth: { false })
    #expect(throws: PilotStoreError.unauthenticated) { try off.grantConsent(consent(), confirmed: true) }
    #expect(throws: PilotStoreError.unauthenticated) { try off.write(.goal(goal), requestID: "q", confirmed: true) }
    #expect(throws: PilotStoreError.unauthenticated) { try off.load(asOf: "2026-03-05") }
    #expect(throws: PilotStoreError.unauthenticated) { try off.revokeConsent(on: "2026-02-01", confirmed: true) }
    #expect(throws: PilotStoreError.unauthenticated) { try off.discardAll(confirmed: true) }
    #expect(throws: PilotStoreError.unauthenticated) { try off.addEphemeralAlert("x") }
    #expect(store.rawCiphertext(partitionKey: s.partitionKey) == before)
    #expect(off.ephemeralAlerts.isEmpty)

    let empty = InMemoryPilotCipherStore()
    let off2 = try vault(s, key: key, storage: empty, auth: { false })
    #expect(throws: PilotStoreError.unauthenticated) { try off2.grantConsent(consent(), confirmed: true) }
    #expect(empty.hasData(partitionKey: s.partitionKey) == false)

    // Alerta efêmero existente deixa de ser legível quando a sessão cai.
    final class AuthFlag: @unchecked Sendable { var active = true }
    let flag = AuthFlag()
    let toggling = try vault(s, key: key, storage: store, auth: { flag.active })
    try toggling.addEphemeralAlert("alerta da sessão")
    #expect(toggling.ephemeralAlerts == ["alerta da sessão"])
    flag.active = false
    #expect(toggling.ephemeralAlerts.isEmpty)
}

@Test func saudeDosRegistrosNaoSustentaConclusaoQuandoInvalida() throws {
    let s = try scope(), store = InMemoryPilotCipherStore()
    let v = try vault(s, key: SymmetricKey(size: .bits256), storage: store)
    try v.grantConsent(consent(retention: 30), confirmed: true)
    _ = try v.write(.closing(closing(id: "ok", date: "2026-03-01")), requestID: "1", confirmed: true)
    _ = try v.write(.closing(closing(id: "inc", date: "2026-03-01", complete: false)), requestID: "2", confirmed: true)
    _ = try v.write(.closing(closing(id: "ref", date: "2026-03-01", matched: false)), requestID: "3", confirmed: true)
    _ = try v.write(.closing(closing(id: "old", date: "2026-01-01")), requestID: "4", confirmed: true)
    _ = try v.write(.closing(closing(id: "stale", date: "2026-03-01", sources: ["bank": "v0", "broker": "v1"])),
                    requestID: "5", confirmed: true)
    _ = try v.write(.closing(closing(id: "future", date: "2026-03-11")), requestID: "6", confirmed: true)
    _ = try v.write(.closing(PilotClosingRecord(id: "nonet", date: "2026-03-01", version: hexA,
                                                sourceVersions: ["bank": "v1"], brlNetCents: nil, usdNetCents: nil,
                                                complete: true, referenceMatched: true, note: nil)),
                    requestID: "7", confirmed: true)
    let snap = try v.load(asOf: "2026-03-10", activeSourceVersions: ["bank": "v1"])
    let byID = Dictionary(uniqueKeysWithValues: snap.closings.map { ($0.id, $0.health) })
    #expect(byID["ok"] == .valid && byID["ok"]?.sustainsConclusion == true)
    #expect(byID["inc"] == .incomplete(reason: "Fechamento incompleto"))
    #expect(byID["ref"] == .incomplete(reason: "Fechamento sem referência independente conciliada"))
    #expect(byID["old"] == .expiredRetention(ageDays: 68, retentionDays: 30))
    #expect(byID["stale"] == .staleSourceVersion(sourceIDs: ["bank", "broker"]))
    #expect(byID["future"] == .incomplete(reason: "Fechamento com data posterior à consulta"))
    #expect(byID["nonet"] == .incomplete(reason: "Fechamento sem saldo líquido conhecido"))
    for id in ["inc", "ref", "old", "stale", "future", "nonet"] { #expect(byID[id]?.sustainsConclusion == false) }

    // Nova fonte ativa ausente no fechamento também invalida a versão.
    let snapAdded = try v.load(asOf: "2026-03-10", activeSourceVersions: ["bank": "v1", "corretora": "v1"])
    let okWithAdded = snapAdded.closings.first { $0.id == "ok" }?.health
    #expect(okWithAdded == .staleSourceVersion(sourceIDs: ["corretora"]))
    #expect(okWithAdded?.sustainsConclusion == false)
}

@Test func dadosSensiveisEEscoposInvalidosSaoRejeitados() throws {
    let s = try scope(), store = InMemoryPilotCipherStore()
    let v = try vault(s, key: SymmetricKey(size: .bits256), storage: store)
    try v.grantConsent(consent(), confirmed: true)
    #expect(throws: PilotStoreError.sensitiveDataRejected) {
        try v.write(.closing(closing(note: "CPF 123.456.789-09")), requestID: "1", confirmed: true)
    }
    #expect(throws: PilotStoreError.sensitiveDataRejected) {
        try v.write(.closing(closing(note: "9123.456.789-091")), requestID: "1b", confirmed: true)
    }
    #expect(throws: PilotStoreError.invalidRecord) {
        try v.write(.closing(closing(note: "   ")), requestID: "1c", confirmed: true)
    }
    #expect(throws: PilotStoreError.sensitiveDataRejected) {
        try v.write(.review(PilotReviewRecord(id: "r", weekDate: "2026-03-02", closingVersion: hexA,
                                              decision: .adjustDeadline, summary: "doc 12345678909")),
                    requestID: "2", confirmed: true)
    }
    #expect(throws: PilotStoreError.sensitiveDataRejected) {
        try v.write(.goal(PilotGoalRecord(id: "g", name: "12345678909", currency: "BRL", targetCents: 1,
                                          reservedCents: 0, monthlyCents: 0, deadline: "2027-01-01")),
                    requestID: "3", confirmed: true)
    }
    #expect(throws: PilotStoreError.invalidRecord) {
        try v.write(.closing(PilotClosingRecord(id: "c", date: "2026-02-30", version: hexA, sourceVersions: ["a": "b"],
                                                brlNetCents: nil, usdNetCents: nil, complete: true,
                                                referenceMatched: true, note: nil)), requestID: "4", confirmed: true)
    }
    #expect(throws: PilotStoreError.invalidRecord) {
        try v.write(.goal(PilotGoalRecord(id: "g", name: "x", currency: "EUR", targetCents: 1,
                                          reservedCents: 0, monthlyCents: 0, deadline: "2027-01-01")),
                    requestID: "5", confirmed: true)
    }
    #expect(throws: PilotStoreError.invalidRecord) {
        try v.write(.goal(PilotGoalRecord(id: "g-ws", name: "   ", currency: "BRL", targetCents: 1,
                                          reservedCents: 0, monthlyCents: 0, deadline: "2027-01-01")),
                    requestID: "7", confirmed: true)
    }
    #expect(throws: PilotStoreError.invalidRecord) {
        try v.write(.review(PilotReviewRecord(id: "r-ws", weekDate: "2026-03-02", closingVersion: hexA,
                                              decision: .maintainPlan, summary: " \n ")),
                    requestID: "8", confirmed: true)
    }
    #expect(throws: PilotStoreError.invalidRecord) { try v.addEphemeralAlert("   ") }
    #expect(throws: PilotStoreError.sensitiveDataRejected) { try v.addEphemeralAlert("CPF 12345678909") }
    #expect(throws: PilotStoreError.sensitiveDataRejected) {
        try v.write(.goal(goal), requestID: "12345678909", confirmed: true)
    }
    #expect(throws: PilotStoreError.sensitiveDataRejected) {
        try v.write(.closing(closing(id: "123.456.789-09")), requestID: "9", confirmed: true)
    }
    #expect(try v.load(asOf: "2026-03-05").closings.isEmpty)

    #expect(throws: PilotStoreError.invalidScope) { try PilotScope(owner: "a@gmail.com", server: server1) }
    #expect(throws: PilotStoreError.invalidScope) { try PilotScope(owner: "@example.invalid", server: server1) }
    #expect(throws: PilotStoreError.invalidScope) { try PilotScope(owner: "a b@example.invalid", server: server1) }
    #expect(throws: PilotStoreError.invalidScope) { try PilotScope(owner: "a@example.invalid", server: "http://x.example.invalid/api") }
    #expect(throws: PilotStoreError.invalidScope) { try PilotScope(owner: "a@example.invalid", server: "lixo") }
    #expect(try PilotScope(owner: "A@Example.Invalid", server: server1 + "/").owner == "a@example.invalid")
}

@Test func consentimentoInvalidoEhRecusado() throws {
    let v = try vault(try scope(), key: SymmetricKey(size: .bits256), storage: InMemoryPilotCipherStore())
    #expect(throws: PilotStoreError.confirmationRequired) { try v.grantConsent(consent(), confirmed: false) }
    #expect(throws: PilotStoreError.invalidConsent) { try v.grantConsent(consent(retention: 366), confirmed: true) }
    #expect(throws: PilotStoreError.invalidConsent) {
        try v.grantConsent(PilotConsent(grantedAt: "2026-01-01", retentionDays: 30, allowedCategories: ["metas"],
                                        noModelTraining: false, revokedAt: nil), confirmed: true)
    }
    #expect(throws: PilotStoreError.invalidConsent) {
        try v.grantConsent(PilotConsent(grantedAt: "1990-01-01", retentionDays: 30, allowedCategories: ["metas"],
                                        noModelTraining: true, revokedAt: nil), confirmed: true)
    }
    #expect(throws: PilotStoreError.invalidConsent) {
        try v.grantConsent(PilotConsent(grantedAt: "2026-01-01", retentionDays: 30, allowedCategories: [""],
                                        noModelTraining: true, revokedAt: nil), confirmed: true)
    }
    #expect(throws: PilotStoreError.invalidConsent) {
        try v.grantConsent(PilotConsent(grantedAt: "2026-01-01", retentionDays: 30, allowedCategories: ["   "],
                                        noModelTraining: true, revokedAt: nil), confirmed: true)
    }
    #expect(throws: PilotStoreError.invalidConsent) {
        try v.grantConsent(PilotConsent(grantedAt: "2026-01-01", retentionDays: 30, allowedCategories: ["documentos"],
                                        noModelTraining: true, revokedAt: nil), confirmed: true)
    }
    #expect(throws: PilotStoreError.invalidConsent) {
        try v.grantConsent(PilotConsent(grantedAt: "2026-01-01", retentionDays: 30, allowedCategories: ["metas", "metas"],
                                        noModelTraining: true, revokedAt: nil), confirmed: true)
    }
    // Categoria fora do aceite explícito é recusada.
    try v.grantConsent(PilotConsent(grantedAt: "2026-01-01", retentionDays: 30, allowedCategories: ["metas"],
                                    noModelTraining: true, revokedAt: nil), confirmed: true)
    #expect(try v.write(.goal(goal), requestID: "q-meta", confirmed: true) == .committed)
    #expect(throws: PilotStoreError.consentRequired) {
        try v.write(.review(review), requestID: "q-rev", confirmed: true)
    }
}
