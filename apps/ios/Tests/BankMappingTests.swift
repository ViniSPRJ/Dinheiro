import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: BankMapping converte texto bruto delimitado por ponto e vírgula
// (sem aspas, 3 a 12 colunas, primeira linha = cabeçalho) em CSV do dialeto
// StatementCSV. Sem aspas: texto sintético simples.

private func setup(date: Int, description: Int, amount: Int,
                   account: String, decimalComma: Bool, dayFirst: Bool,
                   id: Int = -1) -> BankMapping {
    var mapping = BankMapping()
    mapping.date = date
    mapping.description = description
    mapping.amount = amount
    mapping.id = id
    mapping.account = account
    mapping.decimalComma = decimalComma
    mapping.dayFirst = dayFirst
    return mapping
}

@Test func converteContaAComVirgulaEDiaPrimeiro() throws {
    let mapping = setup(date: 0, description: 1, amount: 2, account: "A", decimalComma: true, dayFirst: true, id: 3)
    let csv = try mapping.convert("Data;Descricao;Valor;ID\n01/12/2026;Reembolso;35,50;x1")
    #expect(csv == "origem;conta;data;descricao;moeda;valor\nx1;A;2026-12-01;Reembolso;BRL;35,50")
}

@Test func converteContaCComPontoEAnoPrimeiro() throws {
    let mapping = setup(date: 0, description: 1, amount: 2, account: "C", decimalComma: false, dayFirst: false)
    let csv = try mapping.convert("Data;Descricao;Valor\n2026-12-01;Livro;-12.50")
    #expect(csv == "origem;conta;data;descricao;moeda;valor\n;C;2026-12-01;Livro;USD;-12,50")
}

@Test func idAusenteDeixaOrigemVazia() throws {
    let mapping = setup(date: 0, description: 1, amount: 2, account: "A", decimalComma: true, dayFirst: true, id: -1)
    let csv = try mapping.convert("Data;Descricao;Valor\n01/12/2026;Pagamento;-30,00")
    #expect(csv == "origem;conta;data;descricao;moeda;valor\n;A;2026-12-01;Pagamento;BRL;-30,00")
}

@Test func colunasEmOrdemDiferenteComIndiceID() throws {
    let mapping = setup(date: 2, description: 0, amount: 1, account: "A", decimalComma: true, dayFirst: true, id: 3)
    let csv = try mapping.convert("Desc;Valor;Data;ID\nReembolso;35,50;01/12/2026;x1")
    #expect(csv == "origem;conta;data;descricao;moeda;valor\nx1;A;2026-12-01;Reembolso;BRL;35,50")
}

@Test func indiceNaoEscolhidoLanca() {
    // -1 em date, description ou amount significa coluna não escolhida.
    #expect(throws: Error.self) { try setup(date: -1, description: 1, amount: 2, account: "A", decimalComma: true, dayFirst: true).convert("a;b;c\n1;2;3") }
    #expect(throws: Error.self) { try setup(date: 0, description: -1, amount: 2, account: "A", decimalComma: true, dayFirst: true).convert("a;b;c\n1;2;3") }
    #expect(throws: Error.self) { try setup(date: 0, description: 1, amount: -1, account: "A", decimalComma: true, dayFirst: true).convert("a;b;c\n1;2;3") }
}

@Test func contaInvalidaLanca() {
    // Só A (BRL) ou C (USD); conta vazia ou desconhecida lança.
    #expect(throws: Error.self) { try setup(date: 0, description: 1, amount: 2, account: "", decimalComma: true, dayFirst: true).convert("a;b;c\n1;2;3") }
    #expect(throws: Error.self) { try setup(date: 0, description: 1, amount: 2, account: "B", decimalComma: true, dayFirst: true).convert("a;b;c\n1;2;3") }
}

@Test func linhasForaDoContratoLancam() {
    let valid = { setup(date: 0, description: 1, amount: 2, account: "A", decimalComma: true, dayFirst: true) }
    // Cabeçalho ausente, poucas/muitas colunas, colunas inconsistentes.
    #expect(throws: Error.self) { try valid().convert("01/12/2026;Reembolso;35,50") }
    #expect(throws: Error.self) { try valid().convert("a;b\n1;2") }
    #expect(throws: Error.self) { try valid().convert("a;b;c\n1;2;3;4") }
    #expect(throws: Error.self) { try valid().convert("a;b;c\n1;2") }
    #expect(throws: Error.self) { try valid().convert("a;b;c\n1;2;3\n1;2;3;4") }
}

