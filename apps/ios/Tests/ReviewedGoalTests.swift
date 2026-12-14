import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: extension GoalReserveSnapshot.reviewedPlan(previous:goalID:monthly:low:high:alternative:)
// throws -> GoalSimulation. self é a cópia fresh, previous a reviewed. Os dois
// snapshots passam por validated(); exige mesma version, mesmo asOf e todos os
// campos da meta selecionada — inclusive conta e saldo — recusando mudanças com
// APIError.invalidResponse. Reusa simulation(goalID:monthly:alternative:),
// aplica low/high opcionais no plano e valida via project().

/// Versão de 64 hex minúsculas, como sha256 do servidor.
private let versaoValida = String(repeating: "a1", count: 32)
private let versaoAlternativa = String(repeating: "b2", count: 32)

/// Item de meta com valores default válidos; parâmetros permitem variar um campo.
private func item(id: String = "g1", conta: String = "c1", nome: String = "Meta",
                  contaNome: String = "Conta", moeda: String = "BRL",
                  prazo: String = "2026-12-31", dia: Int = 20,
                  alvo: String = "1000.00", reserva: String = "400.00", saldo: String = "900.00")
    -> GoalReserveSnapshot.Item {
    GoalReserveSnapshot.Item(id: id, name: nome, accountID: conta, accountName: contaNome,
                             currency: moeda, deadline: prazo, day: dia,
                             target: Money(Decimal(string: alvo)!),
                             reserved: Money(Decimal(string: reserva)!),
                             balance: Money(Decimal(string: saldo)!))
}

private func snapshot(versao: String = versaoValida, data: String = "2026-06-30",
                      itens: [GoalReserveSnapshot.Item] = [item()]) -> GoalReserveSnapshot {
    GoalReserveSnapshot(version: versao, asOf: data, goals: itens)
}

/// Confirma que a operação falha com APIError.invalidResponse.
private func invalidResponseEsperado(_ operacao: () throws -> Any) {
    do {
        _ = try operacao()
        Issue.record("esperava APIError.invalidResponse, mas a operação passou")
    } catch let error as APIError {
        #expect(error == .invalidResponse)
    } catch {
        Issue.record("esperava APIError.invalidResponse, veio \(error)")
    }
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

// MARK: - Positivos

@Test func planoValidoEmBRL() throws {
    let plano = try snapshot().reviewedPlan(previous: snapshot(), goalID: "g1",
                                            monthly: Decimal(100), low: nil, high: nil,
                                            alternative: "")
    #expect(plano.goalID == "g1")
    #expect(plano.currency == "BRL")
    #expect(plano.target == Decimal(1000))
    #expect(plano.reserve.id == "c1")
    #expect(plano.reserve.currency == "BRL")
    // O saldo da reserva é o reserved do item, não o balance.
    #expect(plano.reserve.balance == Decimal(400))
    #expect(plano.reserve.linkedGoals == ["g1"])
    #expect(plano.asOf == "2026-06-30")
    #expect(plano.deadline == "2026-12-31")
    #expect(plano.day == 20)
    #expect(plano.monthly == Decimal(100))
    #expect(try plano.project().status == .baseOnly)
}

@Test func planoValidoEmUSD() throws {
    let dolar = snapshot(itens: [item(moeda: "USD", alvo: "500.00", reserva: "200.00")])
    let plano = try dolar.reviewedPlan(previous: dolar, goalID: "g1", monthly: Decimal(100),
                                       low: nil, high: nil, alternative: "")
    #expect(plano.currency == "USD")
    #expect(plano.target == Decimal(500))
    #expect(plano.reserve.currency == "USD")
    #expect(plano.reserve.balance == Decimal(200))
    #expect(try plano.project().status == .baseOnly)
}

@Test func faixaLowHighEAplicada() throws {
    let base = snapshot()
    let comFaixa = try base.reviewedPlan(previous: base, goalID: "g1", monthly: Decimal(100),
                                         low: Decimal(50), high: Decimal(150), alternative: "")
    #expect(comFaixa.low == Decimal(50))
    #expect(comFaixa.high == Decimal(150))
    // Seis aportes de 100: piso 700 e teto 1300 cercam a meta 1000.
    #expect(try comFaixa.project().status == .uncertain)
}

@Test func semLimitesUsaSomenteBase() throws {
    let base = snapshot()
    let semFaixa = try base.reviewedPlan(previous: base, goalID: "g1", monthly: Decimal(100),
                                         low: nil, high: nil, alternative: "")
    #expect(semFaixa.low == nil)
    #expect(semFaixa.high == nil)
    #expect(try semFaixa.project().status == .baseOnly)
}

@Test func limiteUnilateralERecusado() {
    let base = snapshot()
    for (low, high) in [(Decimal(50), nil as Decimal?), (nil as Decimal?, Decimal(150))] {
        #expect(throws: GoalSimulation.Problem.range) {
            try base.reviewedPlan(previous: base, goalID: "g1", monthly: 100,
                                  low: low, high: high, alternative: "")
        }
    }
}

@Test func prazoAlternativoValido() throws {
    let base = snapshot()
    let plano = try base.reviewedPlan(previous: base, goalID: "g1", monthly: Decimal(100),
                                      low: nil, high: nil, alternative: "2027-06-30")
    #expect(plano.deadline == "2027-06-30")
}

// MARK: - Limites e prazos inválidos

@Test func limiteInvertidoERecusado() {
    let base = snapshot()
    // low acima de high: project() barra com Problem.range.
    falhaEsperada {
        try base.reviewedPlan(previous: base, goalID: "g1", monthly: Decimal(100),
                              low: Decimal(200), high: Decimal(100), alternative: "")
    }
    // Mensalidade fora da faixa também não passa.
    falhaEsperada {
        try base.reviewedPlan(previous: base, goalID: "g1", monthly: Decimal(100),
                              low: Decimal(500), high: Decimal(600), alternative: "")
    }
}

