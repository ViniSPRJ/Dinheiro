import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Contrato: ReceiptHint.total(_:) só aceita UMA linha de total com moeda
// explícita e devolve texto canônico "BRL 35,50" / "USD 12,50".
@Test func totalBRLComDecimalPorVirgula() {
    #expect(ReceiptHint.total("TOTAL R$ 35,50") == "BRL 35,50")
}

@Test func totalUSDComPontoDecimal() {
    #expect(ReceiptHint.total("TOTAL USD 12.50") == "USD 12,50")
}

@Test func subtotalIgnorado() {
    #expect(ReceiptHint.total("SUBTOTAL R$ 30,00") == nil)
    #expect(ReceiptHint.total("TOTAL PARCIAL R$ 30,00") == nil)
}

@Test func doisTotaisRecusados() {
    let texto = """
    TOTAL R$ 30,00
    TOTAL R$ 35,50
    """
    #expect(ReceiptHint.total(texto) == nil)
}

@Test func ausenciaDeMoedaRecusada() {
    #expect(ReceiptHint.total("TOTAL 35,50") == nil)
    #expect(ReceiptHint.total("TOTAL R$ ") == nil)
}

@Test func separadorAmbiguoRecusado() {
    // 1.234 pode ser milhar ou decimal — não é inequívoco.
    #expect(ReceiptHint.total("TOTAL R$ 1.234") == nil)
}

@Test func simbolosMistosRecusados() {
    #expect(ReceiptHint.total("TOTAL R$ USD 12,50") == nil)
    #expect(ReceiptHint.total("TOTAL US$ 12,50") == nil)
}

@Test func reciboComDescontoUsaApenasTotalFinal() {
    #expect(ReceiptHint.total("Subtotal R$ 100,00\nDesconto R$ 15,00\nTotal: R$ 85,00") == "BRL 85,00")
    #expect(ReceiptHint.total("Produto USD 9.50\nTOTAL R$ 47,50") == nil)
    #expect(ReceiptHint.total("TOTAL USD 0.00") == nil)
    #expect(ReceiptHint.total("TOTAL R$ 10,20\nTotal ilegível") == nil)
}

@Test func reciboAmbiguoFicaPendente() {
    for other in ["VALOR TOTAL R$ 40,00", "Total a pagar 4,00", "Valor final 40,00",
                  "Produto AR$ 10,00", "Produto EUR 1.00", "Produto € 1", "CAD 10.00", "USD4.00"] {
        #expect(ReceiptHint.total("TOTAL R$ 35,50\n" + other) == nil)
    }
    #expect(ReceiptHint.isExample("RECIBO FICTÍCIO\nTOTAL USD 12.50"))
    #expect(!ReceiptHint.isExample("Recibo\nTOTAL USD 12.50"))
    #expect(!ReceiptHint.isExample("Não é recibo fictício"))
}
