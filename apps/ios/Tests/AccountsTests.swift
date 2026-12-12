import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private func decodeAccounts(_ json: String) throws -> AccountsDTO {
    struct Box: Decodable { let data: AccountsDTO }
    return try JSONDecoder().decode(Box.self, from: Data(#"{"data":\#(json)}"#.utf8)).data
}

@Test func decodesMinimalAccount() throws {
    let payload = #"{"accounts":[{"id":"a","name":"Conta","currency":"USD","currentBalance":"10.01","institution":null,"isActive":true,"isArchived":false}]}"#
    let dto = try decodeAccounts(payload)
    let account = try #require(dto.accounts.first)
    #expect(account.id == "a")
    #expect(account.name == "Conta")
    #expect(account.currency == "USD")
    #expect(account.institution == nil)
    #expect(account.currentBalance.value == Decimal(1001) / 100)
    #expect(account.isActive == true)
    #expect(account.isArchived == false)
}

@Test func requiresActiveAndArchivedFlags() throws {
    let payload = #"{"accounts":[{"id":"a","name":"Conta","currency":"BRL","currentBalance":"1.00","institution":null,"isActive":true}]}"#
    #expect(throws: (any Error).self) { try decodeAccounts(payload) }
}

@Test func groupsBalancesByCurrency() throws {
    let payload = #"""
    {"accounts":[
        {"id":"a1","name":"Banco","currency":"BRL","currentBalance":"100.00","institution":"Banco","isActive":true,"isArchived":false},
        {"id":"a2","name":"Corretora","currency":"BRL","currentBalance":"50.50","institution":null,"isActive":true,"isArchived":false},
        {"id":"a3","name":"Passagem","currency":"USD","currentBalance":"20.00","institution":null,"isActive":true,"isArchived":false}
    ]}
    """#
    let dto = try decodeAccounts(payload)
    let balances = dto.activeBalances
    #expect(balances.count == 2)
    #expect(balances["BRL"] == Decimal(15050) / 100)
    #expect(balances["USD"] == Decimal(20))
}

@Test func inactiveAndArchivedExcluded() throws {
    let payload = #"""
    {"accounts":[
        {"id":"a1","name":"Inativa","currency":"BRL","currentBalance":"100.00","institution":null,"isActive":false,"isArchived":false},
        {"id":"a2","name":"Arquivada","currency":"BRL","currentBalance":"100.00","institution":null,"isActive":true,"isArchived":true},
        {"id":"a3","name":"Ativa","currency":"BRL","currentBalance":"10.00","institution":null,"isActive":true,"isArchived":false}
    ]}
    """#
    let dto = try decodeAccounts(payload)
    #expect(dto.activeBalances == ["BRL": Decimal(10)])
}

@Test func nilInstitutionAccepted() throws {
    let payload = #"{"accounts":[{"id":"a","name":"Conta","currency":"EUR","currentBalance":"0.00","institution":null,"isActive":true,"isArchived":false}]}"#
    let dto = try decodeAccounts(payload)
    #expect(dto.accounts.first?.institution == nil)
}

@Test func namedInstitutionAccepted() throws {
    let payload = #"{"accounts":[{"id":"a","name":"Conta","currency":"EUR","currentBalance":"0.00","institution":"Banco do Brasil","isActive":true,"isArchived":false}]}"#
    let dto = try decodeAccounts(payload)
    #expect(dto.accounts.first?.institution == "Banco do Brasil")
}

@Test func negativeBalanceAllowed() throws {
    let payload = #"{"accounts":[{"id":"a","name":"Cartão","currency":"BRL","currentBalance":"-25.75","institution":null,"isActive":true,"isArchived":false}]}"#
    let dto = try decodeAccounts(payload)
    #expect(dto.accounts.first?.currentBalance.value == Decimal(-2575) / 100)
    #expect(dto.activeBalances["BRL"] == Decimal(-2575) / 100)
}

@Test func negativeBalanceStillCounts() throws {
    let payload = #"""
    {"accounts":[
        {"id":"a1","name":"Cartão","currency":"BRL","currentBalance":"-25.75","institution":null,"isActive":true,"isArchived":false},
        {"id":"a2","name":"Fechada","currency":"BRL","currentBalance":"-999.00","institution":null,"isActive":true,"isArchived":true}
    ]}
    """#
    let dto = try decodeAccounts(payload)
    #expect(dto.activeBalances == ["BRL": Decimal(-2575) / 100])
}

@Test func missingRequiredFieldRejected() throws {
    for payload in [
        #"{"accounts":[{"name":"Conta","currency":"BRL","currentBalance":"1.00","institution":null,"isActive":true,"isArchived":false}]}"#,
        #"{"accounts":[{"id":"a","currency":"BRL","currentBalance":"1.00","institution":null,"isActive":true,"isArchived":false}]}"#,
        #"{"accounts":[{"id":"a","name":"Conta","currentBalance":"1.00","institution":null,"isActive":true,"isArchived":false}]}"#,
        #"{"accounts":[{"id":"a","name":"Conta","currency":"BRL","institution":null,"isActive":true,"isArchived":false}]}"#,
        #"{"accounts":[{"id":"a","name":"Conta","currency":"BRL","currentBalance":"1.00","institution":null,"isArchived":false}]}"#,
        #"{"accounts":[{"id":"a","name":"Conta","currency":"BRL","currentBalance":"1.00","institution":null,"isActive":true}]}"#,
    ] {
        #expect(throws: (any Error).self) { try decodeAccounts(payload) }
    }
}

@Test func activeBalancesEmptyWithoutAccounts() throws {
    let dto = try decodeAccounts(#"{"accounts":[]}"#)
    #expect(dto.activeBalances.isEmpty)
}
