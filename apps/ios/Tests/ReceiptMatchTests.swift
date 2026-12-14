import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: ReceiptMatch.candidates filtra no razão os lançamentos que podem
// corresponder a um recibo. Devolve nil para filtro inválido: data ISO yyyy-MM-dd
// civil a partir de 1994-07-01, conta não vazia, moeda BRL/USD e valor
// positivo em vírgula, duas casas e até 12 inteiros. Por lançamento só
// entram: data civil igual — aceitando o timestamp SQL de meia-noite UTC do
// servidor —, moeda, Decimal, from igual à conta, to nil, juros zero e kind
// "Saída" ou "Compra no cartão". Múltiplos candidatos sobrevivem na ordem
// original; filtro válido sem candidato devolve lista vazia, não nil.

/// Fixture estático de lançamento; o JSON é sempre válido, então try! aqui só
/// apontaria bug de teste, nunca de produção.
private func lancamento(_ id: String, date: String = "2026-07-15", kind: String = "Saída",
                        currency: String = "BRL", amount: String = "100.00",
                        from: String? = "conta", to: String? = nil,
                        interest: String = "0.00") -> WealthLedger.Entry {
    let json = """
    {"id": "\(id)", "date": "\(date)", "description": "Compra no mercado", "kind": "\(kind)",
     "currency": "\(currency)", "amount": "\(amount)",
     "from": \(from.map { "\"\($0)\"" } ?? "null"),
     "to": \(to.map { "\"\($0)\"" } ?? "null"),
     "interest": "\(interest)"}
    """
    return try! JSONDecoder().decode(WealthLedger.Entry.self, from: Data(json.utf8))
}

// MARK: - Filtros inválidos

@Test func dataInvalidaDevolveNil() {
    for data in ["15/07/2026", "2026-7-5", "20260715", "", "2026-02-29", "2026-02-30",
                 "2026-13-01", "1994-06-30", "2026-07-15T00:00:00.000Z"] {
        #expect(ReceiptMatch.candidates(in: [lancamento("e1")], accountID: "conta",
                                        date: data, currency: "BRL", amount: "100,00") == nil)
    }
}

@Test func contaVaziaDevolveNil() {
    #expect(ReceiptMatch.candidates(in: [lancamento("e1")], accountID: "",
                                    date: "2026-07-15", currency: "BRL", amount: "100,00") == nil)
}

@Test func moedaInvalidaDevolveNil() {
    for moeda in ["EUR", ""] {
        #expect(ReceiptMatch.candidates(in: [lancamento("e1")], accountID: "conta",
                                        date: "2026-07-15", currency: moeda, amount: "100,00") == nil)
    }
}

@Test func valorInvalidoDevolveNil() {
    // Zero e negativo não são positivos; formato exige vírgula, duas casas e
    // no máximo 12 inteiros, sem milhar e sem sinal.
    for valor in ["0,00", "-10,00", "+10,00", "100", "100,0", "100,000",
                  "1.000,00", "1000000000000,00", "abc", ""] {
        #expect(ReceiptMatch.candidates(in: [lancamento("e1")], accountID: "conta",
                                        date: "2026-07-15", currency: "BRL", amount: valor) == nil)
    }
}

// MARK: - Positivos BRL e USD

@Test func saidaBRLViraCandidata() throws {
    let resultado = try #require(ReceiptMatch.candidates(in: [lancamento("e1")],
        accountID: "conta", date: "2026-07-15", currency: "BRL", amount: "100,00"))
    #expect(resultado.map(\.id) == ["e1"])
}

@Test func compraNoCartaoUSDViraCandidata() throws {
    let entrada = lancamento("e1", kind: "Compra no cartão", currency: "USD",
                             amount: "25.50", from: "cartao")
    let resultado = try #require(ReceiptMatch.candidates(in: [entrada],
        accountID: "cartao", date: "2026-07-15", currency: "USD", amount: "25,50"))
    #expect(resultado.map(\.id) == ["e1"])
}

@Test func timestampSQLMeiaNoiteUTCCompativel() throws {
    // O servidor devolve a data civil como timestamp SQL de meia-noite UTC.
    let entrada = lancamento("e1", date: "2026-07-15T00:00:00.000Z")
    let resultado = try #require(ReceiptMatch.candidates(in: [entrada],
        accountID: "conta", date: "2026-07-15", currency: "BRL", amount: "100,00"))
    #expect(resultado.map(\.id) == ["e1"])
}

@Test func limitesInferioresAceitos() throws {
    // 01/07/1994 é o primeiro dia válido e 12 inteiros é o teto do valor.
    let entrada = lancamento("e1", date: "1994-07-01", amount: "999999999999.99")
    let resultado = try #require(ReceiptMatch.candidates(in: [entrada],
        accountID: "conta", date: "1994-07-01", currency: "BRL", amount: "999999999999,99"))
    #expect(resultado.map(\.id) == ["e1"])
}

// MARK: - Lançamentos não elegíveis

@Test func lancamentosNaoElegiveisFicamFora() throws {
    let entradas = [
        lancamento("data-diferente", date: "2026-07-16"),
        lancamento("timestamp-diferente", date: "2026-07-14T00:00:00.000Z"),
        lancamento("moeda-diferente", currency: "USD"),
        lancamento("valor-diferente", amount: "99.99"),
        lancamento("outra-conta", from: "outra"),
        lancamento("e1"), // O único elegível, no meio da lista.
        lancamento("sem-origem", kind: "Entrada", from: nil),
        lancamento("com-destino", kind: "Transferência interna", to: "conta2"),
        lancamento("com-juros", interest: "5.00"),
        lancamento("saida-a-conferir", kind: "Saída a conferir"),
        lancamento("compra-investimento", kind: "Compra de investimento"),
        lancamento("pagamento-fatura", kind: "Pagamento de fatura"),
    ]
    let resultado = try #require(ReceiptMatch.candidates(in: entradas, accountID: "conta",
        date: "2026-07-15", currency: "BRL", amount: "100,00"))
    #expect(resultado.map(\.id) == ["e1"])
}

@Test func semCandidatoDevolveListaVazia() throws {
    let resultado = try #require(ReceiptMatch.candidates(in: [lancamento("e1")],
        accountID: "conta", date: "2026-07-16", currency: "BRL", amount: "100,00"))
    #expect(resultado.isEmpty)
}

// MARK: - Duplicidade

@Test func duplicatasPreservamOrdemOriginal() throws {
    let entradas = [
        lancamento("entrada", kind: "Entrada", from: nil),
        lancamento("d1"),
        lancamento("d2"),
        lancamento("conferir", kind: "Saída a conferir"),
        lancamento("d3"),
    ]
    let resultado = try #require(ReceiptMatch.candidates(in: entradas, accountID: "conta",
        date: "2026-07-15", currency: "BRL", amount: "100,00"))
    #expect(resultado.map(\.id) == ["d1", "d2", "d3"])
}
