import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Exemplo exato de docs/apple/registros/importacao.md (5 linhas), separador
// ponto e vírgula e decimal com vírgula. Contas sintéticas A (BRL) e C (USD).
private let exemplo = """
origem;conta;data;descricao;moeda;valor
a1;A;2026-12-10;Reembolso;BRL;20,00
a2;C;2026-12-10;Livro;USD;-12,50
a1;A;2026-12-10;Reembolso;BRL;20,00
a3;A;2026-02-29;Data invalida;BRL;-5,00
a4;C;2026-12-10;Moeda divergente;BRL;1,00
"""
private let contas = ["A": "BRL", "C": "USD"]

@Test func exemploImportacaoAceitaRejeitaEDuplica() throws {
    let report = try StatementCSV.preview(exemplo, accounts: contas)
    // 5 linhas = 2 aceitas + 2 rejeitadas + 1 repetida, na ordem de entrada.
    #expect(report.rows.map(\.status) == [.accepted, .accepted, .duplicate, .rejected, .rejected])
    #expect(report.credits == ["BRL": Decimal(string: "20.00")!])
    #expect(report.debits == ["USD": Decimal(string: "12.50")!])
}
@Test func mesmoIdComDadosDiferentesDeixaAmbasEmConflito() throws {
    let texto = """
    origem;conta;data;descricao;moeda;valor
    x1;A;2026-12-10;Reembolso;BRL;20,00
    x1;A;2026-12-10;Reembolso;BRL;25,00
    """
    let report = try StatementCSV.preview(texto, accounts: contas)
    #expect(report.rows.map(\.status) == [.conflict, .conflict])
    #expect(report.credits.isEmpty && report.debits.isEmpty)
}
@Test func semIdDuasLinhasIdenticasFicamEmRevisao() throws {
    let texto = """
    origem;conta;data;descricao;moeda;valor
    ;A;2026-12-10;Pagamento;BRL;-30,00
    ;A;2026-12-10;Pagamento;BRL;-30,00
    """
    let report = try StatementCSV.preview(texto, accounts: contas)
    #expect(report.rows.map(\.status) == [.review, .review])
    #expect(report.credits.isEmpty && report.debits.isEmpty)
}
@Test func valorZeroFicaRejeitado() throws {
    let texto = """
    origem;conta;data;descricao;moeda;valor
    z1;A;2026-12-10;Zero;BRL;0,00
    """
    let report = try StatementCSV.preview(texto, accounts: contas)
    #expect(report.rows.map(\.status) == [.rejected])
    #expect(report.credits.isEmpty && report.debits.isEmpty)
}
@Test func moedaErradaELinhasInvalidasFicamRejeitadas() throws {
    let texto = """
    origem;conta;data;descricao;moeda;valor
    m1;C;2026-12-10;Moeda nao suportada;EUR;5,00
    m2;A;2026-12-10;Valor ilegivel;BRL;abc
    m3;A;2026-13-01;Mes invalido;BRL;-1,00
    """
    let report = try StatementCSV.preview(texto, accounts: contas)
    #expect(report.rows.map(\.status) == [.rejected, .rejected, .rejected])
    #expect(report.credits.isEmpty && report.debits.isEmpty)
}
@Test func cabecalhoErradoLanca() {
    let texto = """
    from;conta;data;descricao;moeda;valor
    c1;A;2026-12-10;Reembolso;BRL;20,00
    """
    #expect(throws: Error.self) {
        try StatementCSV.preview(texto, accounts: contas)
    }
}
@Test func csvConfereAnteriorSemMemorizarCancelamento() throws {
    let previous = "origem;conta;data;descricao;moeda;valor\na1;A;2026-12-10;Reembolso;BRL;20,00"
    let result = try StatementCSV.preview(exemplo, accounts: contas, existing: previous)
    #expect(result.rows.first?.status == .duplicate)
    #expect(result.credits.isEmpty)
    #expect(try StatementCSV.preview(exemplo, accounts: contas).rows.first?.status == .accepted)
}

@Test func csvTrataSeparadoresEIdentificadores() throws {
    let text = """
    origem;conta;data;descricao;moeda;valor
    aa;A;2024-02-29;Teste;BRL;20,00
    aa;C;2024-02-29;Teste;USD;20,00
    ;C;2024-02-29;=1+1;USD;20,00
    ;C;2024-02-29;Teste;USD;2.000
    """
    let result = try StatementCSV.preview("\u{FEFF}" + text.replacing("\n", with: "\r\n"), accounts: contas)
    #expect(result.rows.map(\.status) == [.accepted, .accepted, .rejected, .rejected])
    #expect(result.credits == ["BRL": 20, "USD": 20])
    #expect(throws: StatementCSV.Problem.self) { try StatementCSV.preview(text + "\"", accounts: contas) }
    #expect(throws: StatementCSV.Problem.self) { try StatementCSV.preview(String(repeating: "a", count: 262145), accounts: contas) }
}

@Test func csvIdentificadorConfirmadoPrecedeCoincidenciaProvavel() throws {
    let header = "origem;conta;data;descricao;moeda;valor\n"
    let original = "a1;A;2026-12-10;Reembolso;BRL;20,00"
    let unidentified = ";A;2026-12-10;reembolso;BRL;20,00"
    let csv = header + [original, original, unidentified].joined(separator: "\n")
    let result = try StatementCSV.preview(csv, accounts: contas)
    #expect(result.rows.map(\.status) == [.accepted, .duplicate, .review])
    #expect(result.credits == ["BRL": 20])
    let prior = try StatementCSV.preview(csv, accounts: contas, existing: header + original)
    #expect(prior.rows.map(\.status) == [.duplicate, .duplicate, .review])
    #expect(prior.credits.isEmpty)
    let uncertain = try StatementCSV.preview(header + original, accounts: contas, existing: header + unidentified)
    #expect(uncertain.rows.first?.status == .review)
    #expect(uncertain.credits.isEmpty)
}
