import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Dados sintéticos. Valores monetários vêm de texto decimal, nunca de ponto flutuante.
private typealias JSON = [String: Any]

private let hexVersao = String(repeating: "a1", count: 32)

private func entrada(_ id: String, _ date: String, _ amount: String, _ kind: String, currency: String = "BRL") -> JSON {
    ["id": id, "date": date, "description": "Despesa \(id)", "currency": currency, "amount": amount, "kind": kind]
}

private func mes(_ month: String, complete: Bool = true, _ entries: [JSON]) -> JSON {
    ["month": month, "complete": complete, "entries": entries]
}

/// PRD-2.0: R$ 100 mil líquidos, R$ 20 mil comprometidos, essenciais 38/40/42 mil.
private func base() -> JSON {
    [
        "version": hexVersao, "asOf": "2026-12-15", "currency": "BRL",
        "coverageReady": true, "issues": [String](),
        "liquidAccounts": [
            ["id": "acc-1", "name": "Conta corrente", "kind": "CHECKING", "currency": "BRL", "balance": "60000.00"] as JSON,
            ["id": "acc-2", "name": "Poupança", "kind": "SAVINGS", "currency": "BRL", "balance": "40000.00"] as JSON
        ],
        "commitments": [
            ["id": "com-1", "name": "Meta viagem", "accountId": "acc-2", "currency": "BRL", "amount": "20000.00"] as JSON
        ],
        "months": [
            mes("2026-09", [
                entrada("e1", "2026-09-05", "38000.00", "essential"),
                entrada("e2", "2026-09-10", "5000.00", "non_essential"),
                entrada("e3", "2026-09-12", "9000.00", "internal_transfer")
            ]),
            mes("2026-10", [
                entrada("e4", "2026-10-05", "40000.00", "essential"),
                entrada("e5", "2026-10-10", "3000.00", "non_essential")
            ]),
            mes("2026-11", [
                entrada("e6", "2026-11-05", "42000.00", "essential"),
                entrada("e7", "2026-11-10", "7000.00", "internal_transfer")
            ])
        ]
    ]
}

private func snapshot(_ mutate: (inout JSON) -> Void = { _ in }) throws -> LiquiditySnapshot {
    var json = base()
    mutate(&json)
    let data = try JSONSerialization.data(withJSONObject: json)
    return try JSONDecoder().decode(LiquiditySnapshot.self, from: data)
}

private func review(goal: Int = 6, _ mutate: (inout JSON) -> Void = { _ in }) throws -> LiquidityReview {
    try LiquidityReview(snapshot: snapshot(mutate), goalMonths: goal)
}

private func d(_ texto: String) -> Decimal { Decimal(string: texto)! }

private func rejeita(_ mutate: (inout JSON) -> Void) throws -> Bool {
    let s = try snapshot(mutate)
    do { _ = try s.validated(); return false } catch let error as APIError {
        if case .invalidResponse = error { return true }
        return false
    }
}

private func edit(_ json: inout JSON, _ key: String, at index: Int, _ field: String, _ value: Any) {
    var lista = json[key] as! [JSON]
    lista[index][field] = value
    json[key] = lista
}

private func editMes(_ json: inout JSON, _ index: Int, _ field: String, _ value: Any) {
    edit(&json, "months", at: index, field, value)
}

private func editEntrada(_ json: inout JSON, month: Int, entry: Int, _ field: String, _ value: Any) {
    var meses = json["months"] as! [JSON]
    var entradas = meses[month]["entries"] as! [JSON]
    entradas[entry][field] = value
    meses[month]["entries"] = entradas
    json["months"] = meses
}

private var ptaxCinco: JSON { ["date": "2026-12-15", "version": "ptax-2026-12-15", "rate": "5.00000000"] }

@Suite("Validação da Liquidez autenticada")
struct LiquidityValidationTests {
    @Test func snapshotValidoPassa() throws {
        let s = try snapshot()
        #expect(try s.validated() == s)
    }

