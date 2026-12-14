import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: WealthLedger Decodable/Sendable com accounts/totals/entries/issues/
// positions/version; Account com kind em inglês Prisma (inclusive INVESTMENT) e
// saldos assinados; Total por moeda com transferências internas não negativas e
// entry.kind em português (crédito usa to, débito usa from). validated() aceita o
// payload consistente e lança para: IDs repetidos, fechamento fora de
// expected+difference, moeda desconhecida, referências inválidas e juros acima
// do valor. Money.value é Decimal: comparamos números, não texto.
private func validated(_ json: String) throws -> WealthLedger {
    let ledger = try JSONDecoder().decode(WealthLedger.self, from: Data(json.utf8))
    return try ledger.validated()
}

private let base = """
{
  "accounts": [
    {"id": "a1", "name": "Conta corrente", "kind": "CHECKING", "currency": "BRL",
     "opening": "100.00", "closing": "102.50", "expected": "102.50", "difference": "0.00"},
    {"id": "a2", "name": "Investimento", "kind": "INVESTMENT", "currency": "BRL",
     "opening": "0.00", "closing": "17.50", "expected": "17.50", "difference": "0.00"}
  ],
  "totals": [
    {"currency": "BRL", "opening": "100.00", "closing": "120.00", "income": "20.00",
     "expense": "0.00", "internalTransfers": "2.50", "cardPayments": "0.00",
     "pendingCredits": "0.00", "pendingDebits": "0.00", "unsplitDebt": "0.00", "purchases": "0.00", "principal": "0.00", "interest": "0.00", "difference": "0.00"}
  ],
  "entries": [
    {"id": "transfer", "date": "2026-12-01", "description": "Resgate", "kind": "Transferência interna",
     "currency": "BRL", "amount": "2.50", "from": "a2", "to": "a1", "interest": "0.00"},
    {"id": "e1", "date": "2026-12-01", "description": "Reembolso", "kind": "Reembolso",
     "currency": "BRL", "amount": "20.00", "from": null, "to": "a2", "interest": "0.00"}
  ],
  "issues": ["Saldo a conferir em janeiro"],
  "availablePurchases": [], "positions": ["Tesouro Selic 2029"],
  "version": "1"
}
"""

@Test func decodificaSucessoBRL() throws {
    let ledger = try validated(base)
    #expect(ledger.version == "1")
    #expect(ledger.accounts.count == 2)
    #expect(ledger.accounts[1].kind == "INVESTMENT")
    #expect(ledger.accounts[1].closing.value == Decimal(string: "17.50"))
    #expect(ledger.totals[0].internalTransfers.value == Decimal(string: "2.50"))
    #expect(ledger.entries[1].kind == "Reembolso")
    #expect(ledger.entries[1].to == "a2")
    #expect(ledger.issues == ["Saldo a conferir em janeiro"])
    #expect(ledger.positions == ["Tesouro Selic 2029"])
}

@Test func decodificaSucessoUSDComCredito() throws {
    let ledger = try validated("""
    {
      "accounts": [
        {"id": "c1", "name": "Global", "kind": "INVESTMENT", "currency": "USD",
         "opening": "500.00", "closing": "1234.56", "expected": "1234.56", "difference": "0.00"}
      ],
      "totals": [
        {"currency": "USD", "opening": "500.00", "closing": "1234.56", "income": "734.56",
         "expense": "0.00", "internalTransfers": "0.00", "cardPayments": "0.00",
         "pendingCredits": "0.00", "pendingDebits": "0.00", "unsplitDebt": "0.00", "purchases": "0.00", "principal": "0.00", "interest": "0.00", "difference": "0.00"}
      ],
      "entries": [
        {"id": "u1", "date": "2026-12-03", "description": "Dividend", "kind": "Rendimento",
         "currency": "USD", "amount": "734.56", "from": null, "to": "c1", "interest": "0.00"}
      ],
      "issues": [],
      "availablePurchases": [], "positions": [],
      "version": "1"
    }
    """)
    #expect(ledger.totals[0].currency == "USD")
    #expect(ledger.entries[0].amount.value == Decimal(string: "734.56"))
    #expect(ledger.entries[0].from == nil)
    #expect(ledger.entries[0].to == "c1")
}

