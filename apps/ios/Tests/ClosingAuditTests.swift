import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: ClosingAudit.compare(_ actual: WealthLedger, reference: [String: Money],
// currencies: [String: String], asOf: String, version: String) throws -> [Difference].
// Difference: Equatable { id, currency: String; delta: Decimal }. Usa
// actual.validated(); exige cobertura pronta, asOf igual e civil ISO válido,
// versão igual e não vazia, ids exatos de contas não vazios, moedas por conta
// iguais e saldos de referência assinados, finitos, em centavos e abaixo de
// 2^46 em módulo. Inconsistência de contrato lança APIError.invalidResponse.
// Retorna só as divergências por conta (actual.closing menos reference), em
// ordem de ID, sem agregar e sem emitir aceite de patrimônio.

private typealias Diferenca = ClosingAudit.Difference

/// Versão de 64 hex minúsculas, como sha256 do servidor.
private let versaoPadrao = String(repeating: "c3", count: 32)

/// Conta com opening == closing == expected e difference zero: coerente
/// com validated() quando não há lançamentos.
private func conta(id: String, moeda: String = "BRL", kind: String = "CHECKING", fechamento: String)
    -> WealthLedger.Account {
    let valor = Money(Decimal(string: fechamento)!)
    return WealthLedger.Account(id: id, name: id, kind: kind, currency: moeda,
                                opening: valor, closing: valor, expected: valor,
                                difference: Money(Decimal.zero))
}

/// Total BRL coerente com as contas: somas exatas e fluxos zerados.
private func totalBRL(_ contas: [WealthLedger.Account]) -> WealthLedger.Total {
    func soma(_ chave: KeyPath<WealthLedger.Account, Money>) -> Money {
        Money(contas.reduce(Decimal.zero) { $0 + $1[keyPath: chave].value })
    }
    let zero = Money(Decimal.zero)
    return WealthLedger.Total(currency: "BRL", opening: soma(\.opening), closing: soma(\.closing),
                              income: zero, expense: zero, internalTransfers: zero, cardPayments: zero,
                              pendingCredits: zero, pendingDebits: zero, unsplitDebt: zero,
                              purchases: zero, principal: zero, interest: zero, difference: soma(\.difference))
}

/// Ledger em BRL, sem lançamentos, com cobertura e data por parâmetro.
private func ledger(_ contas: [WealthLedger.Account], asOf: String? = "2026-06-30",
                    coverage: Bool? = true, versao: String = versaoPadrao) -> WealthLedger {
    WealthLedger(asOf: asOf, coverageReady: coverage, holdings: nil,
                 accounts: contas, totals: [totalBRL(contas)], entries: [],
                 issues: [], positions: [], availablePurchases: [], version: versao)
}

/// Referência textual convertida em Money.
private func referencia(_ pares: [String: String]) -> [String: Money] {
    pares.mapValues { Money(Decimal(string: $0)!) }
}

/// Confirma que a comparação falha com APIError.invalidResponse.
private func invalidResponseEsperado(_ operacao: () throws -> [Diferenca]) {
    do {
        _ = try operacao()
        Issue.record("esperava APIError.invalidResponse, mas a comparação passou")
    } catch let error as APIError {
        #expect(error == .invalidResponse)
    } catch {
        Issue.record("esperava APIError.invalidResponse, veio \(error)")
    }
}

// Synthetic response from wealthLedger() with one USD account and no liabilities.
@Test func avisoDePassivosNaoImpedeComparacaoDaConta() throws {
    let json = """
    {
      "version": "2302e3a79b896a9f52ca85f7e2d69e6b1574f181dc3f0c2cf8dbad8ec65bd3f7",
      "asOf": "2026-01-30",
      "accounts": [
        {
          "id": "bank",
          "name": "Conta",
          "kind": "CHECKING",
          "currency": "USD",
          "opening": "100.00",
          "closing": "100.00",
          "expected": "100.00",
          "difference": "0.00"
        }
      ],
      "entries": [],
      "totals": [
        {
          "currency": "USD",
          "opening": "100.00",
          "closing": "100.00",
          "difference": "0.00",
          "pendingCredits": "0.00",
          "pendingDebits": "0.00",
          "unsplitDebt": "0.00",
          "purchases": "0.00",
          "income": "0.00",
          "expense": "0.00",
          "internalTransfers": "0.00",
          "cardPayments": "0.00",
          "principal": "0.00",
          "interest": "0.00"
        }
      ],
      "positions": [],
      "holdings": [],
      "coverageReady": true,
      "availablePurchases": [],
      "issues": [
        "Ausência de passivos não confirmada."
      ]
    }
    """
    let bank = try JSONDecoder().decode(WealthLedger.self, from: Data(json.utf8))
    let result = try ClosingAudit.compare(bank, reference: ["bank": Money(99)],
        currencies: ["bank": "USD"], asOf: "2026-01-30", version: bank.version)
    #expect(result == [Diferenca(id: "bank", currency: "USD", delta: 1)])
}

// MARK: - Divergências

@Test func divergenciasPorContaEmOrdemDeID() throws {
    // Caixa 1000 e dívida -200 contra referência 990 e -190: +10 e -10.
    // As duas aparecem mesmo somando zero: o contrato não agrega.
    let actual = ledger([conta(id: "caixa", fechamento: "1000.00"),
                         conta(id: "divida", kind: "LOAN", fechamento: "-200.00")])
    let differences = try ClosingAudit.compare(
        actual,
        reference: referencia(["caixa": "990.00", "divida": "-190.00"]),
        currencies: ["caixa": "BRL", "divida": "BRL"],
        asOf: "2026-06-30",
        version: versaoPadrao)
    #expect(differences == [Diferenca(id: "caixa", currency: "BRL", delta: Decimal(string: "10.00")!),
                            Diferenca(id: "divida", currency: "BRL", delta: Decimal(string: "-10.00")!)])
}