    @Test func rejeitaVersaoEAsOfInvalidos() throws {
        #expect(try rejeita { $0["version"] = "abc" })
        #expect(try rejeita { $0["version"] = String(repeating: "A", count: 64) })
        #expect(try rejeita { $0["asOf"] = "2026-02-30" })
        #expect(try rejeita { $0["asOf"] = "1994-06-30" })
    }

    @Test func rejeitaMoedaForaDeBRLeUSD() throws {
        #expect(try rejeita { $0["currency"] = "EUR" })
    }

    @Test func rejeitaMisturaDeMoedaEmContaCompromissoEEntrada() throws {
        #expect(try rejeita { edit(&$0, "liquidAccounts", at: 0, "currency", "USD") })
        #expect(try rejeita { edit(&$0, "commitments", at: 0, "currency", "USD") })
        #expect(try rejeita { editEntrada(&$0, month: 0, entry: 0, "currency", "USD") })
    }

    @Test func rejeitaCompromissoAcimaDoSaldoDaConta() throws {
        #expect(try rejeita { edit(&$0, "commitments", at: 0, "amount", "40000.01") })
        // Soma de dois compromissos na mesma conta acima do saldo.
        #expect(try rejeita {
            var lista = $0["commitments"] as! [JSON]
            lista[0]["amount"] = "25000.00"
            lista.append(["id": "com-2", "name": "Outra meta", "accountId": "acc-2", "currency": "BRL", "amount": "15000.01"])
            $0["commitments"] = lista
        })
    }

    @Test func aceitaSomaDeCompromissosIgualAoSaldo() throws {
        let s = try snapshot {
            var lista = $0["commitments"] as! [JSON]
            lista[0]["amount"] = "25000.00"
            lista.append(["id": "com-2", "name": "Outra meta", "accountId": "acc-2", "currency": "BRL", "amount": "15000.00"])
            $0["commitments"] = lista
        }
        _ = try s.validated()
    }

    @Test func rejeitaAccountIdInexistenteEIdsDuplicados() throws {
        #expect(try rejeita { edit(&$0, "commitments", at: 0, "accountId", "desconhecida") })
        #expect(try rejeita { edit(&$0, "liquidAccounts", at: 1, "id", "acc-1") })
        #expect(try rejeita { editEntrada(&$0, month: 1, entry: 0, "id", "e1") })
        #expect(try rejeita { editMes(&$0, 1, "month", "2026-09") })
    }

    @Test func rejeitaEntradaForaDoMesOuPosteriorAoAsOf() throws {
        #expect(try rejeita { editEntrada(&$0, month: 0, entry: 0, "date", "2026-10-05") })
        #expect(try rejeita {
            $0["asOf"] = "2026-11-20"
            editEntrada(&$0, month: 2, entry: 1, "date", "2026-11-25")
        })
    }

    @Test func rejeitaValoresInexatosNegativosOuFora() throws {
        #expect(try rejeita { edit(&$0, "liquidAccounts", at: 0, "balance", "10.005") })
        #expect(try rejeita { edit(&$0, "liquidAccounts", at: 0, "balance", "-1.00") })
        #expect(try rejeita { edit(&$0, "liquidAccounts", at: 0, "balance", "10000000000000.00") })
        #expect(try rejeita { editEntrada(&$0, month: 0, entry: 0, "amount", "0.00") })
    }

    @Test func rejeitaKindDeContaEMesesForaDoIntervalo() throws {
        #expect(try rejeita { edit(&$0, "liquidAccounts", at: 0, "kind", "INVESTMENT") })
        #expect(try rejeita { $0["months"] = [JSON]() })
        #expect(try rejeita { editMes(&$0, 0, "month", "1994-06") })
        #expect(try rejeita { editMes(&$0, 2, "month", "2027-01") })
        // Mês corrente em andamento (asOf = 2026-12-15) não pode vir marcado como completo.
        #expect(try rejeita {
            $0["months"] = [[
                "month": "2026-12", "complete": true,
                "entries": [["id": "e1", "date": "2026-12-10", "description": "Aluguel",
                             "amount": "100.00", "currency": "BRL", "kind": "essential"] as JSON]
            ] as JSON]
        })
        // Mês corrente no último dia civil (inclusive bissexto 2024-02-29) é aceito como completo.
        let leap = try snapshot {
            $0["asOf"] = "2024-02-29"
            $0["months"] = [[
                "month": "2024-02", "complete": true,
                "entries": [["id": "e1", "date": "2024-02-29", "description": "Aluguel",
                             "amount": "100.00", "currency": "BRL", "kind": "essential"] as JSON]
            ] as JSON]
        }.validated()
        #expect(leap.months.first?.complete == true)
    }

    @Test func ptaxForaDeAsOfPreservaCalculoNativoERejeitaTaxaInvalida() throws {
        // PTAX válida em data diferente de asOf é aceita no snapshot, mas bloqueia apenas a conversão.
        let stale = try snapshot { $0["ptax"] = ptaxCinco.merging(["date": "2026-12-14"]) { $1 } }.validated()
        let review = try LiquidityReview(snapshot: stale)
        #expect(try review.evaluate().coverage != nil)
        #expect(review.convert(100, to: "USD") == nil)
        #expect(review.convert(100, to: "BRL") == 100)

        #expect(try rejeita { $0["ptax"] = ptaxCinco.merging(["date": "2026-02-29"]) { $1 } })
        #expect(try rejeita { $0["ptax"] = ptaxCinco.merging(["rate": "0.00000000"]) { $1 } })
        #expect(try rejeita { $0["ptax"] = ptaxCinco.merging(["rate": "-5.00000000"]) { $1 } })
        #expect(try rejeita { $0["ptax"] = ptaxCinco.merging(["rate": "5.123456789"]) { $1 } })
        _ = try snapshot { $0["ptax"] = ptaxCinco }.validated()
    }

    @Test func rejeitaIssueVaziaEDescricaoVazia() throws {
        #expect(try rejeita { $0["issues"] = ["  "] })
        #expect(try rejeita { editEntrada(&$0, month: 0, entry: 0, "description", " ") })
    }

    @Test func revisaoRejeitaSnapshotInvalido() throws {
        let s = try snapshot { $0["version"] = "x" }
        #expect(throws: APIError.self) { _ = try LiquidityReview(snapshot: s) }
    }
}

