import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

@Suite("Extrato paginado")
struct StatementTests {
    private func decode(_ json: String) throws -> StatementDTO {
        try JSONDecoder().decode(StatementDTO.self, from: Data(json.utf8))
    }

    private let emptyJSON = #"{"transactions":[],"pagination":{"page":1,"limit":50,"total":0,"totalPages":0}}"#

    @Test func decodesExamplePayload() throws {
        let json = #"{"transactions":[{"id":"a","description":"Loja","amount":"2.30","date":"2026-01-01T00:00:00.000Z","type":"EXPENSE","status":"CONFIRMED","accountId":"a"}],"pagination":{"page":1,"limit":50,"total":1,"totalPages":1}}"#
        let dto = try decode(json)
        let entry = try #require(dto.transactions.first)
        #expect(entry.id == "a")
        #expect(entry.description == "Loja")
        #expect(entry.date == "2026-01-01T00:00:00.000Z")
        #expect(entry.type == "EXPENSE")
        #expect(entry.status == "CONFIRMED")
        #expect(entry.accountId == "a")
        #expect(entry.amount.value == Decimal(230) / 100)
        #expect(dto.pagination.page == 1)
        #expect(dto.pagination.limit == 50)
        #expect(dto.pagination.total == 1)
        #expect(dto.pagination.totalPages == 1)
        // Moeda comprovada pelo mapa de contas.
        #expect(entry.currency(in: ["a": "BRL"]) == "BRL")
        // Moeda ausente não vira BRL por inferência.
        #expect(entry.currency(in: ["a": "USD"]) == "USD")
        #expect(entry.currency(in: [:]) == nil)
        #expect(entry.currency(in: ["b": "BRL"]) == nil)
    }

    @Test func transferWithoutSimpleAccountHasNoCurrency() throws {
        let json = #"{"transactions":[{"id":"t","description":"Transferência","amount":"10.00","date":"2026-01-02T00:00:00.000Z","type":"TRANSFER","status":"PENDING","accountId":null}],"pagination":{"page":2,"limit":50,"total":3,"totalPages":2}}"#
        let entry = try #require(try decode(json).transactions.first)
        #expect(entry.type == "TRANSFER")
        #expect(entry.accountId == nil)
        #expect(entry.currency(in: ["x": "BRL"]) == nil)
    }

    @Test func firstAndLastPageBoundaries() throws {
        let first = try decode(#"{"transactions":[],"pagination":{"page":1,"limit":50,"total":120,"totalPages":3}}"#)
        #expect(first.pagination.page == 1)
        #expect(first.pagination.totalPages == 3)
        let last = try decode(#"{"transactions":[],"pagination":{"page":3,"limit":50,"total":120,"totalPages":3}}"#)
        #expect(last.pagination.page == 3)
        var state = StatementPageState(totalPages: 3)
        let (id1, page1) = state.requesting(1)
        state = state.receive(try decode(#"{"transactions":[],"pagination":{"page":1,"limit":50,"total":120,"totalPages":3}}"#),
                              requestId: id1, for: page1)
        #expect(state.canGoBack == false)
        #expect(state.canGoForward == true)
        let (id3, page3) = state.requesting(3)
        state = state.receive(last, requestId: id3, for: page3)
        #expect(state.canGoBack == true)
        #expect(state.canGoForward == false)
        #expect(state.page == 3)
    }

    @Test func emptyStatement() throws {
        let dto = try decode(emptyJSON)
        #expect(dto.transactions.isEmpty)
        var state = StatementPageState()
        let (id, page) = state.requesting(1)
        state = state.receive(dto, requestId: id, for: page)
        #expect(state.isEmpty)
        #expect(state.entries.isEmpty)
        #expect(state.total == 0)
    }

    @Test func staleResponseIsIgnored() throws {
        let late = try decode(#"{"transactions":[{"id":"old","description":"Antiga","amount":"1.00","date":"2026-01-01T00:00:00.000Z","type":"INCOME","status":"RECONCILED","accountId":"a"}],"pagination":{"page":1,"limit":50,"total":1,"totalPages":1}}"#)
        var state = StatementPageState()
        let (id1, page1) = state.requesting(1)
        // Chega uma resposta de página 2 com identificador maior antes.
        let (id2, page2) = state.requesting(2)
        let newer = try decode(#"{"transactions":[],"pagination":{"page":2,"limit":50,"total":50,"totalPages":1}}"#)
        #expect(state.receive(late, requestId: id1, for: page1).entries.isEmpty)
        state = state.receive(newer, requestId: id2, for: page2)
        #expect(state.page == 2)
        // A resposta atrasada da primeira solicitação chega depois e é ignorada.
        let after = state.receive(late, requestId: id1, for: page1)
        #expect(after.page == 2)
        #expect(after.entries.isEmpty)
    }
}

@Test func transferRequiresBothCurrenciesAndIgnoresAuxiliaryAccount() throws {
    let json = #"{"id":"x","description":"Envio","type":"TRANSFER","status":"CONFIRMED","date":"2026-01-02","amount":"2","accountId":"c","transferFromId":"a","transferToId":"b"}"#
    let entry = try JSONDecoder().decode(StatementDTO.Entry.self, from: Data(json.utf8))
    #expect(entry.currency(in: ["a":"BRL","b":"BRL","c":"USD"]) == "BRL")
    #expect(entry.currency(in: ["a":"BRL","b":"USD"]) == nil)
    #expect(entry.currency(in: ["c":"USD"]) == nil)
}

@Test func resetDoesNotReusePageIdentifier() {
    var previous = StatementPageState.empty
    var fresh = StatementPageState.empty
    let old = previous.requesting(1)
    let new = fresh.requesting(1)
    #expect(old.id != new.id)
}
