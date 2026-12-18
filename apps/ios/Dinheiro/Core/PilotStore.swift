import Foundation
import CryptoKit

// Núcleo sintético de persistência local cifrada do piloto (V2-07).
// Nada aqui grava no disco real: o armazenamento é um protocolo e o ensaio usa memória.

// MARK: Erros

enum PilotStoreError: Error, Equatable, Sendable {
    case invalidScope
    case unauthenticated
    case consentRequired
    case consentRevoked
    case invalidConsent
    case confirmationRequired
    case invalidRecord
    case sensitiveDataRejected
    case idempotencyConflict
    case writeTimeout
    case invalidKey
    case decryptionFailed
    case storageCorrupted
}

// MARK: Escopo

/// Escopo isolado por titular sintético e servidor HTTPS.
struct PilotScope: Hashable, Sendable {
    let owner: String
    let server: String

    static let syntheticOwnerSuffix = "@example.invalid"

    init(owner: String, server: String) throws {
        let normalizedOwner = owner.lowercased()
        guard (1...128).contains(normalizedOwner.count),
              normalizedOwner.hasSuffix(Self.syntheticOwnerSuffix),
              normalizedOwner.count > Self.syntheticOwnerSuffix.count,
              !normalizedOwner.unicodeScalars.contains(where: {
                  CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
              }),
              !normalizedOwner.dropLast(Self.syntheticOwnerSuffix.count).contains("@"),
              let url = try? ServerAddress.validate(server),
              url.scheme?.lowercased() == "https"
        else { throw PilotStoreError.invalidScope }
        var normalizedServer = url.absoluteString
        while normalizedServer.hasSuffix("/") { normalizedServer.removeLast() }
        self.owner = normalizedOwner
        self.server = normalizedServer
    }

    var partitionKey: String {
        SHA256.hash(data: Data("\(owner)\0\(server)".utf8)).map { String(format: "%02x", $0) }.joined()
    }

    var associatedData: Data {
        Data("dinheiro-pilot-v1\0\(owner)\0\(server)".utf8)
    }
}

// MARK: Consentimento

struct PilotConsent: Codable, Equatable, Sendable {
    let grantedAt: String
    let retentionDays: Int
    let allowedCategories: [String]
    let noModelTraining: Bool
    var revokedAt: String?

    var isActive: Bool {
        revokedAt == nil && noModelTraining && (1...365).contains(retentionDays) && !allowedCategories.isEmpty
    }
}

// MARK: Validação compartilhada

private enum PilotValidation {
    static func isOpaqueKey(_ text: String) -> Bool {
        guard (1...128).contains(text.count) else { return false }
        return text.unicodeScalars.allSatisfy {
            ($0.value < 128) && (CharacterSet.alphanumerics.contains($0) || "_@.:-".unicodeScalars.contains($0))
        }
    }

    static func isHex64(_ text: String) -> Bool {
        text.count == 64 && text.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }

    static func isFilled(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func isDay(_ text: String) -> Bool { SourceValidityPolicy.validDay(text) != nil }

    /// Rejeita CPF formatado (mesmo adjacente a dígito) ou 11 dígitos isolados.
    static func rejectUnmaskedCPF(_ text: String) throws {
        if text.contains(/[0-9]{3}\.[0-9]{3}\.[0-9]{3}-[0-9]{2}/) {
            throw PilotStoreError.sensitiveDataRejected
        }
        let hasIsolatedElevenDigits = text.matches(of: /[0-9]{11}/).contains { match in
            var beforeOK = true
            if match.range.lowerBound > text.startIndex {
                let prev = text[text.index(before: match.range.lowerBound)]
                beforeOK = !prev.isASCII || !prev.isNumber
            }
            var afterOK = true
            if match.range.upperBound < text.endIndex {
                let next = text[match.range.upperBound]
                afterOK = !next.isASCII || !next.isNumber
            }
            return beforeOK && afterOK
        }
        if hasIsolatedElevenDigits {
            throw PilotStoreError.sensitiveDataRejected
        }
    }
}

// MARK: Registros

struct PilotClosingRecord: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let date: String
    let version: String
    let sourceVersions: [String: String]
    let brlNetCents: Int64?
    let usdNetCents: Int64?
    let complete: Bool
    let referenceMatched: Bool
    let note: String?