@Suite("Cálculo e revisão de Liquidez")
struct LiquidityReviewTests {
    @Test func exemploDoPRD() throws {
        var r = try review()
        let res = try r.evaluate()
        #expect(res.liquidCents == 10_000_000)
        #expect(res.committedCents == 2_000_000)
        #expect(res.availableCents == 8_000_000)
        #expect(res.totalEssentialCents == 12_000_000)
        #expect(res.monthlyBudgetCents == 4_000_000)
        #expect(res.completeMonthCount == 3)
        #expect(res.blockingReasons.isEmpty)
        let cobertura = try #require(res.coverage)
        #expect(cobertura.months == 2)
        #expect(cobertura.target == d("240000.00"))
        #expect(cobertura.gap == d("160000.00"))
        #expect(abs(cobertura.progress - Decimal(1) / 3) < d("0.000000001"))

        r.goalMonths = 2
        let dois = try #require(try r.evaluate().coverage)
        #expect(dois.gap == 0)
        #expect(dois.progress == 1)

        r.goalMonths = 1
        let um = try #require(try r.evaluate().coverage)
        #expect(um.progress == 1)
        #expect(um.months == 2)
    }

    @Test func mediaArredondadaParaCimaAoCentavo() throws {
        // R$ 120.000,01 em três meses: 12_000_001 centavos / 3 → 4_000_001, nunca R$ 40.000,00.
        let r = try review {
            $0["months"] = [
                mes("2026-09", [entrada("a", "2026-09-05", "40000.00", "essential")]),
                mes("2026-10", [entrada("b", "2026-10-05", "40000.00", "essential")]),
                mes("2026-11", [entrada("c", "2026-11-05", "40000.01", "essential")])
            ]
        }
        let res = try r.evaluate()
        #expect(res.totalEssentialCents == 12_000_001)
        #expect(res.monthlyBudgetCents == 4_000_001)
        let cobertura = try #require(res.coverage)
        #expect(cobertura.target == d("240000.06"))
    }

