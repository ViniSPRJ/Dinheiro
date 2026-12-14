import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

@Test func aceitaDataCivilEBissexto2024() {
    #expect(CivilDate.display("2024-02-29") == "29/02/2024")
    #expect(CivilDate.monthKey("2024-02-29") == "2024-02")
}

@Test func rejeitaBissextoInvalido2025() {
    #expect(CivilDate.display("2025-02-29") == nil)
    #expect(CivilDate.monthKey("2025-02-29") == nil)
}

@Test func dezembroEJaneiroComChavesDeMesCorretas() {
    #expect(CivilDate.display("2025-12-31") == "31/12/2025")
    #expect(CivilDate.monthKey("2025-12-31") == "2025-12")
    #expect(CivilDate.display("2026-01-01") == "01/01/2026")
    #expect(CivilDate.monthKey("2026-01-01") == "2026-01")
}

@Test func meiaNoiteUTCMantemMesmoDiaSemConversaoDeFuso() {
    // 2025-06-01T00:00:00.000Z em São Paulo é 21:00 de 31/05, mas a data
    // civil escrita deve ser preservada, sem conversão.
    #expect(CivilDate.display("2025-06-01T00:00:00.000Z") == "01/06/2025")
    #expect(CivilDate.monthKey("2025-06-01T00:00:00.000Z") == "2025-06")
}

@Test func rejeitaLixoEFormatosFrouxos() {
    #expect(CivilDate.display("") == nil)
    #expect(CivilDate.display("abc") == nil)
    #expect(CivilDate.display("2025-1-1") == nil)
    #expect(CivilDate.display("2025-13-01") == nil)
    #expect(CivilDate.display("2025-00-10") == nil)
    #expect(CivilDate.display("2025-04-31") == nil)
    #expect(CivilDate.display("2025-06-01 00:00:00") == nil)
    #expect(CivilDate.display("2025/06/01") == nil)
}

@Test func monthKeyAceitaChaveYYYYMMComoEntreguePelaAPI() {
    #expect(CivilDate.monthKey("2026-01") == "2026-01")
    #expect(CivilDate.monthKey("2024-02") == "2024-02")
    #expect(CivilDate.monthKey("0001-01") == "0001-01") // ano > 0
}

@Test func monthKeyRejeitaChavesYYYYMMInvalidas() {
    #expect(CivilDate.monthKey("0000-01") == nil) // ano <= 0
    #expect(CivilDate.monthKey("2026-00") == nil)
    #expect(CivilDate.monthKey("2026-13") == nil)
    #expect(CivilDate.monthKey("2026-1") == nil)
    #expect(CivilDate.monthKey("2026/01") == nil)
    #expect(CivilDate.monthKey("2026-ab") == nil)
    #expect(CivilDate.monthKey("2026-011") == nil)
    #expect(CivilDate.monthKey("2026-01T00:00:00.000Z") == nil) // só YYYY-MM-DD...
}

@Test func displayNaoAceitaChaveYYYYMM() {
    #expect(CivilDate.display("2026-01") == nil)
    #expect(CivilDate.display("2024-02") == nil)
}

@Test func rejeitaInstantesQueNaoSaoMeiaNoiteUTCExata() {
    #expect(CivilDate.display("2025-06-01T03:00:00.000Z") == nil)
    #expect(CivilDate.display("2025-06-01T00:00:01.000Z") == nil)
    #expect(CivilDate.display("2025-06-01T00:00:00.001Z") == nil)
    #expect(CivilDate.display("2025-06-01T00:00:00Z") == nil) // sem ms
    #expect(CivilDate.display("2025-06-01t00:00:00.000Z") == nil) // t minúsculo
    #expect(CivilDate.display("2025-06-01T00:00:00.000-03:00") == nil) // offset
}

@Test func rejeitaAnoZeroECaracteresExtras() {
    #expect(CivilDate.display("0000-01-01") == nil)
    #expect(CivilDate.display("2026-01-01\u{0301}") == nil)
    #expect(CivilDate.display("1900-02-29") == nil)
    #expect(CivilDate.display("2000-02-29") == "29/02/2000")
}
