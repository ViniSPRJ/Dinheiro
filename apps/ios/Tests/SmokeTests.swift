import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

@Test func decodesAccountBalanceWithoutLosingCents() throws {
    let payload = #"{"status":"success","data":{"accounts":[{"id":"a1","name":"Conta","currency":"BRL","institution":null,"isActive":true,"isArchived":false,"currentBalance":"-10.01"}]}}"#
    let response = try JSONDecoder().decode(Envelope<AccountsDTO>.self, from: Data(payload.utf8))
    let account = try #require(response.data.accounts.first)
    #expect(account.currency == "BRL")
    #expect(account.currentBalance.value == Decimal(-1001) / 100)
    #expect(account.institution == nil)
}