    func validate() throws {
        guard PilotValidation.isOpaqueKey(id), PilotValidation.isDay(date), PilotValidation.isHex64(version),
              !sourceVersions.isEmpty,
              sourceVersions.allSatisfy({ PilotValidation.isOpaqueKey($0.key) && PilotValidation.isOpaqueKey($0.value) })
        else { throw PilotStoreError.invalidRecord }
        try PilotValidation.rejectUnmaskedCPF(id)
        for (source, sourceVersion) in sourceVersions {
            try PilotValidation.rejectUnmaskedCPF(source)
            try PilotValidation.rejectUnmaskedCPF(sourceVersion)
        }
        if let note {
            guard PilotValidation.isFilled(note), note.count <= 200 else { throw PilotStoreError.invalidRecord }
            try PilotValidation.rejectUnmaskedCPF(note)
        }
    }
}

struct PilotGoalRecord: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let currency: String
    let targetCents: Int64
    let reservedCents: Int64
    let monthlyCents: Int64
    let deadline: String

    func validate() throws {
        guard PilotValidation.isOpaqueKey(id), PilotValidation.isFilled(name), name.count <= 120,
              ["BRL", "USD"].contains(currency), targetCents > 0, reservedCents >= 0, monthlyCents >= 0,
              PilotValidation.isDay(deadline)
        else { throw PilotStoreError.invalidRecord }
        try PilotValidation.rejectUnmaskedCPF(id)
        try PilotValidation.rejectUnmaskedCPF(name)
    }
}

struct PilotReviewRecord: Codable, Identifiable, Equatable, Sendable {
    enum Decision: String, Codable, Equatable, Sendable {
        case maintainPlan, adjustContribution, adjustDeadline, investigatePending
    }

    let id: String
    let weekDate: String
    let closingVersion: String
    let decision: Decision
    let summary: String

    func validate() throws {
        guard PilotValidation.isOpaqueKey(id), PilotValidation.isDay(weekDate),
              PilotValidation.isHex64(closingVersion), PilotValidation.isFilled(summary), summary.count <= 280
        else { throw PilotStoreError.invalidRecord }
        try PilotValidation.rejectUnmaskedCPF(id)
        try PilotValidation.rejectUnmaskedCPF(summary)
    }
}

enum PilotRecord: Codable, Equatable, Sendable {
    static let supportedCategories: Set<String> = ["fechamentos", "metas", "revisões"]

    case closing(PilotClosingRecord)
    case goal(PilotGoalRecord)
    case review(PilotReviewRecord)

    var category: String {
        switch self {
        case .closing: "fechamentos"
        case .goal: "metas"
        case .review: "revisões"
        }
    }

    var recordDate: String? {
        switch self {
        case .closing(let record): record.date
        case .review(let record): record.weekDate
        case .goal: nil
        }
    }

    func validate() throws {
        switch self {
        case .closing(let record): try record.validate()
        case .goal(let record): try record.validate()
        case .review(let record): try record.validate()
        }
    }
}

// MARK: Armazenamento cifrado

protocol PilotCipherStorage: Sendable {
    func read(partitionKey: String) -> Data?
    func write(_ ciphertext: Data, partitionKey: String)
    func delete(partitionKey: String)
    func hasData(partitionKey: String) -> Bool
}

/// Somente bytes cifrados, somente em RAM. Zero escrita em disco.
final class InMemoryPilotCipherStore: PilotCipherStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var blobs: [String: Data] = [:]

    init() {}

    func read(partitionKey: String) -> Data? { lock.withLock { blobs[partitionKey] } }
    func write(_ ciphertext: Data, partitionKey: String) { lock.withLock { blobs[partitionKey] = ciphertext } }
    func delete(partitionKey: String) { lock.withLock { _ = blobs.removeValue(forKey: partitionKey) } }
    func hasData(partitionKey: String) -> Bool { lock.withLock { blobs[partitionKey] != nil } }
    func rawCiphertext(partitionKey: String) -> Data? { read(partitionKey: partitionKey) }
}

// MARK: Estado recuperado

enum PilotRecordHealth: Equatable, Sendable {
    case valid
    case incomplete(reason: String)
    case staleSourceVersion(sourceIDs: [String])
    case expiredRetention(ageDays: Int, retentionDays: Int)

    var sustainsConclusion: Bool { self == .valid }
}

struct EvaluatedClosing: Identifiable, Equatable, Sendable {
    let record: PilotClosingRecord
    let health: PilotRecordHealth
    var id: String { record.id }
}

struct PilotSnapshotView: Equatable, Sendable {
    let consent: PilotConsent?
    let closings: [EvaluatedClosing]
    let goals: [PilotGoalRecord]
    let reviews: [PilotReviewRecord]
    let ephemeralAlerts: [String]
}

// MARK: Cofre

final class PilotVault: @unchecked Sendable {
    enum WriteOutcome: Equatable, Sendable { case committed, alreadyCommitted }

