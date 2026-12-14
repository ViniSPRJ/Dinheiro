import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: GoalSchedule.dates monta o calendário mensal de uma meta entre
// asOf e deadline, ambos datas civis ISO yyyy-MM-dd estritas. Saem as datas
// futuras estritamente maiores que asOf até o deadline inclusive, no dia
// pedido (1...31, ajustado ao fim de cada mês sem deriva), menos as parcelas
// já pagas. Prazo vencido ou igual dá lista vazia; entrada inválida —
// inclusive parcelas com data inválida — dá nil; mais de 600 meses entre
// anos/meses também dá nil.

// MARK: - Calendário mensal

@Test func calendarioMensalEstritamenteFuturo() throws {
    // O dia 15 de junho não é futuro para asOf 30/06; 15/09 passa do deadline.
    let dentro = try #require(GoalSchedule.dates(asOf: "2026-06-30", deadline: "2026-09-30",
                                                 day: 15, paid: []))
    #expect(dentro == ["2026-07-15", "2026-08-15", "2026-09-15"])
    let ate10 = try #require(GoalSchedule.dates(asOf: "2026-06-30", deadline: "2026-09-10",
                                                day: 15, paid: []))
    #expect(ate10 == ["2026-07-15", "2026-08-15"])
}

@Test func dia31AjustaAoFimDeCadaMesSemDeriva() throws {
    // Cada mês é calculado isoladamente: depois de 28/02 não se continua em 28.
    let resultado = try #require(GoalSchedule.dates(asOf: "2026-01-15", deadline: "2026-12-31",
                                                    day: 31, paid: []))
    #expect(resultado == ["2026-01-31", "2026-02-28", "2026-03-31", "2026-04-30",
                          "2026-05-31", "2026-06-30", "2026-07-31", "2026-08-31",
                          "2026-09-30", "2026-10-31", "2026-11-30", "2026-12-31"])
}

// MARK: - Ano bissexto e século

@Test func anoBissextoTemFevereiroCheio() throws {
    let bissexto = try #require(GoalSchedule.dates(asOf: "2028-01-15", deadline: "2028-03-15",
                                                   day: 29, paid: []))
    #expect(bissexto == ["2028-01-29", "2028-02-29"])
    let comum = try #require(GoalSchedule.dates(asOf: "2027-01-15", deadline: "2027-03-15",
                                                day: 29, paid: []))
    #expect(comum == ["2027-01-29", "2027-02-28"])
    // Dia 31 em fevereiro bissexto cai em 29/02; 31/01 não é futuro para o próprio asOf.
    let trintaEum = try #require(GoalSchedule.dates(asOf: "2028-01-31", deadline: "2028-04-30",
                                                    day: 31, paid: []))
    #expect(trintaEum == ["2028-02-29", "2028-03-31", "2028-04-30"])
}

@Test func seculoRespeitaRegraDosQuatrocentos() throws {
    let dupto = try #require(GoalSchedule.dates(asOf: "2000-01-15", deadline: "2000-03-15",
                                                day: 29, paid: []))
    #expect(dupto == ["2000-01-29", "2000-02-29"])
    let milNove = try #require(GoalSchedule.dates(asOf: "1900-01-15", deadline: "1900-03-15",
                                                  day: 29, paid: []))
    #expect(milNove == ["1900-01-29", "1900-02-28"])
}

// MARK: - Virada de ano

@Test func viradaDeAnoMantemSequencia() throws {
    let dia31 = try #require(GoalSchedule.dates(asOf: "2026-11-15", deadline: "2027-02-15",
                                                day: 31, paid: []))
    #expect(dia31 == ["2026-11-30", "2026-12-31", "2027-01-31"])
    // Dia 1 de dezembro já passou quando asOf é 15/12; o ano vira sem custo.
    let dia1 = try #require(GoalSchedule.dates(asOf: "2026-12-15", deadline: "2027-02-15",
                                               day: 1, paid: []))
    #expect(dia1 == ["2027-01-01", "2027-02-01"])
}

// MARK: - Parcelas pagas

@Test func parcelasPagadasSaiemDoCalendario() throws {
    // 20/12/2025 e 20/01/2027 são válidas mas ficam fora da janela: não afetam nada.
    let pagas = ["2026-02-20", "2026-04-20", "2025-12-20", "2027-01-20"]
    let resultado = try #require(GoalSchedule.dates(asOf: "2026-01-15", deadline: "2026-05-15",
                                                    day: 20, paid: Set(pagas)))
    #expect(resultado == ["2026-01-20", "2026-03-20"])
    // Tudo pago é lista vazia, não nil.
    let todas = try #require(GoalSchedule.dates(asOf: "2026-01-15", deadline: "2026-05-15",
                                                day: 20,
                                                paid: ["2026-01-20", "2026-02-20",
                                                       "2026-03-20", "2026-04-20"]))
    #expect(todas.isEmpty)
}

// MARK: - Prazo vencido ou igual

@Test func prazoVencidoOuIgualDaListaVazia() throws {
    let mesmoDia = try #require(GoalSchedule.dates(asOf: "2026-06-30", deadline: "2026-06-30",
                                                   day: 15, paid: []))
    #expect(mesmoDia.isEmpty)
    let vencido = try #require(GoalSchedule.dates(asOf: "2026-06-30", deadline: "2026-05-31",
                                                  day: 15, paid: []))
    #expect(vencido.isEmpty)
}

// MARK: - Entradas inválidas

@Test func entradaInvalidaDevolveNil() {
    for day in [0, 32, -5] {
        #expect(GoalSchedule.dates(asOf: "2026-06-30", deadline: "2026-09-30",
                                   day: day, paid: []) == nil)
    }
    for invalida in ["15/01/2026", "2026-1-5", "20260115", "", "2026-02-30", "2026-02-29",
                     "2027-02-29", "2026-13-01", "2026-01-15T00:00:00.000Z"] {
        #expect(GoalSchedule.dates(asOf: invalida, deadline: "2026-09-30",
                                   day: 15, paid: []) == nil)
        #expect(GoalSchedule.dates(asOf: "2026-06-30", deadline: invalida,
                                   day: 15, paid: []) == nil)
    }
    for paga in [["2026-02-30"], ["abc"], ["15/01/2026"], ["2026-1-5"], [""]] {
        #expect(GoalSchedule.dates(asOf: "2026-06-30", deadline: "2026-09-30",
                                   day: 15, paid: Set(paga)) == nil)
    }
}

// MARK: - Limite de 600 meses

@Test func limiteDeSeiscentosMeses() throws {
    // 01/2026 até 01/2076 são exatamente 600 meses: primeiro dia 31/01/2026,
    // último 31/12/2075 (31/01/2076 passa do deadline).
    let exato = try #require(GoalSchedule.dates(asOf: "2026-01-15", deadline: "2076-01-15",
                                                day: 31, paid: []))
    #expect(exato.count == 600)
    #expect(exato.first == "2026-01-31")
    #expect(exato.last == "2075-12-31")
    // O limite é entre anos/meses, não depende dos dias.
    #expect(GoalSchedule.dates(asOf: "2026-01-31", deadline: "2076-01-30",
                               day: 31, paid: []) != nil)
    #expect(GoalSchedule.dates(asOf: "2026-01-15", deadline: "2076-02-15",
                               day: 31, paid: []) == nil)
}
