import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: OverviewTrend.series(_ points: [CashFlowDTO.Point], months: Int) ->
// [OverviewTrend.Sample]?; Sample tem month: String e balance: Decimal
// (income - expenses). Aceita months 3 ou 6; exige entrada ordenada estrita,
// com meses ISO únicos e válidos, até 6 pontos. Devolve o sufixo limitado aos
// últimos months meses civis, incluindo o último mês, sem preencher lacunas.
// Entrada vazia devolve [].

/// Ponto de fluxo com renda e gastos textuais; padrão dá saldo 600.
private func ponto(_ mes: String, renda: String = "1000", gastos: String = "400") -> CashFlowDTO.Point {
    CashFlowDTO.Point(month: mes,
                      income: Money(Decimal(string: renda)!),
                      expenses: Money(Decimal(string: gastos)!))
}

/// Meses a partir de um início, somando offset em meses civis.
private func mesDe(_ ano: Int, _ mes: Int, plus offset: Int) -> String {
    let total = (ano * 12 + (mes - 1)) + offset
    return String(format: "%04d-%02d", total / 12, total % 12 + 1)
}

// MARK: - Janelas

@Test func viradaDeAnoNaJanelaDeTres() throws {
    // Janela de 3 meses a partir de 2026-02 começa em 2025-12, cruzando o ano.
    let pontos = [ponto("2025-11", renda: "1500", gastos: "1000"),
                  ponto("2025-12", renda: "2000", gastos: "1500"),
                  ponto("2026-01", renda: "1800", gastos: "1200"),
                  ponto("2026-02", renda: "2200", gastos: "1700")]
    let amostras = try #require(OverviewTrend.series(pontos, months: 3))
    #expect(amostras.map(\.month) == ["2025-12", "2026-01", "2026-02"])
    #expect(amostras.map(\.balance) == [Decimal(500), Decimal(600), Decimal(500)])
}

@Test func janelaDeSeisMesesRetornaTudo() throws {
    let pontos = (0...5).map { offset -> CashFlowDTO.Point in
        ponto(mesDe(2025, 8, plus: offset))
    }
    let amostras = try #require(OverviewTrend.series(pontos, months: 6))
    #expect(amostras.map(\.month) == ["2025-08", "2025-09", "2025-10",
                                      "2025-11", "2025-12", "2026-01"])
    #expect(amostras.map(\.balance) == Array(repeating: Decimal(600), count: 6))
}

@Test func sufixoLimitadoAosUltimosMeses() throws {
    // Seis pontos até 2025-12; a janela de 3 começa em 2025-10.
    let pontos = (0...5).map { offset -> CashFlowDTO.Point in
        ponto(mesDe(2025, 7, plus: offset))
    }
    let amostras = try #require(OverviewTrend.series(pontos, months: 3))
    #expect(amostras.map(\.month) == ["2025-10", "2025-11", "2025-12"])
}

@Test func lacunasNaoSaoPreenchidas() throws {
    // 2025-12 não existe na entrada; a série sai com os dois pontos, sem fill.
    let pontos = [ponto("2025-11", renda: "900", gastos: "400"),
                  ponto("2026-01", renda: "700", gastos: "300")]
    let amostras = try #require(OverviewTrend.series(pontos, months: 3))
    #expect(amostras.map(\.month) == ["2025-11", "2026-01"])
    #expect(amostras.map(\.balance) == [Decimal(500), Decimal(400)])
}

// MARK: - Saldos

@Test func saldoZeroQuandoRendaIgualGastos() throws {
    let amostras = try #require(OverviewTrend.series([ponto("2026-01", renda: "500", gastos: "500")],
                                                     months: 3))
    #expect(amostras.map(\.month) == ["2026-01"])
    #expect(amostras.map(\.balance) == [Decimal(0)])
}

@Test func saldoNegativoQuandoGastosSuperamRenda() throws {
    let amostras = try #require(OverviewTrend.series([ponto("2026-01", renda: "200", gastos: "350")],
                                                     months: 3))
    #expect(amostras.map(\.month) == ["2026-01"])
    #expect(amostras.map(\.balance) == [Decimal(-150)])
}

// MARK: - Vazio

@Test func entradaVaziaDevolveListaVazia() {
    for meses in [3, 6] {
        let serie = OverviewTrend.series([], months: meses)
        #expect(serie != nil)
        #expect(serie?.count == 0)
    }
}

// MARK: - Inválidos

@Test func apenasTresOuSeisMeses() {
    let pontos = [ponto("2025-12"), ponto("2026-01")]
    for meses in [0, 2, 4, 7, -1] {
        #expect(OverviewTrend.series(pontos, months: meses) == nil)
    }
}

@Test func ordenacaoEstritaExigida() {
    // Fora de ordem...
    #expect(OverviewTrend.series([ponto("2026-01"), ponto("2025-12")], months: 3) == nil)
    // ...e mês repetido não é ordem estrita.
    #expect(OverviewTrend.series([ponto("2025-12"), ponto("2025-12")], months: 3) == nil)
}

@Test func mesForaDoFormatoRecusado() {
    for mes in ["2026-13", "2026-1", "26-01", "2026-00", "0000-01", "abc", "", "2026-02-30"] {
        #expect(OverviewTrend.series([ponto(mes)], months: 3) == nil)
    }
}

@Test func maisDeSeisPontosRecusado() {
    let pontos = (0...6).map { offset -> CashFlowDTO.Point in
        ponto(mesDe(2025, 7, plus: offset))
    }
    #expect(OverviewTrend.series(pontos, months: 6) == nil)
}