@Test func dadosInvalidosLancam() {
    let valid = { setup(date: 0, description: 1, amount: 2, account: "A", decimalComma: true, dayFirst: true) }
    // Data fora do formato declarado, valor sem separador exato, zero.
    #expect(throws: Error.self) { try valid().convert("Data;Descricao;Valor\n2026-12-01;Reembolso;35,50") }
    #expect(throws: Error.self) { try valid().convert("Data;Descricao;Valor\n01/12/2026;Reembolso;1.234") }
    #expect(throws: Error.self) { try valid().convert("Data;Descricao;Valor\n01/12/2026;Reembolso;0,00") }
}

@Test func bankMappingCabecalhosESeparadores() throws {
    var map = BankMapping.suggested(["Histórico", "Valor", "Data", "Documento"])
    #expect(map.account.isEmpty)
    map.account = "A"
    let text = "Histórico;Valor;Data;Documento\nSalário;1.234,50;01/12/2026;s1\nLivro;-12,50;02/12/2026;l2"
    let csv = try map.convert(text)
    let comparison = try BankReview(csv, accounts: ["A":"BRL"], reference: csv, sameSourceConfirmed: true)
    #expect(comparison.additions.credits.isEmpty && comparison.additions.debits.isEmpty)
    #expect(comparison.balance(opening: "10,00", closing: "1232,00")?.difference == 0)
    #expect(comparison.balance(opening: "10,00", closing: "1231,99")?.difference == Decimal(-1) / 100)
    let conflict = try BankReview(csv, accounts: ["A":"BRL"], reference: csv.replacing("12,50", with: "13,50"), sameSourceConfirmed: true)
    #expect(conflict.additions.rows.last?.status == .conflict)
    #expect(conflict.balance(opening: "10,00", closing: "1232,00")?.difference == 0)
    let other = csv.replacing(";A;", with: ";C;").replacing("BRL", with: "USD")
    #expect(throws: BankReview.Problem.self) { try BankReview(csv, accounts: ["A":"BRL","C":"USD"], reference: other, sameSourceConfirmed: true) }
}

@Test func bankMappingNaoDescartaEvidencia() {
    var map = BankMapping.suggested(["Data", "Descrição", "Valor"])
    map.account = "A"
    for column in ["Conta", "Moeda", "D/C", "Débito", "Crédito", "ID", "Valor"] {
        #expect(throws: (any Error).self) {
            try map.convert("Data;Descrição;Valor;\(column)\n01/12/2026;Livro;35,00;X")
        }
    }
    map.amount = map.date
    #expect(throws: (any Error).self) { try map.convert("Data;Descrição;Valor\n01/12/2026;Livro;35,00") }
}

@Test func bankReviewExigeOrigemESaldoIndependeDeCoincidencia() throws {
    let csv = "origem;conta;data;descricao;moeda;valor\nx1;A;2026-12-01;Livro;BRL;-10,00"
    #expect(throws: BankReview.Problem.self) {
        try BankReview(csv, accounts: ["A":"BRL"], reference: csv)
    }
    let prior = csv.replacing("x1;", with: ";")
    let review = try BankReview(csv, accounts: ["A":"BRL"], reference: prior, sameSourceConfirmed: true)
    #expect(review.additions.rows.first?.status == .review)
    #expect(review.balance(opening: "10,00", closing: "0,00")?.difference == 0)
}

@Test func agrupamentoInvalidoNaoMudaEscalaDoValor() {
    var map = BankMapping.suggested(["Date", "Description", "Amount"])
    map.account = "C"
    map.dayFirst = false
    map.decimalComma = false
    for raw in ["1,23.45", "1,234.5", "1.234.56", "0.00", "1,,000.00"] {
        #expect(throws: (any Error).self) {
            try map.convert("Date;Description;Amount\n2026-12-01;Livro;\(raw)")
        }
    }
}