@Test func prazoAlternativoInvalidoRecusado() {
    let base = snapshot()
    // Iguais ou anteriores a asOf, ou fora do formato civil, são recusados.
    for prazo in ["2026-06-30", "2026-01-01", "2027-13-45", "31-12-2027"] {
        falhaEsperada {
            try base.reviewedPlan(previous: base, goalID: "g1", monthly: Decimal(100),
                                  low: nil, high: nil, alternative: prazo)
        }
    }
}

@Test func monthlyInvalidoRecusado() {
    let base = snapshot()
    // A validação via project() barra amount negativo e fração de centavo.
    falhaEsperada {
        try base.reviewedPlan(previous: base, goalID: "g1", monthly: Decimal(-1),
                              low: nil, high: nil, alternative: "")
    }
    falhaEsperada {
        try base.reviewedPlan(previous: base, goalID: "g1", monthly: Decimal(string: "10.005")!,
                              low: nil, high: nil, alternative: "")
    }
}

// MARK: - Divergência entre fresh e previous

@Test func trocaDeVersaoRecusada() {
    let boa = snapshot()
    let outraVersao = snapshot(versao: versaoAlternativa)
    invalidResponseEsperado {
        try outraVersao.reviewedPlan(previous: boa, goalID: "g1", monthly: Decimal(100),
                                     low: nil, high: nil, alternative: "")
    }
    invalidResponseEsperado {
        try boa.reviewedPlan(previous: outraVersao, goalID: "g1", monthly: Decimal(100),
                             low: nil, high: nil, alternative: "")
    }
}

@Test func trocaDeAsOfRecusada() {
    let boa = snapshot()
    invalidResponseEsperado {
        try snapshot(data: "2026-07-31").reviewedPlan(previous: boa, goalID: "g1",
                                                      monthly: Decimal(100), low: nil, high: nil,
                                                      alternative: "")
    }
}

@Test func mudancaNaMetaSelecionadaRecusada() {
    // Cada variação isolada de um campo da meta selecionada é recusada,
    // mesmo com versão e asOf iguais.
    let variacoes: [(String, GoalReserveSnapshot.Item)] = [
        ("reserva", item(reserva: "450.00")),
        ("saldo", item(saldo: "950.00")),
        ("conta", item(conta: "c2")),
        ("nome da conta", item(contaNome: "Corretora")),
        ("nome", item(nome: "Meta 2")),
        ("alvo", item(alvo: "1200.00")),
        ("prazo", item(prazo: "2027-01-31")),
        ("dia", item(dia: 21)),
        ("moeda", item(moeda: "USD")),
    ]
    for (_, outro) in variacoes {
        invalidResponseEsperado {
            try snapshot(itens: [item()])
                .reviewedPlan(previous: snapshot(itens: [outro]), goalID: "g1",
                              monthly: Decimal(100), low: nil, high: nil, alternative: "")
        }
    }
}

@Test func mudancaEmOutraMetaNaoBloqueia() throws {
    // A comparação vale só para a meta selecionada.
    let g2Fresh = item(id: "g2", conta: "c2", reserva: "100.00")
    let g2Outro = item(id: "g2", conta: "c2", reserva: "150.00")
    let fresh = snapshot(itens: [item(), g2Fresh])
    let previous = snapshot(itens: [item(), g2Outro])
    let plano = try fresh.reviewedPlan(previous: previous, goalID: "g1", monthly: Decimal(100),
                                       low: nil, high: nil, alternative: "")
    #expect(plano.goalID == "g1")
    // Selecionar a meta que mudou é recusado.
    invalidResponseEsperado {
        try fresh.reviewedPlan(previous: previous, goalID: "g2", monthly: Decimal(100),
                               low: nil, high: nil, alternative: "")
    }
}

@Test func metaForaDoSnapshotRecusada() {
    let fresh = snapshot(itens: [item(), item(id: "g2", conta: "c2")])
    let previous = snapshot(itens: [item()])
    // Meta que não existe nos dois lados.
    invalidResponseEsperado {
        try fresh.reviewedPlan(previous: previous, goalID: "g9", monthly: Decimal(100),
                               low: nil, high: nil, alternative: "")
    }
    // Meta que existe em fresh mas falta em previous.
    invalidResponseEsperado {
        try fresh.reviewedPlan(previous: previous, goalID: "g2", monthly: Decimal(100),
                               low: nil, high: nil, alternative: "")
    }
}

@Test func snapshotInvalidoRecusado() {
    let boa = snapshot()
    // Fresh com version, asOf ou saldo inválidos; previous com version inválida.
    invalidResponseEsperado {
        try snapshot(versao: "xyz").reviewedPlan(previous: boa, goalID: "g1",
                                                 monthly: Decimal(100), low: nil, high: nil,
                                                 alternative: "")
    }
    invalidResponseEsperado {
        try snapshot(data: "2026-13-01").reviewedPlan(previous: boa, goalID: "g1",
                                                      monthly: Decimal(100), low: nil, high: nil,
                                                      alternative: "")
    }
    invalidResponseEsperado {
        try boa.reviewedPlan(previous: snapshot(versao: "xyz"), goalID: "g1",
                             monthly: Decimal(100), low: nil, high: nil, alternative: "")
    }
    invalidResponseEsperado {
        try snapshot(itens: [item(reserva: "1000.00", saldo: "900.00")])
            .reviewedPlan(previous: boa, goalID: "g1", monthly: Decimal(100),
                          low: nil, high: nil, alternative: "")
    }
}
