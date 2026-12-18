import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Publicações anteriores exigem o calendário da data de fechamento.
// Respostas legadas sem calendário só comprovam uma publicação exata.
private let historico = "BR-1994-2025-v1"
private func fonte(_ id: String, _ moeda: String, _ valor: String) -> String {
    "{\"id\":\"\(id)\",\"kind\":\"asset\",\"currency\":\"\(moeda)\",\"version\":\"v1\",\"asOf\":\"1994-07-01\",\"validThrough\":\"2028-01-31\",\"amount\":\"\(valor)\"}"
}
private func ptax(_ rate: String, _ data: String, versao: String? = "q1", calendario: String? = "BR-2026-v1") -> String {
    var p = "\"rate\":\"\(rate)\",\"rateDate\":\"\(data)\""
    if let versao { p += ",\"rateVersion\":\"\(versao)\"" }
    if let calendario { p += ",\"rateCalendar\":\"\(calendario)\"" }
    return p
}
private func lado(_ date: String, _ brl: String, _ p: String, _ fontes: [String]) -> String {
    var c = ["\"date\":\"\(date)\"", "\"version\":\"v1\"", "\"referenceVersion\":\"r1\"", "\"brl\":\"\(brl)\"", "\"usd\":\"0.00\""]
    if !p.isEmpty { c.append(p) }
    c.append("\"sources\":[" + fontes.joined(separator: ",") + "]")
    return "{" + c.joined(separator: ",") + "}"
}
private let cashAntes = [fonte("cash", "BRL", "1000.00")]
private let cashDepois = [fonte("cash", "BRL", "900.00")]
private let antesUtil = lado("2026-01-23", "1000.00", ptax("5.00", "2026-01-23", calendario: nil), cashAntes)
private func exemplo(_ antes: String, _ depois: String) -> Data {
    Data("{\"before\":\(antes),\"after\":\(depois)}".utf8)
}
private func falhaEsperada(_ f: () throws -> Any) { do { _ = try f(); Issue.record("esperava falha") } catch { } }
@Test func domingoComTaxaDeSextaValida() throws {
    // Domingo 2026-02-01 com a taxa de sexta 2026-01-30 e calendário: valida e converte.
    let depois = lado("2026-02-01", "900.00", ptax("5.20", "2026-01-30"), cashDepois)
    let h = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(antesUtil, depois))
    _ = try h.validated()
    #expect(h.change(currency: "BRL") != nil)
}
@Test func carnavalComTaxaDeSextaValida() throws {
    // Carnaval 2026-02-17 (terça) usa a taxa de sexta 2026-02-13.
    let depois = lado("2026-02-17", "900.00", ptax("5.20", "2026-02-13"), cashDepois)
    let h = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(antesUtil, depois))
    _ = try h.validated()
    #expect(h.change(currency: "BRL") != nil)
}
@Test func versaoTaxaAnteriorAusenteOuInvalida() {
    // Sem rateVersion e com rateVersion fora do formato: a taxa anterior não vale.
    let semVersao = lado("2026-02-01", "900.00", ptax("5.20", "2026-01-30", versao: nil), cashDepois)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(antesUtil, semVersao)).validated() }
    let invalida = lado("2026-02-01", "900.00", ptax("5.20", "2026-01-30", versao: "q1!"), cashDepois)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(antesUtil, invalida)).validated() }
}
@Test func publicacaoAntigaDemaisRecusada() {
    // Quarta 2026-01-28 é antiga para o domingo: a publicação esperada é a de sexta.
    let antiga = lado("2026-02-01", "900.00", ptax("5.20", "2026-01-28"), cashDepois)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(antesUtil, antiga)).validated() }
}
@Test func dataFuturaRecusada() {
    // Segunda 2026-02-02 é futura para o fechamento de domingo 2026-02-01.
    let futura = lado("2026-02-01", "900.00", ptax("5.20", "2026-02-02"), cashDepois)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(antesUtil, futura)).validated() }
}
@Test func domingoComTaxaDeDomingoRecusado() {
    // Domingo não publica taxa: a taxa de domingo não serve ao fechamento de domingo.
    let domingo = lado("2026-02-01", "900.00", ptax("5.20", "2026-02-01"), cashDepois)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(antesUtil, domingo)).validated() }
}
@Test func diaUtilComTaxaAnteriorRecusado() {
    // Segunda 2026-02-02 exige a taxa exata do dia; a de sexta não serve.
    let depois = lado("2026-02-02", "900.00", ptax("5.20", "2026-01-30"), cashDepois)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(antesUtil, depois)).validated() }
}
@Test func ptaxAnoNovoUsaUltimaPublicacaoConfirmada() throws {
    let antes = lado("2025-12-31", "1000.00", ptax("5.20", "2025-12-31", calendario: nil), cashAntes)
    let depois = lado("2026-01-01", "900.00", ptax("5.20", "2025-12-31"), cashDepois)
    let model = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(antes, depois)).validated()
    #expect(model.change(currency: "USD")?.fx == 0)
}

