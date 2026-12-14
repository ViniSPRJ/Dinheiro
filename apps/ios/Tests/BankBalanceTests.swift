import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Dados sintéticos. Contas A e B em BRL, C em USD.
private let contas = ["A": "BRL", "B": "BRL", "C": "USD"]
private let cabecalho = "origem;conta;data;descricao;moeda;valor"

private func d(_ texto: String) -> Decimal {
    Decimal(string: texto)!
}

private func relatorio(_ linhas: [String], mapa: [String: String] = contas) throws -> StatementCSV.Report {
    try StatementCSV.preview(([cabecalho] + linhas).joined(separator: "\n"), accounts: mapa)
}

@Test func confereSaldoBRLSemDiferenca() throws {
    let r = try relatorio([
        "a1;A;2026-12-10;Salario;BRL;200,00",
        "a2;A;2026-12-11;Mercado;BRL;-120,00"
    ])
    let confere = BankBalance.check(opening: "1000,00", closing: "1080,00", report: r, currency: "BRL")
    #expect(confere == BankBalance(expected: d("1080.00"), difference: d("0.00")))
}

@Test func calculaDiferencaNegativaQuandoFechamentoFicaAbaixo() throws {
    let r = try relatorio([
        "a1;A;2026-12-10;Salario;BRL;200,00",
        "a2;A;2026-12-11;Mercado;BRL;-120,00"
    ])
    let confere = BankBalance.check(opening: "1000,00", closing: "1050,00", report: r, currency: "BRL")
    #expect(confere == BankBalance(expected: d("1080.00"), difference: d("-30.00")))
}

@Test func aceitaSaldoInicialNegativo() throws {
    let r = try relatorio(["a1;A;2026-12-10;Salario;BRL;100,00"])
    let confere = BankBalance.check(opening: "-50,00", closing: "50,00", report: r, currency: "BRL")
    #expect(confere == BankBalance(expected: d("50.00"), difference: d("0.00")))
}

@Test func confereSaldoUSD() throws {
    let r = try relatorio(["a3;C;2026-12-10;Livro;USD;-12,50"])
    let confere = BankBalance.check(opening: "10,00", closing: "-2,50", report: r, currency: "USD")
    #expect(confere == BankBalance(expected: d("-2.50"), difference: d("0.00")))
}

@Test func aceitaDozeDigitosInteiros() throws {
    let r = try relatorio(["a1;A;2026-12-10;Salario;BRL;1,00"])
    let confere = BankBalance.check(opening: "999999999998,99", closing: "999999999999,99", report: r, currency: "BRL")
    #expect(confere == BankBalance(expected: d("999999999999.99"), difference: d("0.00")))
}

@Test func recusaMoedaDiferenteDoRelatorio() throws {
    let r = try relatorio(["a1;A;2026-12-10;Salario;BRL;200,00"])
    #expect(BankBalance.check(opening: "0,00", closing: "200,00", report: r, currency: "USD") == nil)
    #expect(BankBalance.check(opening: "0,00", closing: "200,00", report: r, currency: "EUR") == nil)
}

@Test func recusaRelatorioVazio() {
    let vazio = StatementCSV.Report(rows: [], credits: [:], debits: [:])
    #expect(BankBalance.check(opening: "0,00", closing: "0,00", report: vazio, currency: "BRL") == nil)
}

@Test func recusaLinhaRejeitada() throws {
    let r = try relatorio([
        "a1;A;2026-12-10;Salario;BRL;200,00",
        "a2;A;2026-12-11;Mercado;BRL;10,5"
    ])
    #expect(r.rows.contains { $0.status == .rejected })
    #expect(BankBalance.check(opening: "0,00", closing: "200,00", report: r, currency: "BRL") == nil)
}

@Test func recusaLinhaRepetida() throws {
    let r = try relatorio([
        "a1;A;2026-12-10;Mercado;BRL;-10,00",
        "a1;A;2026-12-10;Mercado;BRL;-10,00"
    ])
    #expect(r.rows.contains { $0.status == .duplicate })
    #expect(BankBalance.check(opening: "0,00", closing: "-10,00", report: r, currency: "BRL") == nil)
}

@Test func recusaConflito() throws {
    let r = try relatorio([
        "a1;A;2026-12-10;Mercado;BRL;-10,00",
        "a1;A;2026-12-10;Mercado;BRL;-11,00"
    ])
    #expect(r.rows.contains { $0.status == .conflict })
    #expect(BankBalance.check(opening: "0,00", closing: "-10,00", report: r, currency: "BRL") == nil)
}

@Test func recusaPendenciaSemIdentificador() throws {
    let r = try relatorio([
        ";A;2026-12-10;Mercado;BRL;-10,00",
        ";A;2026-12-10;Mercado;BRL;-10,00"
    ])
    #expect(r.rows.contains { $0.status == .review })
    #expect(BankBalance.check(opening: "0,00", closing: "-10,00", report: r, currency: "BRL") == nil)
}

@Test func recusaRelatorioComDuasContasNaMesmaMoeda() throws {
    let r = try relatorio([
        "a1;A;2026-12-10;Salario;BRL;200,00",
        "a2;B;2026-12-10;Salario;BRL;50,00"
    ])
    #expect(r.rows.allSatisfy { $0.status == .accepted })
    #expect(BankBalance.check(opening: "0,00", closing: "250,00", report: r, currency: "BRL") == nil)
}

@Test func recusaRelatorioComOutraMoedaMisturada() throws {
    let r = try relatorio([
        "a1;A;2026-12-10;Salario;BRL;200,00",
        "a3;C;2026-12-10;Livro;USD;-12,50"
    ])
    #expect(BankBalance.check(opening: "0,00", closing: "187,50", report: r, currency: "BRL") == nil)
}

@Test(arguments: ["1.000,00", "1000", "1000,0", "1000,000", "+10,00", "1234567890123,00", "10,5", "", "R$ 10,00"])
func recusaSaldoForaDoFormato(texto: String) throws {
    let r = try relatorio(["a1;A;2026-12-10;Salario;BRL;200,00"])
    #expect(BankBalance.check(opening: texto, closing: "0,00", report: r, currency: "BRL") == nil)
    #expect(BankBalance.check(opening: "0,00", closing: texto, report: r, currency: "BRL") == nil)
}