    /// Conteúdo cifrado. Alertas temporários nunca entram aqui.
    private struct Payload: Codable {
        var consent: PilotConsent?
        var lastRevokedAt: String?
        var closings: [PilotClosingRecord] = []
        var goals: [PilotGoalRecord] = []
        var reviews: [PilotReviewRecord] = []
        var committedRequests: [String: String] = [:]
    }

    private let scope: PilotScope
    private let key: SymmetricKey
    private let storage: any PilotCipherStorage
    private let isAuthenticated: @Sendable () -> Bool
    private let lock = NSLock()
    private var alerts: [String] = []

    init(scope: PilotScope, key: SymmetricKey, storage: any PilotCipherStorage,
         isAuthenticated: @escaping @Sendable () -> Bool) throws {
        guard key.bitCount == 256 else { throw PilotStoreError.invalidKey }
        self.scope = scope
        self.key = key
        self.storage = storage
        self.isAuthenticated = isAuthenticated
    }

    var ephemeralAlerts: [String] {
        guard isAuthenticated() else { return [] }
        return lock.withLock { alerts }
    }

    func addEphemeralAlert(_ alert: String) throws {
        guard isAuthenticated() else { throw PilotStoreError.unauthenticated }
        guard PilotValidation.isFilled(alert), alert.count <= 280 else { throw PilotStoreError.invalidRecord }
        try PilotValidation.rejectUnmaskedCPF(alert)
        lock.withLock { alerts.append(alert) }
    }

    func clearEphemeralCache() { lock.withLock { alerts.removeAll() } }

    // MARK: Criptografia

    static func seal(_ plaintext: Data, key: SymmetricKey, scope: PilotScope) throws -> Data {
        guard key.bitCount == 256 else { throw PilotStoreError.invalidKey }
        guard let combined = try AES.GCM.seal(plaintext, using: key, authenticating: scope.associatedData).combined
        else { throw PilotStoreError.storageCorrupted }
        return combined
    }

    static func open(_ data: Data, key: SymmetricKey, scope: PilotScope) throws -> Data {
        guard key.bitCount == 256 else { throw PilotStoreError.invalidKey }
        do {
            let box = try AES.GCM.SealedBox(combined: data)
            return try AES.GCM.open(box, using: key, authenticating: scope.associatedData)
        } catch {
            throw PilotStoreError.decryptionFailed
        }
    }

    private func loadPayload() throws -> Payload {
        guard let data = storage.read(partitionKey: scope.partitionKey) else { return Payload() }
        let plain = try Self.open(data, key: key, scope: scope)
        do { return try JSONDecoder().decode(Payload.self, from: plain) } catch { throw PilotStoreError.storageCorrupted }
    }