    @Test func excluiTransferenciasENaoEssenciais() throws {
        let res = try review().evaluate()
        let setembro = try #require(res.monthSummaries.first { $0.month == "2026-09" })
        #expect(setembro.essentialCents == 3_800_000)
        #expect(setembro.nonEssentialCents == 500_000)
        #expect(setembro.internalTransferCents == 900_000)
        #expect(res.totalEssentialCents == 12_000_000)
    }

    @Test func reclassificarAlteraMediaEResetRestaura() throws {
        var r = try review()
        try r.reclassify(entryID: "e2", to: .essential)
        #expect(r.hasOverrides)
        #expect(r.effectiveKind(for: r.snapshot.months[0].entries[1]) == .essential)
        let res = try r.evaluate()
        #expect(res.totalEssentialCents == 12_500_000)
        #expect(res.monthlyBudgetCents == 4_166_667)   // 12_500_000 / 3 arredondado para cima
        let cobertura = try #require(res.coverage)
        #expect(cobertura.months < 2)

        r.resetClassifications()
        #expect(!r.hasOverrides)
        #expect(try r.evaluate().monthlyBudgetCents == 4_000_000)
    }

    @Test func reclassificarParaOriginalRemoveOverride() throws {
        var r = try review()
        try r.reclassify(entryID: "e2", to: .essential)
        try r.reclassify(entryID: "e2", to: .nonEssential)
        #expect(!r.hasOverrides)
    }

    @Test func todasEssenciaisParaNaoEssenciaisSuspendeCobertura() throws {
        var r = try review()
        for id in ["e1", "e4", "e6"] { try r.reclassify(entryID: id, to: .nonEssential) }
        let res = try r.evaluate()
        #expect(res.totalEssentialCents == 0)
        #expect(res.monthlyBudgetCents == nil)
        #expect(res.coverage == nil)
        #expect(res.blockingReasons == ["Média de despesas essenciais igual a zero."])
    }