@Test func semDivergenciaRetornaVazio() throws {
    let actual = ledger([conta(id: "caixa", fechamento: "1000.00"),
                         conta(id: "divida", kind: "LOAN", fechamento: "-200.00")])
    let differences = try ClosingAudit.compare(
        actual,
        reference: referencia(["caixa": "1000.00", "divida": "-200.00"]),
        currencies: ["caixa": "BRL", "divida": "BRL"],
        asOf: "2026-06-30",
        version: versaoPadrao)
    #expect(differences.isEmpty)
}

@Test func ordemPorIDNaoDependeDaOrdemDasContas() throws {
    // Contas declaradas fora de ordem alfabética; o resultado sai por ID.
    let actual = ledger([conta(id: "divida", kind: "LOAN", fechamento: "-200.00"),
                         conta(id: "caixa", fechamento: "1000.00")])
    let differences = try ClosingAudit.compare(
        actual,
        reference: referencia(["caixa": "990.00", "divida": "-190.00"]),
        currencies: ["caixa": "BRL", "divida": "BRL"],
        asOf: "2026-06-30",
        version: versaoPadrao)
    #expect(differences.map(\.id) == ["caixa", "divida"])
}

// MARK: - Cobertura, datas e versão

@Test func coberturaAusenteRecusada() {
    let contas = [conta(id: "caixa", fechamento: "1000.00")]
    let referenciaContas = referencia(["caixa": "990.00"])
    let moedas = ["caixa": "BRL"]
    invalidResponseEsperado {
        try ClosingAudit.compare(ledger(contas, coverage: false), reference: referenciaContas,
                                 currencies: moedas, asOf: "2026-06-30", version: versaoPadrao)
    }
    invalidResponseEsperado {
        try ClosingAudit.compare(ledger(contas, coverage: nil), reference: referenciaContas,
                                 currencies: moedas, asOf: "2026-06-30", version: versaoPadrao)
    }
}

@Test func dataDivergenteRecusada() {
    let actual = ledger([conta(id: "caixa", fechamento: "1000.00")])
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: referencia(["caixa": "990.00"]),
                                 currencies: ["caixa": "BRL"], asOf: "2026-07-31", version: versaoPadrao)
    }
}

@Test func dataForaDoCalendarioCivilRecusada() {
    // 30 de fevereiro não é data civil; mesmo igual nas duas pontas, cai.
    let actual = ledger([conta(id: "caixa", fechamento: "1000.00")], asOf: "2026-02-30")
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: referencia(["caixa": "990.00"]),
                                 currencies: ["caixa": "BRL"], asOf: "2026-02-30", version: versaoPadrao)
    }
}

@Test func asOfAusenteRecusado() {
    let actual = ledger([conta(id: "caixa", fechamento: "1000.00")], asOf: nil)
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: referencia(["caixa": "990.00"]),
                                 currencies: ["caixa": "BRL"], asOf: "2026-06-30", version: versaoPadrao)
    }
}

