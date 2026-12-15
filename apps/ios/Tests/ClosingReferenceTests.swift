import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: ClosingReference.compare(text: String, original: WealthLedger,
// fresh: WealthLedger) throws -> ClosingReference. A planilha tem cabeçalho
// exato data;conta;moeda;saldo e linhas ISO;nome exato;BRL ou USD;decimal
// assinado com vírgula, duas casas e sem milhar (LedgerProof.amount). Aceita
// tab no lugar de ; e CRLF. Exige versão, data, mesmas contas, nomes, moedas,
// tipos e saldos originais, e cobertura nos dois ledgers, com nomes únicos.
// O report traz matches, rows (name, currency, actual, reference e delta =
// sistema menos planilha) e totals por moeda com os mesmos campos menos name,
// sem assumir ordem. Fixtures adaptadas de ClosingAuditTests.

private let versaoPadrao = String(repeating: "c3", count: 32)

/// Conta com expected == abertura e difference == fechamento - abertura:
/// coerente com validated() quando não há lançamentos.
private func conta(id: String, name: String, moeda: String = "BRL", kind: String = "CHECKING",
                   fechamento: String, abertura: String? = nil) -> WealthLedger.Account {
    let fechar = Decimal(string: fechamento)!
    let abrir = Decimal(string: abertura ?? fechamento)!
    return WealthLedger.Account(id: id, name: name, kind: kind, currency: moeda,
                                opening: Money(abrir), closing: Money(fechar),
                                expected: Money(abrir), difference: Money(fechar - abrir))
}

/// Total por moeda coerente com as contas: somas exatas e fluxos zerados.
private func totalContas(_ contas: [WealthLedger.Account], currency: String = "BRL") -> WealthLedger.Total {
    func soma(_ chave: KeyPath<WealthLedger.Account, Money>) -> Money {
        Money(contas.reduce(Decimal.zero) { $0 + $1[keyPath: chave].value })
    }
    let zero = Money(Decimal.zero)
    return WealthLedger.Total(currency: currency, opening: soma(\.opening), closing: soma(\.closing),
                              income: zero, expense: zero, internalTransfers: zero, cardPayments: zero,
                              pendingCredits: zero, pendingDebits: zero, unsplitDebt: zero,
                              purchases: zero, principal: zero, interest: zero, difference: soma(\.difference))
}

/// Ledger em BRL, sem lançamentos, com cobertura e data por parâmetro.
private func ledger(_ contas: [WealthLedger.Account], asOf: String = "2026-06-30",
                    coverage: Bool? = true, versao: String = versaoPadrao) -> WealthLedger {
    WealthLedger(asOf: asOf, coverageReady: coverage, holdings: nil,
                 accounts: contas, totals: [totalContas(contas)], entries: [],
                 issues: [], positions: [], availablePurchases: [], version: versao)
}

/// Caixa 1000 e dívida -200, base das comparacoes.
private let ledgerPadrao = ledger([
    conta(id: "caixa", name: "Conta caixa", fechamento: "1000.00"),
    conta(id: "divida", name: "Dívida cartão", kind: "LOAN", fechamento: "-200.00"),
])

/// Linha da planilha no formato ISO;nome;moeda;saldo.
private func linha(_ nome: String, _ moeda: String = "BRL", saldo: String = "0,00",
                   data: String = "2026-06-30", separador: String = ";") -> String {
    [data, nome, moeda, saldo].joined(separator: separador)
}

/// Planilha completa com cabeçalho, saldo por conta e separador/fim de linha.
private func planilha(_ caixa: String = "1000,00", _ divida: String = "-200,00",
                      separador: String = ";", fimDeLinha: String = "\n") -> String {
    let linhas = [linha("Conta caixa", saldo: caixa, separador: separador),
                  linha("Dívida cartão", saldo: divida, separador: separador)]
    let cabecalho = ["data", "conta", "moeda", "saldo"].joined(separator: separador)
    return ([cabecalho] + linhas).joined(separator: fimDeLinha) + fimDeLinha
}

/// Planilha de ponto e vírgula com linhas personalizadas.
private func planilhaTexto(_ linhas: [String]) -> String {
    let cabecalho = ["data", "conta", "moeda", "saldo"].joined(separator: ";")
    return ([cabecalho] + linhas).joined(separator: "\n") + "\n"
}

/// Confirma que a comparação falha; o tipo concreto do erro não é contrato.
private func falhaEsperado(_ operacao: () throws -> ClosingReference) {
    do {
        _ = try operacao()
        Issue.record("esperava falha, mas a comparação passou")
    } catch {
        // Qualquer erro satisfaz o contrato.
    }
}

// MARK: - Casos que casam

@Test func planilhaExataCasa() throws {
    let report = try ClosingReference.compare(text: planilha(), original: ledgerPadrao,
                                              fresh: ledgerPadrao)
    #expect(report.matches)
    let caixa = report.rows.first(where: { $0.name == "Conta caixa" })
    #expect(caixa?.currency == "BRL")
    #expect(caixa?.actual == Decimal(string: "1000.00"))
    #expect(caixa?.reference == Decimal(string: "1000.00"))
    #expect(caixa?.delta == Decimal(0))
    let divida = report.rows.first(where: { $0.name == "Dívida cartão" })
    #expect(divida?.actual == Decimal(string: "-200.00"))
    #expect(divida?.reference == Decimal(string: "-200.00"))
    #expect(divida?.delta == Decimal(0))
    let total = report.totals.first(where: { $0.currency == "BRL" })
    #expect(total?.actual == Decimal(string: "800.00"))
    #expect(total?.reference == Decimal(string: "800.00"))
    #expect(total?.delta == Decimal(0))
}

@Test func compensacaoNaoMascaraDivergenciaPorConta() throws {
    // Caixa +10 e dívida -10 se compensam no total, mas não na auditoria.
    let report = try ClosingReference.compare(text: planilha("990,00", "-190,00"),
                                              original: ledgerPadrao, fresh: ledgerPadrao)
    #expect(!report.matches)
    let caixa = report.rows.first(where: { $0.name == "Conta caixa" })
    // Sistema menos planilha: 1000 - 990 = +10.
    #expect(caixa?.actual == Decimal(string: "1000.00"))
    #expect(caixa?.reference == Decimal(string: "990.00"))
    #expect(caixa?.delta == Decimal(string: "10.00"))
    let divida = report.rows.first(where: { $0.name == "Dívida cartão" })
    // -200 - (-190) = -10.
    #expect(divida?.delta == Decimal(string: "-10.00"))
    let total = report.totals.first(where: { $0.currency == "BRL" })
    #expect(total?.withinThreshold == true)
    #expect(total?.actual == Decimal(string: "800.00"))
    #expect(total?.reference == Decimal(string: "800.00"))
    #expect(total?.delta == Decimal(0))
}

@Test func separadorTabFunciona() throws {
    let report = try ClosingReference.compare(text: planilha(separador: "\t"),
                                              original: ledgerPadrao, fresh: ledgerPadrao)
    #expect(report.matches)
    #expect(report.rows.count == 2)
}

@Test func fimDeLinhaCRLFFunciona() throws {
    let report = try ClosingReference.compare(text: planilha(fimDeLinha: "\r\n"),
                                              original: ledgerPadrao, fresh: ledgerPadrao)
    #expect(report.matches)
    #expect(report.rows.count == 2)
}

@Test func ordemDaPlanilhaNaoImporta() throws {
    // Linhas fora da ordem do ledger; o report não assume posição.
    let invertida = planilhaTexto([linha("Dívida cartão", saldo: "-200,00"),
                                   linha("Conta caixa", saldo: "1000,00")])
    let report = try ClosingReference.compare(text: invertida, original: ledgerPadrao,
                                              fresh: ledgerPadrao)
    #expect(report.matches)
    #expect(report.rows.count == 2)
    let caixa = report.rows.first(where: { $0.name == "Conta caixa" })
    #expect(caixa?.delta == Decimal(0))
    let total = report.totals.first(where: { $0.currency == "BRL" })
    #expect(total?.delta == Decimal(0))
}

// MARK: - Falhas de formato

@Test func cabecalhoExatoExigido() {
    let corpo = "2026-06-30;Conta caixa;BRL;1000,00\n2026-06-30;Dívida cartão;BRL;-200,00\n"
    for cabecalho in ["Data;Conta;Moeda;Saldo", "data;conta;moeda", "data;conta;moeda;saldo;extra", ""] {
        falhaEsperado {
            try ClosingReference.compare(text: cabecalho + "\n" + corpo,
                                         original: ledgerPadrao, fresh: ledgerPadrao)
        }
    }
}

@Test func saldoForaDoFormatoRecusado() {
    // Ponto decimal, milhar, sem casas, três casas, sinal de mais e vazio.
    for saldo in ["1000.00", "1.000,00", "1000", "1000,000", "+1000,00", ""] {
        falhaEsperado {
            try ClosingReference.compare(text: planilha(saldo),
                                         original: ledgerPadrao, fresh: ledgerPadrao)
        }
    }
}

@Test func moedaInvalidaNaLinhaRecusada() {
    for moeda in ["EUR", "brl"] {
        falhaEsperado {
            try ClosingReference.compare(text: planilhaTexto([linha("Conta caixa", moeda, saldo: "1000,00"),
                                                              linha("Dívida cartão", saldo: "-200,00")]),
                                         original: ledgerPadrao, fresh: ledgerPadrao)
        }
    }
}

@Test func moedaDaLinhaDivergenteRecusada() {
    // Conta em BRL não pode vir em linha USD.
    falhaEsperado {
        try ClosingReference.compare(text: planilhaTexto([linha("Conta caixa", "USD", saldo: "1000,00"),
                                                          linha("Dívida cartão", saldo: "-200,00")]),
                                     original: ledgerPadrao, fresh: ledgerPadrao)
    }
}

@Test func nomeExatoExigido() {
    // Caixa, errada; caixa com espaço extra; dívida sem acento.
    for nome in ["Conta Errada", "Conta caixa ", "Dívida cartao"] {
        falhaEsperado {
            try ClosingReference.compare(text: planilhaTexto([linha(nome, saldo: "1000,00"),
                                                              linha("Dívida cartão", saldo: "-200,00")]),
                                         original: ledgerPadrao, fresh: ledgerPadrao)
        }
    }
}

@Test func dataDaLinhaForaDoAsOfRecusada() {
    // A data da linha precisa ser exatamente o asOf; 30 de fevereiro também
    // não é data civil, e as demais fogem do formato.
    for data in ["2026-02-30", "2026-13-01", "2026-6-30", "30-06-2026", "2026-05-31"] {
        falhaEsperado {
            try ClosingReference.compare(text: planilhaTexto([linha("Conta caixa", saldo: "1000,00", data: data),
                                                              linha("Dívida cartão", saldo: "-200,00")]),
                                         original: ledgerPadrao, fresh: ledgerPadrao)
        }
    }
}

// MARK: - Falhas de consistência entre os ledgers

@Test func trocaDeVersaoEntreLedgersRecusada() {
    let outraVersao = ledger([conta(id: "caixa", name: "Conta caixa", fechamento: "1000.00"),
                              conta(id: "divida", name: "Dívida cartão", kind: "LOAN", fechamento: "-200.00")],
                             versao: String(repeating: "d4", count: 32))
    falhaEsperado {
        try ClosingReference.compare(text: planilha(), original: ledgerPadrao, fresh: outraVersao)
    }
}

@Test func dataDivergenteEntreLedgersRecusada() {
    let outraData = ledger([conta(id: "caixa", name: "Conta caixa", fechamento: "1000.00"),
                            conta(id: "divida", name: "Dívida cartão", kind: "LOAN", fechamento: "-200.00")],
                           asOf: "2026-07-31")
    falhaEsperado {
        try ClosingReference.compare(text: planilha(), original: ledgerPadrao, fresh: outraData)
    }
}

@Test func estruturaDivergenteEntreLedgersRecusada() {
    // Nome diferente...
    let nomeTrocar = ledger([conta(id: "caixa", name: "Caixa revisado", fechamento: "1000.00"),
                             conta(id: "divida", name: "Dívida cartão", kind: "LOAN", fechamento: "-200.00")])
    falhaEsperado {
        try ClosingReference.compare(text: planilha(), original: ledgerPadrao, fresh: nomeTrocar)
    }
    // Tipo diferente...
    let tipoTrocar = ledger([conta(id: "caixa", name: "Conta caixa", fechamento: "1000.00"),
                             conta(id: "divida", name: "Dívida cartão", kind: "CHECKING", fechamento: "-200.00")])
    falhaEsperado {
        try ClosingReference.compare(text: planilha(), original: ledgerPadrao, fresh: tipoTrocar)
    }
    // Saldo de fechamento diferente entre os ledgers...
    let fechamentoTrocar = ledger([conta(id: "caixa", name: "Conta caixa", fechamento: "1050.00"),
                                   conta(id: "divida", name: "Dívida cartão", kind: "LOAN", fechamento: "-200.00")])
    falhaEsperado {
        try ClosingReference.compare(text: planilha(), original: ledgerPadrao, fresh: fechamentoTrocar)
    }
    // Saldo de abertura diferente no fresh; o difference nonzero cai na auditoria...
    let aberturaTrocar = ledger([conta(id: "caixa", name: "Conta caixa", fechamento: "1000.00",
                                       abertura: "900.00"),
                                 conta(id: "divida", name: "Dívida cartão", kind: "LOAN", fechamento: "-200.00")])
    falhaEsperado {
        try ClosingReference.compare(text: planilha(), original: ledgerPadrao, fresh: aberturaTrocar)
    }
    // Conta faltando em um dos lados...
    let semConta = ledger([conta(id: "caixa", name: "Conta caixa", fechamento: "1000.00")])
    falhaEsperado {
        try ClosingReference.compare(text: planilha(), original: ledgerPadrao, fresh: semConta)
    }
}

@Test func coberturaAusenteEmUmLadoRecusada() {
    let semCobertura = ledger([conta(id: "caixa", name: "Conta caixa", fechamento: "1000.00"),
                               conta(id: "divida", name: "Dívida cartão", kind: "LOAN", fechamento: "-200.00")],
                              coverage: false)
    let coberturaNula = ledger([conta(id: "caixa", name: "Conta caixa", fechamento: "1000.00"),
                                conta(id: "divida", name: "Dívida cartão", kind: "LOAN", fechamento: "-200.00")],
                               coverage: nil)
    falhaEsperado {
        try ClosingReference.compare(text: planilha(), original: ledgerPadrao, fresh: semCobertura)
    }
    falhaEsperado {
        try ClosingReference.compare(text: planilha(), original: ledgerPadrao, fresh: coberturaNula)
    }
    // "Nos dois": falta no original também cai.
    falhaEsperado {
        try ClosingReference.compare(text: planilha(), original: semCobertura, fresh: ledgerPadrao)
    }
}

@Test func nomesDuplicadosRecusados() {
    // Estrutura idêntica nos dois lados, mas dois nomes iguais no ledger.
    let duplicados = ledger([conta(id: "a1", name: "Conta igual", fechamento: "500.00"),
                             conta(id: "a2", name: "Conta igual", fechamento: "500.00")])
    falhaEsperado {
        try ClosingReference.compare(text: planilhaTexto([linha("Conta igual", saldo: "500,00"), linha("Conta igual", saldo: "500,00")]),
                                     original: duplicados, fresh: duplicados)
    }
}

@Test func referenciaSeparaDiferencasEntreMoedas() throws {
    let brl = conta(id: "r", name: "Reais", fechamento: "0")
    let usd = conta(id: "d", name: "Dólares", moeda: "USD", fechamento: "100")
    let source = WealthLedger(asOf: "2026-06-30", coverageReady: true, holdings: [],
        accounts: [brl, usd], totals: [totalContas([brl]), totalContas([usd], currency: "USD")],
        entries: [], issues: [], positions: [], availablePurchases: [], version: versaoPadrao)
    let text = planilhaTexto([linha("Dólares", "USD", saldo: "99,99"), linha("Reais", saldo: "0,01")])
    let report = try ClosingReference.compare(text: text, original: source, fresh: source)
    #expect(!report.matches)
    #expect(report.totals.count == 2)
    #expect(report.totals.first { $0.currency == "BRL" }?.delta == Decimal(string: "-0.01"))
    #expect(report.totals.first { $0.currency == "USD" }?.delta == Decimal(string: "0.01"))
    #expect(report.totals.first { $0.currency == "BRL" }?.withinThreshold == false)
    #expect(report.totals.first { $0.currency == "USD" }?.withinThreshold == true)
}

@Test func referenciaLimiteEstritoParaSaldoPositivoENegativo() {
    for referencia in [Decimal(100), Decimal(-100)] {
        for sentido in [Decimal(1), Decimal(-1)] {
            for centavos in [49, 50, 51] {
                let saldo = referencia + sentido * Decimal(centavos) / 100
                let total = ClosingReference.Total(currency: "BRL", actual: saldo, reference: referencia)
                #expect(total.withinThreshold == (centavos < 50))
            }
        }
    }
}

@Test func referenciaZeroExigeIgualdadeAoCentavo() {
    for centavos in [-1, 0, 1] {
        let total = ClosingReference.Total(currency: "USD", actual: Decimal(centavos) / 100, reference: 0)
        #expect(total.withinThreshold == (centavos == 0))
    }
}

@Test func referenciaSeisSemanasSinteticasMantemBloqueioAbaixoDoLimite() throws {
    // Planilha independente com saldo constante de R$ 200. Uma divergência de R$ 1 é exatamente 0,5%.
    let semanas = [
        ("2026-06-05", "200.00", true, true),
        ("2026-06-12", "200.01", true, false),
        ("2026-06-19", "199.01", true, false),
        ("2026-06-26", "201.00", false, false),
        ("2026-07-03", "198.99", false, false),
        ("2026-07-10", "200.00", true, true)
    ]
    for (data, saldo, dentroDoLimite, exato) in semanas {
        let fonte = ledger([conta(id: "r", name: "Reais", fechamento: saldo)], asOf: data)
        let texto = planilhaTexto([linha("Reais", saldo: "200,00", data: data)])
        let report = try ClosingReference.compare(text: texto, original: fonte, fresh: fonte)
        let total = try #require(report.totals.first)
        #expect(total.withinThreshold == dentroDoLimite, "Semana de \(data)")
        #expect(report.matches == exato, "Semana de \(data)")
    }
}

@Test func referenciaRecusaRepeticaoOmissaoEExcesso() {
    let cash = linha("Conta caixa", saldo: "1000,00")
    for text in [planilhaTexto([cash, cash]), planilhaTexto([cash]), planilha() + "\n",
                 String(repeating: "a", count: 262_145)] {
        falhaEsperado {
            try ClosingReference.compare(text: text, original: ledgerPadrao, fresh: ledgerPadrao)
        }
    }
}