@Test func ptaxNaoExtrapolaCalendarioNemAceitaDuasTaxasParaUmaPublicacao() throws {
    let start = lado("2026-01-30", "1000.00", ptax("5.00", "2026-01-30"), cashAntes)
    let quote = ptax("5.00", "2026-01-30")
    for invalid in [ptax("5.01", "2026-01-30"), ptax("5.00", "2026-01-30", calendario: nil),
                    quote.replacing("BR-2026-v1", with: "BR-2026-v9")] {
        let end = lado("2026-02-01", "900.00", invalid, cashDepois)
        let model = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(start, end))
        #expect(throws: Error.self) { try model.validated() }
        #expect(model.change(currency: "BRL") == nil)
    }
}

private func fechamentoHistorico(_ date: String, _ publication: String, calendar: String?) throws -> WeeklyHistory {
    let start = lado("1994-07-01", "1000.00", ptax("1.00", "1994-07-01", calendario: historico), cashAntes)
    let end = lado(date, "900.00", ptax("5.00", publication, calendario: calendar), cashDepois)
    return try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(start, end))
}

@Test func ptaxHistoricaAceitaPublicacaoDeSextaNoDomingo() throws {
    let history = try fechamentoHistorico("2025-12-21", "2025-12-19", calendar: historico).validated()
    #expect(history.after.expectedRateDate == "2025-12-19")
    #expect(history.change(currency: "USD")?.after == 180)
}

@Test func ptaxHistoricaExigeVersaoEPublicacaoCorretas() throws {
    let invalid: [(String, String, String?)] = [
        ("2025-12-21", "2025-12-19", "BR-2026-v1"),
        ("2025-12-21", "2025-12-19", nil),
        ("2025-12-21", "2025-12-18", historico),
        ("2025-12-21", "2025-12-21", historico),
        ("2025-12-22", "2025-12-19", historico)
    ]
    for (date, publication, calendar) in invalid {
        let history = try fechamentoHistorico(date, publication, calendar: calendar)
        #expect(throws: Error.self) { try history.validated() }
        #expect(history.change(currency: "USD") == nil)
    }
}

@Test func ptaxHistoricaAceitaExataLegada() throws {
    let history = try fechamentoHistorico("2025-12-19", "2025-12-19", calendar: nil).validated()
    #expect(history.change(currency: "USD")?.after == 180)
}

@Test func ptaxForaDeCoberturaExigeExataSemCalendario() throws {
    let date = "2028-01-03"
    let exact = try fechamentoHistorico(date, date, calendar: nil).validated()
    #expect(exact.change(currency: "USD")?.after == 180)
    for calendar in [historico, "BR-2026-v1", "BR-2027-v1"] {
        let model = try fechamentoHistorico(date, date, calendar: calendar)
        #expect(throws: Error.self) { try model.validated() }
    }
    let stale = try fechamentoHistorico(date, "2027-12-31", calendar: nil)
    #expect(throws: Error.self) { try stale.validated() }
}