    private func persist(_ payload: Payload) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let plain: Data
        do { plain = try encoder.encode(payload) } catch { throw PilotStoreError.storageCorrupted }
        storage.write(try Self.seal(plain, key: key, scope: scope), partitionKey: scope.partitionKey)
    }

    // MARK: Operações

    func grantConsent(_ consent: PilotConsent, confirmed: Bool) throws {
        guard isAuthenticated() else { throw PilotStoreError.unauthenticated }
        guard confirmed else { throw PilotStoreError.confirmationRequired }
        let uniqueCategories = Set(consent.allowedCategories)
        guard PilotValidation.isDay(consent.grantedAt),
              (1...365).contains(consent.retentionDays),
              !consent.allowedCategories.isEmpty,
              uniqueCategories.count == consent.allowedCategories.count,
              uniqueCategories.isSubset(of: PilotRecord.supportedCategories),
              consent.noModelTraining,
              consent.revokedAt == nil
        else { throw PilotStoreError.invalidConsent }
        try lock.withLock {
            var payload = try loadPayload()
            if let lastRevoked = payload.lastRevokedAt ?? payload.consent?.revokedAt, consent.grantedAt < lastRevoked {
                throw PilotStoreError.invalidConsent
            }
            if let currentGranted = payload.consent?.grantedAt, consent.grantedAt < currentGranted {
                throw PilotStoreError.invalidConsent
            }
            payload.consent = consent
            try persist(payload)
        }
    }

    func revokeConsent(on date: String, confirmed: Bool) throws {
        guard isAuthenticated() else { throw PilotStoreError.unauthenticated }
        guard confirmed else { throw PilotStoreError.confirmationRequired }
        guard PilotValidation.isDay(date) else { throw PilotStoreError.invalidConsent }
        try lock.withLock {
            var payload = try loadPayload()
            guard var consent = payload.consent else { throw PilotStoreError.consentRequired }
            guard consent.revokedAt == nil else { throw PilotStoreError.consentRevoked }
            guard date >= consent.grantedAt else { throw PilotStoreError.invalidConsent }
            consent.revokedAt = date
            payload.consent = consent
            payload.lastRevokedAt = max(payload.lastRevokedAt ?? date, date)
            try persist(payload)
        }
    }

    func write(_ record: PilotRecord, requestID: String, confirmed: Bool,
               simulateTimeoutAfterCommit: Bool = false) throws -> WriteOutcome {
        guard isAuthenticated() else { throw PilotStoreError.unauthenticated }
        guard confirmed else { throw PilotStoreError.confirmationRequired }
        guard PilotValidation.isOpaqueKey(requestID) else { throw PilotStoreError.invalidRecord }
        try PilotValidation.rejectUnmaskedCPF(requestID)
        let outcome: WriteOutcome = try lock.withLock {
            var payload = try loadPayload()
            guard let consent = payload.consent else { throw PilotStoreError.consentRequired }
            guard consent.revokedAt == nil else { throw PilotStoreError.consentRevoked }
            guard consent.isActive else { throw PilotStoreError.invalidConsent }
            guard consent.allowedCategories.contains(record.category) else { throw PilotStoreError.consentRequired }
            try record.validate()

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let encoded: Data
            do { encoded = try encoder.encode(record) } catch { throw PilotStoreError.storageCorrupted }
            let hash = SHA256.hash(data: encoded).map { String(format: "%02x", $0) }.joined()
            if let previous = payload.committedRequests[requestID] {
                guard previous == hash else { throw PilotStoreError.idempotencyConflict }
                return .alreadyCommitted
            }
            switch record {
            case .closing(let item): Self.upsert(item, into: &payload.closings)
            case .goal(let item): Self.upsert(item, into: &payload.goals)
            case .review(let item): Self.upsert(item, into: &payload.reviews)
            }
            payload.committedRequests[requestID] = hash
            try persist(payload)
            return .committed
        }
        if outcome == .committed && simulateTimeoutAfterCommit { throw PilotStoreError.writeTimeout }
        return outcome
    }

    private static func upsert<T: Identifiable>(_ item: T, into list: inout [T]) where T.ID == String {
        if let index = list.firstIndex(where: { $0.id == item.id }) { list[index] = item } else { list.append(item) }
        list.sort { $0.id < $1.id }
    }

    func load(asOf currentDate: String, activeSourceVersions: [String: String]? = nil) throws -> PilotSnapshotView {
        guard isAuthenticated() else { throw PilotStoreError.unauthenticated }
        guard PilotValidation.isDay(currentDate) else { throw PilotStoreError.invalidRecord }
        let (payload, currentAlerts) = try lock.withLock { (try loadPayload(), alerts) }
        let closings = payload.closings.map { closing in
            EvaluatedClosing(record: closing, health: Self.health(of: closing, consent: payload.consent,
                                                                  asOf: currentDate, active: activeSourceVersions))
        }
        return PilotSnapshotView(consent: payload.consent, closings: closings, goals: payload.goals,
                                 reviews: payload.reviews, ephemeralAlerts: currentAlerts)
    }

    private static func health(of closing: PilotClosingRecord, consent: PilotConsent?, asOf: String,
                               active: [String: String]?) -> PilotRecordHealth {
        if let age = SourceValidityPolicy.civilDaysBetween(closing.date, asOf) {
            if age < 0 { return .incomplete(reason: "Fechamento com data posterior à consulta") }
            if let consent, age > consent.retentionDays {
                return .expiredRetention(ageDays: age, retentionDays: consent.retentionDays)
            }
        }
        if consent == nil { return .incomplete(reason: "Sem registro de aceite válido") }
        if !closing.complete { return .incomplete(reason: "Fechamento incompleto") }
        if closing.brlNetCents == nil && closing.usdNetCents == nil {
            return .incomplete(reason: "Fechamento sem saldo líquido conhecido")
        }
        if !closing.referenceMatched { return .incomplete(reason: "Fechamento sem referência independente conciliada") }
        if let active {
            let stale = Set(closing.sourceVersions.keys).union(active.keys)
                .filter { closing.sourceVersions[$0] != active[$0] }
                .sorted()
            if !stale.isEmpty { return .staleSourceVersion(sourceIDs: stale) }
        }
        return .valid
    }

    func discardAll(confirmed: Bool) throws {
        guard isAuthenticated() else { throw PilotStoreError.unauthenticated }
        guard confirmed else { throw PilotStoreError.confirmationRequired }
        lock.withLock {
            storage.delete(partitionKey: scope.partitionKey)
            alerts.removeAll()
        }
    }
}
