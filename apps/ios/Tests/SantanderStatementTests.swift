import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

struct SantanderStatementTests {
    private let pages = [
        """
        EXTRATO DE CONTA
        Agência: 0000 | Conta: fictícia
        Período: 01/01/2026 a 31/01/2026
        Nome: Exemplo
        Saldo inicial
        R$ 1.000,00
        Entradas
        R$ 110,00
        Saídas
        R$ 20,50
        Saldo final
        R$ 1.089,50
        Movimentos do período
        Data Descrição Valor Saldo
        Hoje
        30/01/2026 Reembolso R$ 10,00 R$ 1.089,50
        1/3
        """,
        """
        Movimentos do período
        Data Descrição Valor Saldo
        Sexta, 30 de janeiro
        30/01/2026
        Compra no
        mercado -R$ 20,50 R$ 1.079,50
        2/3
        """,
        """
        Movimentos do período
        Data Descrição Valor Saldo
        02/01/2026 Depósito R$ 100,00 R$ 1.100,00
        3/3
        """
    ]

    @Test func reconcilesEveryPageAndPreservesPrintedOrder() throws {
        let result = try #require(SantanderStatement.parse(pages))
        #expect(result.start == "2026-01-01")
        #expect(result.end == "2026-01-31")
        #expect(result.rows.map(\.page) == [1, 2, 3])
        #expect(result.rows.map(\.date) == ["2026-01-30", "2026-01-30", "2026-01-02"])
        #expect(result.rows[1].description == "Compra no mercado")
        #expect(result.rows[1].amount == Decimal(-2050) / 100)
        #expect(result.credits == 110)
        #expect(result.debits == Decimal(2050) / 100)
        #expect(result.opening + result.credits - result.debits == result.closing)
    }

    @Test func invalidatesEntireStatementOnMismatch() {
        for (before, after) in [
            ("1.079,50", "1.079,51"), ("1.089,50", "1.089,51"),
            ("02/01/2026", "31/01/2026"), ("02/01/2026", "31/12/2025"),
            ("02/01/2026", "31/02/2026"), ("1.100,00", "11.00,00"),
            ("2/3", "3/3"), ("-R$", "R$"), ("Depósito", "Depósito R$ 1,00"),
            ("-R$ 20,50", "-R$ 20,5"), ("R$ 100,00", "US$ 100,00"),
            ("Nome: Exemplo", "Moeda: USD"),
            ("Nome: Exemplo", "05/01/2026 Extra R$ 1,00 R$ 0,00"),
            ("Conta: fictícia", "Conta: R$ 2,00"),
            ("Movimentos do período", "Movimentos R$ 5,00"),
            ("Compra no", "01/01/2026"), ("3/3", "pendente\n3/3")
        ] {
            let changed = pages.map { $0.replacingOccurrences(of: before, with: after) }
            #expect(SantanderStatement.parse(changed) == nil, "Alteração em \(before)")
        }
        #expect(SantanderStatement.parse([]) == nil)
        #expect(SantanderStatement.parse([pages[0], pages[2]]) == nil)
        #expect(SantanderStatement.parse([pages[0], pages[2], pages[1]]) == nil)
    }

    @Test func rejectsCompensatedSummary() {
        let changed = pages.map { $0.replacingOccurrences(of: "110,00", with: "111,00")
            .replacingOccurrences(of: "Saídas\nR$ 20,50", with: "Saídas\nR$ 21,50") }
        #expect(SantanderStatement.parse(changed) == nil)
    }
}
