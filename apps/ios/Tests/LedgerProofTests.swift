import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: LedgerProof.close faz o fechamento autenticado temporário do razão
// patrimonial. balances e valuations chegam em formato vírgula por id; currencies
// traz a moeda de cada conta e de cada posição; included são posições já incluídas
// no saldo da corretora, que não voltam a somar. Havendo dívida no razão, sem
// liabilitiesConfirmed o fechamento não sai; qualquer conta que divergir um
// centavo dos balances informados também devolve nil. brl/usd são os líquidos
// nativos por moeda; inBRL/inUSD só existem com PTAX exata — a taxa da própria
// data do asOf — e só quando há conversão a fazer; sem taxa exata os nativos são
// preservados e as conversões ficam nil.

private let asOf = "2026-06-30"

// Razão coerente e validável: corrente BRL 1000.00, global USD 100.00 e dívida
// (LOAN) BRL -200.00, sem lançamentos e diferenças zeradas. A posição "tesouro"
// (BRL 50.00) entra só por valuations; o ledger a nomeia em holdings/positions.
private let ledgerJSON = """
{
  "accounts": [
    {"id": "corrente", "name": "Conta corrente", "kind": "CHECKING", "currency": "BRL",
     "opening": "1000.00", "closing": "1000.00", "expected": "1000.00", "difference": "0.00"},
    {"id": "global", "name": "Conta global", "kind": "CHECKING", "currency": "USD",
     "opening": "100.00", "closing": "100.00", "expected": "100.00", "difference": "0.00"},
    {"id": "divida", "name": "Empréstimo", "kind": "LOAN", "currency": "BRL",
     "opening": "-200.00", "closing": "-200.00", "expected": "-200.00", "difference": "0.00"}
  ],
  "totals": [
    {"currency": "BRL", "opening": "800.00", "closing": "800.00", "income": "0.00",
     "expense": "0.00", "internalTransfers": "0.00", "cardPayments": "0.00",
     "pendingCredits": "0.00", "pendingDebits": "0.00", "unsplitDebt": "0.00",
     "purchases": "0.00", "principal": "0.00", "interest": "0.00", "difference": "0.00"},
    {"currency": "USD", "opening": "100.00", "closing": "100.00", "income": "0.00",
     "expense": "0.00", "internalTransfers": "0.00", "cardPayments": "0.00",
     "pendingCredits": "0.00", "pendingDebits": "0.00", "unsplitDebt": "0.00",
     "purchases": "0.00", "principal": "0.00", "interest": "0.00", "difference": "0.00"}
  ],
  "entries": [],
  "issues": [],
  "positions": ["Tesouro Selic 2029"],
  "availablePurchases": [],
  "version": "1",
  "asOf": "2026-06-30",
  "coverageReady": true,
  "holdings": [{"id": "tesouro", "name": "Tesouro Selic 2029"}]
}
"""

private func baseLedger() throws -> WealthLedger {
    let ledger = try JSONDecoder().decode(WealthLedger.self, from: Data(ledgerJSON.utf8))
    return try ledger.validated()
}

private let balances = ["corrente": "1000,00", "global": "100,00", "divida": "-200,00"]
private let valuations = ["tesouro": "50,00"]
private let currencies = ["corrente": "BRL", "global": "USD", "divida": "BRL", "tesouro": "BRL"]

/// PTAX exata do fechamento: 5,00 BRL por USD em 2026-06-30, a data do asOf.
private let taxaExata = PTAX(date: asOf, rate: Money(5))

@Test func fechamentoCompletoComPTAXExata() throws {
    let ledger = try baseLedger()
    let proof = try #require(LedgerProof.close(
        ledger, balances: balances, valuations: valuations, currencies: currencies,
        included: [], liabilitiesConfirmed: true, quote: taxaExata))
    // 1000 - 200 + 50 = 850 BRL; 100 USD; a 5 fica 1350 BRL e 270 USD.
    #expect(proof.brl == Decimal(string: "850.00"))
    #expect(proof.usd == Decimal(string: "100.00"))
    #expect(proof.inBRL == Decimal(string: "1350.00"))
    #expect(proof.inUSD == Decimal(string: "270.00"))
}

@Test func semTaxaExataPreservaNativos() throws {
    let ledger = try baseLedger()
    let proof = try #require(LedgerProof.close(
        ledger, balances: balances, valuations: valuations, currencies: currencies,
        included: [], liabilitiesConfirmed: true, quote: nil))
    // Sem PTAX exata não há conversão: os nativos sobrevivem intactos.
    #expect(proof.brl == Decimal(string: "850.00"))
    #expect(proof.usd == Decimal(string: "100.00"))
    #expect(proof.inBRL == nil)
    #expect(proof.inUSD == nil)
}