@Test func ptaxBR2027ViraAnoEFeriados() throws {
    for (date, expected) in [("2027-01-01", "2026-12-31"), ("2027-01-03", "2026-12-31"),
                             ("2027-02-09", "2027-02-05"), ("2027-02-10", "2027-02-10"),
                             ("2027-03-28", "2027-03-25"), ("2027-05-27", "2027-05-26"),
                             ("2027-11-15", "2027-11-12"), ("2027-12-26", "2027-12-24"),
                             ("2027-12-31", "2027-12-31")] {
        #expect(PTAXCalendar.version(for: date) == "BR-2027-v1")
        #expect(PTAXCalendar.expected(date) == expected)
    }
    #expect(PTAXCalendar.version(for: "2026-12-31") == "BR-2026-v1")
    #expect(PTAXCalendar.version(for: "2028-01-01") == nil)
    #expect(PTAXCalendar.expected("2028-01-03") == "2028-01-03")
}

@Test func ptaxBR2027ValidaNaVirada() throws {
    let ok = try fechamentoHistorico("2027-01-01", "2026-12-31", calendar: "BR-2027-v1").validated()
    #expect(ok.after.expectedRateDate == "2026-12-31")
    for (date, publication, calendar) in [("2027-01-01", "2026-12-31", "BR-2026-v1"),
                                          ("2027-02-09", "2027-02-05", "BR-2026-v1"),
                                          ("2027-02-09", "2027-02-09", "BR-2027-v1")] {
        let history = try fechamentoHistorico(date, publication, calendar: calendar)
        #expect(throws: Error.self) { try history.validated() }
    }
}

@Test func exataDiaUtilSemCalendarioValida() throws {
    // Sexta 2026-01-30 com a taxa exata do dia segue válida sem rateCalendar.
    let depois = lado("2026-01-30", "900.00", ptax("5.20", "2026-01-30", calendario: nil), cashDepois)
    let h = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(antesUtil, depois))
    _ = try h.validated()
    #expect(h.change(currency: "BRL") != nil)
}
@Test func semTaxaSemCalendarioPreservaSaldos() throws {
    // Sem rate nem rateCalendar em nenhum lado: validação passa e os saldos ficam.
    let antes = lado("2026-01-23", "1000.00", "", cashAntes)
    let h = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(antes, lado("2026-02-01", "900.00", "", cashDepois)))
    _ = try h.validated()
    #expect(h.change(currency: "BRL") == nil)
}

@Test func historicoPTAXRespeitaLimitesELacunasDoOlinda() {
    for date in ["1996-01-11", "1996-04-10", "1997-08-28"] {
        #expect(PTAXCalendar.expected(date) == date)
    }
    #expect(PTAXCalendar.version(for: "1994-06-30") == nil)
    #expect(PTAXCalendar.expected("1994-07-03") == "1994-07-01")
    #expect(PTAXCalendar.expected("2025-03-04") == "2025-02-28")
    #expect(PTAXCalendar.expected("2024-11-20") == "2024-11-19")
    #expect(PTAXCalendar.expected("2023-11-20") == "2023-11-20")
}

#if canImport(CryptoKit)
import CryptoKit

@Test func ptaxArquivoCompletoConfereComSGS1() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    var date = try #require(calendar.date(from: DateComponents(year: 1994, month: 7, day: 1)))
    var hash = SHA256()
    for _ in 0..<11_507 {
        let civil = try #require(CivilDay(date: date, calendar: calendar))
        let publication = PTAXCalendar.expected(civil.iso)
        hash.update(data: Data((publication + "\n").utf8))
        date = try #require(calendar.date(byAdding: .day, value: 1, to: date))
    }
    let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
    #expect(digest == "8eca62b35eeebc6d074b89265ed6a16b782fdcaf743d451f1a9180dc2855fc9a")
}

@Test func ptaxBR2027ConfereTodosOs365Dias() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    var date = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1)))
    var hash = SHA256()
    var scheduled = 0
    for _ in 0..<365 {
        let civil = try #require(CivilDay(date: date, calendar: calendar))
        let publication = PTAXCalendar.expected(civil.iso)
        #expect(PTAXCalendar.version(for: civil.iso) == "BR-2027-v1")
        if publication == civil.iso { scheduled += 1 }
        hash.update(data: Data((publication + "\n").utf8))
        date = try #require(calendar.date(byAdding: .day, value: 1, to: date))
    }
    let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
    #expect(scheduled == 251)
    #expect(digest == "e1af5367ab2b57401dbd14a2d912239f66e914aa00ea05e226dc65e40f54c6ac")
}
#endif
