import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import Dinheiro

@MainActor
private struct SnapshotFixture {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let key = SymmetricKey(size: .bits256)
    let sample = CacheSnapshot(userID: "pessoa-sintetica-1", baseURL: "https://demo.invalid/api",
                               createdAt: Date(timeIntervalSince1970: 1_800_000_000.125),
                               payload: Data("conteudo-sintetico-confidencial".utf8), authFailed: false)

    func store() throws -> SnapshotStore { try SnapshotStore(directory: directory, key: key) }
    func save(_ value: CacheSnapshot) throws {
        try store().save(value, optIn: true, sessaoAutenticadaDesbloqueada: true, agora: value.createdAt)
    }
    func read(_ value: CacheSnapshot, age: TimeInterval = 1, enabled: Bool = true,
              unlocked: Bool = true) throws -> CacheSnapshot? {
        try store().read(userID: value.userID, baseURL: value.baseURL, optIn: enabled,
                         sessaoAutenticadaDesbloqueada: unlocked, agora: value.createdAt.addingTimeInterval(age))
    }
    func cleanup() { try? FileManager.default.removeItem(at: directory) }
}

@MainActor @Test func protectedSnapshotReopensAndExpires() throws {
    let f = SnapshotFixture()
    defer { f.cleanup() }
    let a = f.sample
    try f.save(a)
    #expect(try f.read(a, age: 0) == a)
    #expect(try f.read(a, age: CachePolicy.maxSnapshotAge - 1) == a)
    #expect(try f.read(a, age: CachePolicy.maxSnapshotAge) == nil)
    #expect(try f.read(a, age: -1) == nil)
    #expect(try f.read(a, enabled: false) == nil)
    #expect(try f.read(a, unlocked: false) == nil)
    let other = try SnapshotStore(directory: f.directory, key: SymmetricKey(size: .bits256))
    #expect(try other.read(userID: a.userID, baseURL: a.baseURL, optIn: true,
                           sessaoAutenticadaDesbloqueada: true, agora: a.createdAt) == nil)
    var failed = a
    failed.authFailed = true
    #expect(throws: SnapshotStore.Failure.unauthorized) { try f.save(failed) }
}

@MainActor @Test func protectedSnapshotIsolatesSessionsAndSupportsLogout() throws {
    let f = SnapshotFixture()
    defer { f.cleanup() }
    let a = f.sample
    try f.save(a)
    var b = a
    b.userID = "pessoa-sintetica-2"
    b.payload = Data("segunda".utf8)
    #expect(try f.read(b) == nil)
    var changed = a
    changed.baseURL += "/"
    #expect(try f.read(changed) == nil)
    try f.save(b)
    try f.store().remove(userID: a.userID, baseURL: a.baseURL)
    #expect(try f.read(a) == nil)
    #expect(try f.read(b) == b)
}

@MainActor @Test func protectedSnapshotRejectsCorruptionAndScopeSubstitution() throws {
    let f = SnapshotFixture()
    defer { f.cleanup() }
    let a = f.sample
    try f.save(a)
    let files = try FileManager.default.contentsOfDirectory(at: f.directory, includingPropertiesForKeys: nil)
    let databaseFiles = files.filter { $0.lastPathComponent.hasPrefix("Snapshots.store") }
    #expect(!databaseFiles.isEmpty)
    for file in databaseFiles {
        let bytes = try Data(contentsOf: file)
        for secret in [a.payload, Data(a.userID.utf8), Data(a.baseURL.utf8)] {
            #expect(bytes.range(of: secret) == nil)
        }
    }
    var b = a
    b.userID += "b"
    try f.save(b)
    let config = ModelConfiguration(url: f.directory.appendingPathComponent("Snapshots.store"),
                                    cloudKitDatabase: .none)
    let container = try ModelContainer(for: ProtectedSnapshot.self, configurations: config)
    let context = ModelContext(container)
    let rows = try context.fetch(FetchDescriptor<ProtectedSnapshot>())
    try #require(rows.count == 2)
    let original = rows[0].sealed
    rows[0].sealed = rows[1].sealed
    rows[1].sealed = original
    try context.save()
    #expect(throws: SnapshotStore.Failure.corrupt) { try f.read(a) }
    #expect(throws: SnapshotStore.Failure.corrupt) { try f.read(b) }
    for row in rows { row.sealed = Data([1, 2]) }
    try context.save()
    #expect(throws: SnapshotStore.Failure.corrupt) { try f.read(a) }
}

@MainActor @Test func sessionBalancesRequireOptInExpireAndClearOnExit() throws {
    let cache = OfflineBalances()
    let url = try #require(URL(string: "https://demo.invalid/api"))
    let now = Date(timeIntervalSince1970: 1800000000)
    cache.begin(id: UUID(), server: url)
    defer { cache.end() }
    cache.save(["BRL": 100], at: now)
    #expect(cache.read(at: now) == nil)
    cache.enable()
    cache.save(["BRL": 100, "USD": 20], at: now)
    #expect(cache.read(at: now)?.1 == ["BRL": 100, "USD": 20])
    cache.setUnlocked(false)
    #expect(cache.read(at: now) == nil)
    cache.setUnlocked(true)
    #expect(cache.read(at: now.addingTimeInterval(86400)) == nil)
    let fresh = now.addingTimeInterval(30)
    cache.save(["BRL": 101], at: fresh)
    #expect(cache.read(at: fresh)?.1 == ["BRL": 101])
    cache.end()
    #expect(!cache.enabled)
    cache.begin(id: UUID(), server: url)
    cache.enable()
    #expect(cache.read(at: fresh) == nil)
}
