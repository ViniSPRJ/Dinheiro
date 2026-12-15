import Foundation
import Testing
@testable import Dinheiro

@MainActor @Test func closingReferenceRechecksSessionAndKeepsSheetLocal() async throws {
    let data = """
    {"status":"success","data":{
      "asOf":"2026-06-30","version":"\(String(repeating: "a", count: 64))","coverageReady":true,
      "accounts":[{"id":"a","name":"Caixa","kind":"CHECKING","currency":"BRL",
                   "opening":100,"closing":100,"expected":100,"difference":0}],
      "totals":[{"currency":"BRL","opening":100,"closing":100,"income":0,"expense":0,
                 "internalTransfers":0,"cardPayments":0,"pendingCredits":0,"pendingDebits":0,
                 "unsplitDebt":0,"purchases":0,"principal":0,"interest":0,"difference":0}],
      "entries":[],"positions":[],"issues":[],"availablePurchases":[]}}
    """
    let store = SessionStore(transport: { request in
        let url = try #require(request.url)
        let payload: String
        if url.lastPathComponent == "login" {
            payload = #"{"status":"success","data":{"accessToken":"synthetic"}}"#
        } else {
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic")
            #expect(url.query == nil)
            if url.path == "/api/analytics/wealth-ledger/preview" {
                let body = try #require(request.httpBody)
                let object = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
                #expect(Set(object.keys) == Set(["version", "pairs", "purchases"]))
                #expect(!String(decoding: body, as: UTF8.self).contains("99,99"))
            } else {
                #expect(url.path == "/api/analytics/wealth-ledger")
                #expect(request.httpBody == nil)
            }
            payload = data
        }
        return (Data(payload.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }, authenticate: { true })
    try await store.signIn(URL(string: "https://demo.invalid/api")!, "a@example.invalid", "synthetic")
    let repository = try #require(FinanceRepository(session: store))
    let original = try await repository.wealthLedger()
    let reference = "data;conta;moeda;saldo\n2026-06-30;Caixa;BRL;99,99"
    let pair = WealthPair(debitId: "out", creditId: "in", interest: "0.00")
    for pairs in [[], [pair]] {
        let fresh = try await repository.wealthLedger(version: original.version, pairs: pairs)
        let report = try ClosingReference.compare(text: reference, original: original, fresh: fresh)
        #expect(report.rows.first?.delta == Decimal(string: "0.01"))
        #expect(!report.matches)
    }
    store.lock()
    do {
        _ = try await repository.wealthLedger(version: original.version)
        Issue.record("A sessão bloqueada permitiu conferir o razão")
    } catch APIError.expired {}
}
