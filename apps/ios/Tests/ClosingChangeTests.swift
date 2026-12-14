import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: ClosingChange.compare reproduz a decomposição de
// docs/apple/registros/fechamentos.md (PRD 2.0 §2.2), igual a wealthFX.explainFX:
// before/after são os totais consolidados na moeda pedida, com duas casas;
// balance é (S1 - S0) avaliado pela taxa final; fx é a posição nativa inicial
// revalorizada entre as duas taxas; adjustment é o resíduo de centavos que faz
// balance + fx + adjustment reproduzir a variação exibida. Suspendem o
// consolidado — compare devolve nil — taxa ausente ou não positiva, início não
// estritamente anterior ao fim, data fora do limite civil de 01/07/1994 ou fora
// do calendário, e moeda fora de BRL/USD.

/// Ponto de fechamento com valores textuais, como chegam do servidor.
private func ponto(_ date: String, brl: String, usd: String, rate: String?) -> ClosingPoint {
    ClosingPoint(
        date: date,
        brl: Decimal(string: brl)!,
        usd: Decimal(string: usd)!,
        rate: rate.map { Decimal(string: $0)! }
    )
}

// Exemplo sintético do doc: nativo 800,00/100,00 a 5,00 vira 900,00/100,00 a 5,20.
private let anterior = ponto("2026-06-30", brl: "800.00", usd: "100.00", rate: "5.00")
private let posterior = ponto("2026-07-31", brl: "900.00", usd: "100.00", rate: "5.20")

// MARK: - Exemplo sintético (PRD 2.0, seção 2.2)

@Test func exemploSinteticoEmBRL() throws {
    let mudanca = try #require(ClosingChange.compare(anterior, posterior, currency: "BRL"))
    // Tabela do doc: 1300,00 -> 1420,00; os R$ 120,00 incluem R$ 100,00 de saldo
    // e R$ 20,00 de câmbio, sem resíduo.
    #expect(mudanca.before == Decimal(string: "1300.00"))
    #expect(mudanca.after == Decimal(string: "1420.00"))
    #expect(mudanca.change == Decimal(string: "120.00"))
    #expect(mudanca.balance == Decimal(string: "100.00"))
    #expect(mudanca.fx == Decimal(string: "20.00"))
    #expect(mudanca.adjustment == Decimal(string: "0.00"))
}

@Test func exemploSinteticoEmUSD() throws {
    let mudanca = try #require(ClosingChange.compare(anterior, posterior, currency: "USD"))
    // Tabela do doc: 260,00 -> 273,08; os US$ 13,08 incluem US$ 19,23 de saldo
    // e −US$ 6,15 de câmbio, sem resíduo.
    #expect(mudanca.before == Decimal(string: "260.00"))
    #expect(mudanca.after == Decimal(string: "273.08"))
    #expect(mudanca.change == Decimal(string: "13.08"))
    #expect(mudanca.balance == Decimal(string: "19.23"))
    #expect(mudanca.fx == Decimal(string: "-6.15"))
    #expect(mudanca.adjustment == Decimal(string: "0.00"))
}

// MARK: - Negativos do doc

@Test func taxaAusenteSuspendeConsolidado() throws {
    // "Taxa ausente, inválida ou de outro dia suspende o consolidado."
    #expect(ClosingChange.compare(
        ponto("2026-06-30", brl: "800.00", usd: "100.00", rate: nil),
        posterior, currency: "BRL") == nil)
    #expect(ClosingChange.compare(
        anterior,
        ponto("2026-07-31", brl: "900.00", usd: "100.00", rate: nil),
        currency: "BRL") == nil)
}

@Test func taxaInvalidaSuspendeConsolidado() throws {
    // PTAX é BRL por USD estritamente positiva.
    #expect(ClosingChange.compare(
        ponto("2026-06-30", brl: "800.00", usd: "100.00", rate: "0"),
        posterior, currency: "BRL") == nil)
    #expect(ClosingChange.compare(
        anterior,
        ponto("2026-07-31", brl: "900.00", usd: "100.00", rate: "-1.00"),
        currency: "USD") == nil)
}

@Test func inicioNaoAntesDoFimNaoCompara() throws {
    // "Exigir início anterior ao fim": mesma data ou ordem invertida suspendem.
    #expect(ClosingChange.compare(
        anterior,
        ponto("2026-06-30", brl: "900.00", usd: "100.00", rate: "5.20"),
        currency: "BRL") == nil)
    #expect(ClosingChange.compare(posterior, anterior, currency: "BRL") == nil)
}

@Test func datasCivisInvalidasNaoComparam() throws {
    // "Os fechamentos seguem datas civis ISO a partir de 01/07/1994": antes do
    // limite e data inexistente no calendário não comparam.
    #expect(ClosingChange.compare(
        ponto("1994-06-30", brl: "800.00", usd: "100.00", rate: "5.00"),
        ponto("2026-07-31", brl: "900.00", usd: "100.00", rate: "5.20"),
        currency: "BRL") == nil)
    #expect(ClosingChange.compare(
        ponto("2026-02-29", brl: "800.00", usd: "100.00", rate: "5.00"),
        posterior, currency: "BRL") == nil)
}

@Test func moedaForaDeBRLEUSDNaoCompara() throws {
    // As saídas do doc são apenas em BRL e USD.
    #expect(ClosingChange.compare(anterior, posterior, currency: "EUR") == nil)
}
