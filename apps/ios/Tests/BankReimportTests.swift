import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Reimportação da mesma origem confirmada: registros conhecidos viram
// .duplicate, o novo vira .accepted, IDs conflitantes ficam fora das
// adições e o saldo do extrato é independente da revisão.
private let contas = ["A": "BRL", "C": "USD"]
private let referencia = """
origem;conta;data;descricao;moeda;valor
x1;A;2026-12-01;Reembolso;BRL;20,00
x2;A;2026-12-02;Livro;BRL;-12,50
"""
private let novo = """
origem;conta;data;descricao;moeda;valor
x1;A;2026-12-01;Reembolso;BRL;20,00
x2;A;2026-12-02;Livro;BRL;-12,50
x3;A;2026-12-03;Pao;BRL;-5,00
"""

@Test func doisDuplicateEUmAcceptedComDiferencaZero() throws {
    let review = try BankReview(novo, accounts: contas, reference: referencia, sameSourceConfirmed: true)
    #expect(review.additions.rows.map(\.status) == [.duplicate, .duplicate, .accepted])
    // Só a linha nova entra nas adições.
    #expect(review.additions.credits.isEmpty)
    #expect(review.additions.debits == ["BRL": 5])
    // Saldo do extrato: todos os movimentos, independentes da revisão.
    #expect(review.currency == "BRL")
    let saldo = review.balance(opening: "100,00", closing: "102,50")
    #expect(saldo?.difference == 0)
    #expect(saldo?.expected == Decimal(string: "102.50")!)
}

@Test func idConflitanteForaDasAdicoesESaldoIndependente() throws {
    let divergente = """
    origem;conta;data;descricao;moeda;valor
    x1;A;2026-12-01;Reembolso;BRL;25,00
    x3;A;2026-12-03;Pao;BRL;-5,00
    """
    let review = try BankReview(divergente, accounts: contas, reference: referencia, sameSourceConfirmed: true)
    #expect(review.additions.rows.map(\.status) == [.conflict, .accepted])
    // O ID em conflito não entra nas adições; só a linha nova.
    #expect(review.additions.credits.isEmpty)
    #expect(review.additions.debits == ["BRL": Decimal(string: "5.00")!])
    // O saldo do extrato continua contando tudo (25 − 5 = 20).
    let saldo = review.balance(opening: "100,00", closing: "120,00")
    #expect(saldo?.difference == 0)
}

@Test func semConfirmacaoDeMesmaOrigemLanca() {
    #expect(throws: Error.self) {
        try BankReview(novo, accounts: contas, reference: referencia)
    }
}

@Test func leituraUSDAmericanaNaReimportacao() throws {
    // Planilha americana (decimalComma false) -> CSV do dialeto padrão.
    var mapping = BankMapping()
    mapping.date = 0; mapping.description = 1; mapping.amount = 2
    mapping.account = "C"; mapping.decimalComma = false; mapping.dayFirst = false
    let csv = try mapping.convert("Data;Descricao;Valor\n2026-12-01;Reembolso;1,234.56")
    #expect(csv == "origem;conta;data;descricao;moeda;valor\n;C;2026-12-01;Reembolso;USD;1234,56")

    let review = try BankReview(csv, accounts: contas)
    #expect(review.currency == "USD")
    #expect(review.statement.rows.map(\.status) == [.accepted])
    #expect(review.statement.credits == ["USD": Decimal(string: "1234.56")!])
    let saldo = review.balance(opening: "0,00", closing: "1234,56")
    #expect(saldo?.difference == 0)
}
