import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: GoalReserveSnapshot é o recibo JSON do snapshot de metas com
// reserva. validated() exige version com 64 hex minúsculas, asOf civil ISO
// estrito, de 1 a 100 itens com ids de meta e de conta únicos entre si,
// moeda BRL ou USD, deadline civil ISO estrito, saldo >= reserva >= 0, alvo
// positivo e dia 1...31. simulation(goalID:monthly:) monta o GoalSimulation
// do item escolhido: a capacidade mensal livre, a faixa low/high e as
// parcelas pagas ficam desconhecidos — o snapshot não os traz.

/// Versão de 64 hex minúsculas, como sha256 do servidor.
private let versaoValida = String(repeating: "a1", count: 32)

/// Item de meta no formato JSON esperado; as chaves seguem os nomes das
/// propriedades (Decodable sem CodingKeys customizados).
private func item(id: String = "g1", conta: String = "c1", moeda: String = "BRL",
                  prazo: String = "2026-12-31", dia: Int = 20,
                  alvo: String = "1000.00", reserva: String = "400.00",
                  saldo: String = "900.00") -> String {
    #"{"id": "\#(id)", "name": "Meta", "accountID": "\#(conta)", "accountName": "Conta", "currency": "\#(moeda)", "deadline": "\#(prazo)", "day": \#(dia), "target": "\#(alvo)", "reserved": "\#(reserva)", "balance": "\#(saldo)"}"#
}

private func itensUnicos(_ quantidade: Int) -> [String] {
    (1...quantidade).map { i in item(id: "g\(i)", conta: "c\(i)") }
}