    @Test func entradaDesconhecidaLancaUnknownEntry() throws {
        var r = try review()
        #expect(throws: LiquidityReview.Problem.unknownEntry) {
            try r.reclassify(entryID: "nao-existe", to: .essential)
        }
    }

    @Test func conversaoBRLparaUSDePreservaMesesEProgresso() throws {
        let r = try review { $0["ptax"] = ptaxCinco }
        let nativo = try r.evaluate()
        let disponivelUSD = try #require(r.convert(d("80000.00"), to: "USD"))
        let mensalUSD = try #require(r.convert(d("40000.00"), to: "USD"))
        #expect(disponivelUSD == d("16000.00"))
        #expect(mensalUSD == d("8000.00"))
        let convertida = try #require(ReserveCoverage.calculate(available: disponivelUSD, monthly: mensalUSD,
                                                                goalMonths: 6, complete: true))
        let original = try #require(nativo.coverage)
        #expect(convertida.months == original.months)
        #expect(convertida.progress == original.progress)
        #expect(r.convert(d("123.45"), to: "BRL") == d("123.45"))
    }

    @Test func conversaoUSDparaBRL() throws {
        let r = try review {
            $0["currency"] = "USD"
            $0["ptax"] = ptaxCinco
            for chave in ["liquidAccounts", "commitments"] {
                var lista = $0[chave] as! [JSON]
                for i in lista.indices { lista[i]["currency"] = "USD" }
                $0[chave] = lista
            }
            var meses = $0["months"] as! [JSON]
            for m in meses.indices {
                var es = meses[m]["entries"] as! [JSON]
                for e in es.indices { es[e]["currency"] = "USD" }
                meses[m]["entries"] = es
            }
            $0["months"] = meses
        }
        #expect(try r.evaluate().currency == "USD")
        #expect(r.convert(d("16000.00"), to: "BRL") == d("80000.00"))
        #expect(r.convert(d("16000.00"), to: "USD") == d("16000.00"))
    }

    @Test func semPTAXBloqueiaConversaoEPreservaCalculoNativo() throws {
        let r = try review()
        #expect(r.snapshot.ptax == nil)
        #expect(r.convert(d("80000.00"), to: "USD") == nil)
        #expect(r.convert(d("80000.00"), to: "EUR") == nil)
        #expect(r.convert(d("80000.00"), to: "BRL") == d("80000.00"))
        let res = try r.evaluate()
        #expect(res.currency == "BRL")
        #expect(res.availableCents == 8_000_000)
        #expect(res.coverage != nil)
    }

    @Test func mesIncompletoSuspendeCobertura() throws {
        let res = try review { editMes(&$0, 1, "complete", false) }.evaluate()
        #expect(res.coverage == nil)
        #expect(res.monthlyBudgetCents == nil)
        #expect(res.completeMonthCount == 2)
        #expect(res.blockingReasons == ["Histórico incompleto em 2026-10."])
    }

    @Test func coberturaNaoProntaEIssuesSuspendemCobertura() throws {
        let res = try review {
            $0["coverageReady"] = false
            $0["issues"] = ["Fonte X vencida."]
        }.evaluate()
        #expect(res.coverage == nil)
        #expect(res.blockingReasons == ["Cobertura das fontes incompleta.", "Fonte X vencida."])
        #expect(res.availableCents == 8_000_000)
    }

    @Test func goalMonthsForaDeUmAVinteEQuatroEhRejeitado() throws {
        let s = try snapshot()
        #expect(throws: LiquidityReview.Problem.invalidGoalMonths) { _ = try LiquidityReview(snapshot: s, goalMonths: 0) }
        #expect(throws: LiquidityReview.Problem.invalidGoalMonths) { _ = try LiquidityReview(snapshot: s, goalMonths: 25) }
        var r = try LiquidityReview(snapshot: s, goalMonths: 24)
        _ = try r.evaluate()
        r.goalMonths = 25
        #expect(throws: LiquidityReview.Problem.invalidGoalMonths) { _ = try r.evaluate() }
        r.goalMonths = 0
        #expect(throws: LiquidityReview.Problem.invalidGoalMonths) { _ = try r.evaluate() }
    }

    @Test func protecaoContraOverflow() throws {
        // 5 contas somam ~5e13 (< 2^46), mantendo cálculo exato de cobertura.
        let withinLimit = try review {
            $0["liquidAccounts"] = (0..<5).map { i in
                ["id": "c\(i)", "name": "Conta \(i)", "kind": "CASH", "currency": "BRL",
                 "balance": "9999999999999.99"] as JSON
            }
            $0["commitments"] = [JSON]()
        }
        let ok = try withinLimit.evaluate()
        #expect(ok.liquidCents == 5 * 999_999_999_999_999)
        #expect(ok.coverage != nil)

        // 100 contas excedem o teto de 2^46 de ReserveCoverage: lança overflow explícito
        // em vez de retornar coverage nil sem motivo.
        let r = try review {
            var contas = [JSON]()
            for i in 0..<100 {
                contas.append(["id": "c\(i)", "name": "Conta \(i)", "kind": "CASH", "currency": "BRL",
                               "balance": "9999999999999.99"])
            }
            $0["liquidAccounts"] = contas
            $0["commitments"] = [JSON]()
        }
        #expect(throws: LiquidityReview.Problem.overflow) { _ = try r.evaluate() }
        // Valores acima de Int64 em centavos nunca passam na validação.
        #expect(LiquiditySnapshot.exactCents(d("92233720368547759.00")) == nil)
        #expect(LiquiditySnapshot.exactCents(d("10.005")) == nil)
        #expect(LiquiditySnapshot.exactCents(d("123.45")) == 12_345)
    }
}