@Test func versaoDivergenteRecusada() {
    let actual = ledger([conta(id: "caixa", fechamento: "1000.00")])
    let outra = String(repeating: "d4", count: 32)
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: referencia(["caixa": "990.00"]),
                                 currencies: ["caixa": "BRL"], asOf: "2026-06-30", version: outra)
    }
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: referencia(["caixa": "990.00"]),
                                 currencies: ["caixa": "BRL"], asOf: "2026-06-30", version: "")
    }
}

@Test func versaoVaziaRecusada() {
    // Versão igual mas vazia nos dois lados ainda é contrato violado.
    let actual = ledger([conta(id: "caixa", fechamento: "1000.00")], versao: "")
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: referencia(["caixa": "990.00"]),
                                 currencies: ["caixa": "BRL"], asOf: "2026-06-30", version: "")
    }
}

// MARK: - Contas, moedas e saldos de referência

@Test func idsExatosRecusados() {
    let actual = ledger([conta(id: "caixa", fechamento: "1000.00"),
                         conta(id: "divida", kind: "LOAN", fechamento: "-200.00")])
    // Falta a dívida, sobra uma conta inexistente e a referência vazia.
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: referencia(["caixa": "990.00"]),
                                 currencies: ["caixa": "BRL", "divida": "BRL"],
                                 asOf: "2026-06-30", version: versaoPadrao)
    }
    invalidResponseEsperado {
        try ClosingAudit.compare(actual,
                                 reference: referencia(["caixa": "990.00", "divida": "-190.00",
                                                        "poupanca": "0.00"]),
                                 currencies: ["caixa": "BRL", "divida": "BRL"],
                                 asOf: "2026-06-30", version: versaoPadrao)
    }
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: [:],
                                 currencies: ["caixa": "BRL", "divida": "BRL"],
                                 asOf: "2026-06-30", version: versaoPadrao)
    }
}

@Test func idDeContaVazioRecusado() {
    // Id vazio passa pelo validated(), mas o contrato exige ids não vazios.
    let actual = ledger([conta(id: "", fechamento: "1000.00")])
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: referencia(["": "990.00"]),
                                 currencies: ["": "BRL"], asOf: "2026-06-30", version: versaoPadrao)
    }
}

@Test func moedaDivergenteRecusada() {
    let actual = ledger([conta(id: "caixa", fechamento: "1000.00"),
                         conta(id: "divida", kind: "LOAN", fechamento: "-200.00")])
    // Moeda declarada divergente da conta...
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: referencia(["caixa": "990.00", "divida": "-190.00"]),
                                 currencies: ["caixa": "USD", "divida": "BRL"],
                                 asOf: "2026-06-30", version: versaoPadrao)
    }
    // ...ou ausente para uma das contas.
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: referencia(["caixa": "990.00", "divida": "-190.00"]),
                                 currencies: ["caixa": "BRL"],
                                 asOf: "2026-06-30", version: versaoPadrao)
    }
}

@Test func saldoDeReferenciaForaDoContratoRecusado() {
    let actual = ledger([conta(id: "caixa", fechamento: "1000.00")])
    let moedas = ["caixa": "BRL"]
    // Fração de centavo.
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: referencia(["caixa": "990.005"]),
                                 currencies: moedas, asOf: "2026-06-30", version: versaoPadrao)
    }
    // Exatamente 2^46: o contrato exige módulo estritamente menor.
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: referencia(["caixa": "70368744177664"]),
                                 currencies: moedas, asOf: "2026-06-30", version: versaoPadrao)
    }
    // Idem em módulo negativo.
    invalidResponseEsperado {
        try ClosingAudit.compare(actual, reference: referencia(["caixa": "-70368744177664"]),
                                 currencies: moedas, asOf: "2026-06-30", version: versaoPadrao)
    }
}

// MARK: - Validação do ledger

@Test func ledgerInconsistenteLancaAntesDeComparar() {
    // difference 5 contra closing - expected 0: validated() barra primeiro.
    let quebrada = WealthLedger.Account(id: "caixa", name: "caixa", kind: "CHECKING", currency: "BRL",
                                        opening: Money(Decimal(string: "1000.00")!),
                                        closing: Money(Decimal(string: "1000.00")!),
                                        expected: Money(Decimal(string: "1000.00")!),
                                        difference: Money(Decimal(5)))
    invalidResponseEsperado {
        try ClosingAudit.compare(ledger([quebrada]), reference: referencia(["caixa": "990.00"]),
                                 currencies: ["caixa": "BRL"], asOf: "2026-06-30", version: versaoPadrao)
    }
}