@Test func posicaoJaIncluidaNoSaldoNaoDuplica() throws {
    let raw = ledgerJSON.replacingOccurrences(of: "CHECKING", with: "INVESTMENT")
        .replacingOccurrences(of: #""id": "tesouro""#, with: #""id": "tesouro", "brokerageId": "corrente""#)
    let ledger = try JSONDecoder().decode(WealthLedger.self, from: Data(raw.utf8))
    let proof = try #require(LedgerProof.close(
        ledger, balances: balances, valuations: valuations, currencies: currencies,
        included: ["tesouro"], liabilitiesConfirmed: true, quote: taxaExata))
    // Sem os 50 da posição: 800 BRL; a 5 fica 1300 BRL e 260 USD.
    #expect(proof.brl == Decimal(string: "800.00"))
    #expect(proof.usd == Decimal(string: "100.00"))
    #expect(proof.inBRL == Decimal(string: "1300.00"))
    #expect(proof.inUSD == Decimal(string: "260.00"))
}

@Test func dividaSemConfirmacaoNaoFecha() throws {
    let ledger = try baseLedger()
    #expect(LedgerProof.close(
        ledger, balances: balances, valuations: valuations, currencies: currencies,
        included: [], liabilitiesConfirmed: false, quote: taxaExata) == nil)
}

@Test func divergenciaDeUmCentavoNaContaNaoFecha() throws {
    let ledger = try baseLedger()
    let divergente = ["corrente": "1000,01", "global": "100,00", "divida": "-200,00"]
    #expect(LedgerProof.close(
        ledger, balances: divergente, valuations: valuations, currencies: currencies,
        included: [], liabilitiesConfirmed: true, quote: taxaExata) == nil)
}

@Test func posicaoSemCorretoraNaoPodeSerOmitida() throws {
    let ledger = try baseLedger()
    #expect(LedgerProof.close(ledger, balances: balances, valuations: [:], currencies: currencies,
        included: ["tesouro"], liabilitiesConfirmed: true, quote: taxaExata) == nil)
}

@Test func taxaDeOntemNaoConsolida() throws {
    let ledger = try baseLedger()
    let result = try #require(LedgerProof.close(ledger, balances: balances, valuations: valuations,
        currencies: currencies, included: [], liabilitiesConfirmed: true, quote: PTAX(date: "2026-06-29", rate: Money(5))))
    #expect(result.inBRL == nil && result.inUSD == nil)
}

@Test func priorClosingRequiresCompleteMatchingScope() throws {
    let ledger = try baseLedger()
    func point(_ accounts: [String: String], _ positions: [String: String], confirmed: Bool = true,
               date: String = "2026-05-29", quote: PTAX? = nil) -> ClosingPoint? {
        PriorClosing(date: date, balances: accounts, valuations: positions, confirmed: confirmed)
            .point(ledger: ledger, currencies: currencies, included: [], quote: quote)
    }
    let quote = PTAX(date: "2026-05-29", rate: Money(5))
    let result = try #require(point(balances, valuations, quote: quote))
    #expect(result.brl == 850 && result.usd == 100 && result.rate == 5)
    #expect(point(balances, valuations, quote: taxaExata)?.rate == nil)
    #expect(point(balances, valuations, confirmed: false) == nil)
    #expect(point(balances, valuations, date: asOf) == nil)
    #expect(point(balances, [:]) == nil)
    #expect(point(balances, ["tesouro": "-1,00"]) == nil)
    var accounts = balances
    accounts["divida"] = nil
    #expect(point(accounts, valuations) == nil)
    accounts["divida"] = "200,00"
    #expect(point(accounts, valuations) == nil)
}

@Test func explicitCentAdjustmentClosesTheBridge() throws {
    let first = ClosingPoint(date: "2026-06-01", brl: 0, usd: Decimal(string: "0.01")!, rate: 5)
    let last = ClosingPoint(date: "2026-06-02", brl: 0, usd: Decimal(string: "0.02")!, rate: Decimal(string: "5.5"))
    let result = try #require(ClosingChange.compare(first, last, currency: "BRL"))
    #expect(result.adjustment == Decimal(string: "-0.01"))
    #expect(result.change == result.balance + result.fx + result.adjustment)
}