@Test func centavoDeDivergenciaExplicitoEValido() throws {
    // closing 102.51 = expected 102.50 + difference 0.01; total acompanha.
    let json = base.replacingOccurrences(of: "\"closing\": \"102.50\", \"expected\": \"102.50\", \"difference\": \"0.00\"",
                                         with: "\"closing\": \"102.51\", \"expected\": \"102.50\", \"difference\": \"0.01\"")
        .replacingOccurrences(of: "\"closing\": \"120.00\"", with: "\"closing\": \"120.01\"")
        .replacingOccurrences(of: "\"interest\": \"0.00\", \"difference\": \"0.00\"}", with: "\"interest\": \"0.00\", \"difference\": \"0.01\"}")
    let ledger = try validated(json)
    #expect(ledger.accounts[0].difference.value == Decimal(string: "0.01"))
    #expect(ledger.totals[0].difference.value == Decimal(string: "0.01"))
}

@Test func idsRepetidosLancam() throws {
    let json = base.replacingOccurrences(of: "\"id\": \"a2\"", with: "\"id\": \"a1\"")
    #expect(throws: Error.self) { try validated(json) }
    // Segunda entrada com o mesmo id e1.
    let entradas = base.replacingOccurrences(of: "transfer", with: "e1")
    #expect(throws: Error.self) { try validated(entradas) }
}

@Test func fechamentoInconsistenteLanca() throws {
    // Só o closing da conta muda; expected + difference != closing.
    let json = base.replacingOccurrences(of: "\"closing\": \"102.50\", \"expected\": \"102.50\"",
                                         with: "\"closing\": \"102.49\", \"expected\": \"102.50\"")
    #expect(throws: Error.self) { try validated(json) }
}

@Test func referenciaInvalidaLanca() throws {
    // from em débito precisa existir; "to" do crédito também.
    let json = base.replacingOccurrences(of: "\"to\": \"a2\"", with: "\"to\": \"zzz\"")
    #expect(throws: Error.self) { try validated(json) }
}

@Test func referenciaInvalidaEmDebitoLanca() throws {
    // Débito com from apontando para conta inexistente.
    let json = """
    {
      "accounts": [
        {"id": "a1", "name": "Conta corrente", "kind": "CHECKING", "currency": "BRL",
         "opening": "100.00", "closing": "95.00", "expected": "95.00", "difference": "0.00"}
      ],
      "totals": [
        {"currency": "BRL", "opening": "100.00", "closing": "95.00", "income": "0.00",
         "expense": "5.00", "internalTransfers": "0.00", "cardPayments": "0.00",
         "pendingCredits": "0.00", "pendingDebits": "0.00", "unsplitDebt": "0.00", "purchases": "0.00", "principal": "0.00", "interest": "0.00", "difference": "0.00"}
      ],
      "entries": [
        {"id": "e1", "date": "2026-12-01", "description": "Mercado", "kind": "Compra",
         "currency": "BRL", "amount": "5.00", "from": "zzz", "to": null, "interest": "0.00"}
      ],
      "issues": [],
      "availablePurchases": [], "positions": [],
      "version": "1"
    }
    """
    #expect(throws: Error.self) { try validated(json) }
}

@Test func jurosAcimaDoValorLancam() throws {
    // Juros do lançamento maiores que o valor do lançamento.
    let json = base.replacingOccurrences(of: "\"interest\": \"0.00\"}\n  ],\n  \"issues\"",
                                         with: "\"interest\": \"25.00\"}\n  ],\n  \"issues\"")
    #expect(throws: Error.self) { try validated(json) }
}

@Test func moedaDesconhecidaLanca() throws {
    let json = base.replacingOccurrences(of: "\"currency\": \"BRL\"",
                                         with: "\"currency\": \"EUR\"")
    #expect(throws: Error.self) { try validated(json) }
}