private func snapshotJSON(versao: String = versaoValida, data: String = "2026-06-30",
                          itens: [String] = [item()]) -> Data {
    Data(#"{"version": "\#(versao)", "asOf": "\#(data)", "goals": [\#(itens.joined(separator: ","))]}"#.utf8)
}

private func decode(_ json: Data) throws -> GoalReserveSnapshot {
    try JSONDecoder().decode(GoalReserveSnapshot.self, from: json)
}

/// Confirma que a operação falha; o tipo concreto do erro não é contrato.
private func falhaEsperada(_ operacao: () throws -> Any) {
    do {
        _ = try operacao()
        Issue.record("esperava falha, mas a operação passou")
    } catch {
        // Qualquer erro satisfaz o contrato.
    }
}

// MARK: - Positivos do validated()

@Test func snapshotValidoPassaPeloValidador() throws {
    let validado = try decode(snapshotJSON()).validated()
    #expect(validado.version == versaoValida)
    #expect(validado.asOf == "2026-06-30")
    #expect(validado.goals.count == 1)
    let meta = try #require(validado.goals.first)
    #expect(meta.id == "g1")
    #expect(meta.currency == "BRL")
    #expect(meta.day == 20)
    #expect(meta.target.value == Decimal(string: "1000.00"))
    #expect(meta.reserved.value == Decimal(string: "400.00"))
    #expect(meta.balance.value == Decimal(string: "900.00"))
}

@Test func limitesValidosPassam() throws {
    let itens = [
        item(dia: 1),                                       // dia mínimo
        item(id: "g2", conta: "c2", dia: 31),               // dia máximo
        item(id: "g3", conta: "c3", alvo: "0.01"),          // alvo mínimo positivo
        item(id: "g4", conta: "c4", reserva: "900.00"),     // saldo igual à reserva
        item(id: "g5", conta: "c5", reserva: "0.00", saldo: "0.00"), // reserva zero
        item(id: "g6", conta: "c6", moeda: "USD"),          // segunda moeda
    ]
    let validado = try decode(snapshotJSON(itens: itens)).validated()
    #expect(validado.goals.count == 6)
}

@Test func cemItensDentroDoLimite() throws {
    let validado = try decode(snapshotJSON(itens: itensUnicos(100))).validated()
    #expect(validado.goals.count == 100)
}

// MARK: - Negativos do validated()

@Test func versaoInvalidaRejeitada() throws {
    for versao in ["", String(repeating: "a", count: 63), String(repeating: "a", count: 65),
                   String(repeating: "A1", count: 32), String(repeating: "g", count: 64)] {
        falhaEsperada { try decode(snapshotJSON(versao: versao)).validated() }
    }
}

@Test func datasInvalidasRejeitadas() throws {
    for invalida in ["30/06/2026", "2026-6-30", "20260630", "", "2026-02-30", "2027-02-29",
                     "2026-13-01", "2026-06-30T00:00:00.000Z"] {
        falhaEsperada { try decode(snapshotJSON(data: invalida)).validated() }
        falhaEsperada { try decode(snapshotJSON(itens: [item(prazo: invalida)])).validated() }
    }
}

@Test func foraDeUmACemItensRejeitado() throws {
    falhaEsperada { try decode(snapshotJSON(itens: [])).validated() }
    falhaEsperada { try decode(snapshotJSON(itens: itensUnicos(101))).validated() }
}

@Test func idsDuplicadosRejeitados() throws {
    // Duas metas com o mesmo id e duas contas com o mesmo id caem.
    falhaEsperada { try decode(snapshotJSON(itens: [item(), item(id: "g1", conta: "c2")])).validated() }
    falhaEsperada { try decode(snapshotJSON(itens: [item(), item(id: "g2", conta: "c1")])).validated() }
}

@Test func moedaInvalidaRejeitada() throws {
    for moeda in ["EUR", "", "brl"] {
        falhaEsperada { try decode(snapshotJSON(itens: [item(moeda: moeda)])).validated() }
    }
}

@Test func valoresDeSaldoReservaEAlvoRejeitados() throws {
    falhaEsperada { try decode(snapshotJSON(itens: [item(reserva: "950.00")])).validated() } // saldo 900 < reserva 950
    falhaEsperada { try decode(snapshotJSON(itens: [item(reserva: "-0.01")])).validated() }  // reserva negativa
    falhaEsperada { try decode(snapshotJSON(itens: [item(reserva: "0.00", saldo: "-5.00")])).validated() } // saldo negativo
    falhaEsperada { try decode(snapshotJSON(itens: [item(alvo: "0.00")])).validated() }      // alvo zero
    falhaEsperada { try decode(snapshotJSON(itens: [item(alvo: "-10.00")])).validated() }    // alvo negativo
}

@Test func diaForaDoIntervaloRejeitado() throws {
    for dia in [0, 32, -1] {
        falhaEsperada { try decode(snapshotJSON(itens: [item(dia: dia)])).validated() }
    }
}

// MARK: - simulation()

@Test func simulationMapeiaOItemEscolhido() throws {
    let snapshot = try decode(snapshotJSON(itens: [
        item(),
        item(id: "g2", conta: "c2", moeda: "USD", alvo: "50.00", reserva: "10.00", saldo: "10.00"),
    ]))
    _ = try snapshot.validated()
    let sim = try snapshot.simulation(goalID: "g2", monthly: Decimal(150))
    #expect(sim.goalID == "g2")
    #expect(sim.currency == "USD")
    #expect(sim.target == Decimal(string: "50.00"))
    #expect(sim.reserve.id == "c2")
    #expect(sim.reserve.currency == "USD")
    #expect(sim.reserve.balance == Decimal(string: "10.00"))
    #expect(sim.reserve.linkedGoals == ["g2"])
    #expect(sim.asOf == "2026-06-30")
    #expect(sim.deadline == "2026-12-31")
    #expect(sim.day == 20)
    #expect(sim.monthly == Decimal(150))
    #expect(sim.paid.isEmpty)
}

@Test func capacidadeFicaDesconhecida() throws {
    let snapshot = try decode(snapshotJSON())
    _ = try snapshot.validated()
    let sim = try snapshot.simulation(goalID: "g1", monthly: Decimal(150))
    // O snapshot não traz capacidade nem faixa: tudo fica nil.
    #expect(sim.capacity == nil)
    #expect(sim.low == nil)
    #expect(sim.high == nil)
}

@Test func goalIDDesconhecidoLanca() throws {
    let snapshot = try decode(snapshotJSON())
    _ = try snapshot.validated()
    falhaEsperada { try snapshot.simulation(goalID: "nao-existe", monthly: Decimal(150)) }
}

@Test func simulacaoProjetaCaminhoBase() throws {
    // Dos 900 da conta, apenas 400 estão reservados para o objetivo de 1000.
    let snapshot = try decode(snapshotJSON())
    _ = try snapshot.validated()
    let resultado = try snapshot.simulation(goalID: "g1", monthly: Decimal(150)).project()
    #expect(resultado.status == .baseOnly)
    #expect(resultado.points.first?.date == "2026-06-30")
    #expect(resultado.points.first?.base == 400)
    #expect(resultado.gap == Decimal(600))
}

@Test func prazoAlternativoPreservaVencimentoOriginal() throws {
    let snapshot = try decode(snapshotJSON())
    let plan = try snapshot.simulation(goalID: "g1", monthly: 100, alternative: "2027-02-28")
    #expect(try plan.project().required.count == 8)
    #expect(snapshot.goals.first?.deadline == "2026-12-31")
    for day in ["2026-06-30", "2026-02-29", "2027-02-31", "2027-01-01T00:00:00.000Z"] {
        falhaEsperada { try snapshot.simulation(goalID: "g1", monthly: 100, alternative: day) }
    }
}
