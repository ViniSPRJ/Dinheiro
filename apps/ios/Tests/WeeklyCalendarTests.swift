import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif
// Contrato: WeeklyHistory decodifica rateCalendar opcional. Fechamento em dia
// não útil exige a taxa do dia útil anterior com calendário BR-2026-v1: domingo
// 2026-02-01 usa 2026-01-30; Carnaval 2026-02-17 usa 2026-02-13. validated()
// lança e change fica nil com versão ausente/inválida, publicação antiga, data
// futura, domingo com taxa de domingo, dia útil com taxa anterior e anterior
// fora de 2026. Dia útil com taxa exata segue válido sem calendário; sem taxa
// nem calendário os saldos ficam preservados.
private func fonte(_ id: String, _ moeda: String, _ valor: String) -> String {
    "{\"id\":\"\(id)\",\"kind\":\"asset\",\"currency\":\"\(moeda)\",\"version\":\"v1\",\"asOf\":\"2025-12-01\",\"validThrough\":\"2026-12-31\",\"amount\":\"\(valor)\"}"
}
private func ptax(_ rate: String, _ data: String, versao: String? = "q1", calendario: Bool = true) -> String {
    var p = "\"rate\":\"\(rate)\",\"rateDate\":\"\(data)\""
    if let versao { p += ",\"rateVersion\":\"\(versao)\"" }
    if calendario { p += ",\"rateCalendar\":\"BR-2026-v1\"" }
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
private let antesUtil = lado("2026-01-23", "1000.00", ptax("5.00", "2026-01-23", calendario: false), cashAntes)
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
    let antes = lado("2025-12-31", "1000.00", ptax("5.20", "2025-12-31", calendario: false), cashAntes)
    let depois = lado("2026-01-01", "900.00", ptax("5.20", "2025-12-31"), cashDepois)
    let model = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(antes, depois)).validated()
    #expect(model.change(currency: "USD")?.fx == 0)
}

@Test func ptaxNaoExtrapolaCalendarioNemAceitaDuasTaxasParaUmaPublicacao() throws {
    let start = lado("2026-01-30", "1000.00", ptax("5.00", "2026-01-30"), cashAntes)
    let quote = ptax("5.00", "2026-01-30")
    for invalid in [ptax("5.01", "2026-01-30"), ptax("5.00", "2026-01-30", calendario: false),
                    quote.replacing("BR-2026-v1", with: "BR-2026-v9")] {
        let end = lado("2026-02-01", "900.00", invalid, cashDepois)
        let model = try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(start, end))
        #expect(throws: Error.self) { try model.validated() }
        #expect(model.change(currency: "BRL") == nil)
    }
    let previous = lado("2025-12-19", "1000.00", "", cashAntes)
    let outside = lado("2025-12-21", "900.00", ptax("5.00", "2025-12-19"), cashDepois)
    falhaEsperada { try JSONDecoder().decode(WeeklyHistory.self, from: exemplo(previous, outside)).validated() }
}
@Test func exataDiaUtilSemCalendarioValida() throws {
    // Sexta 2026-01-30 com a taxa exata do dia segue válida sem rateCalendar.
    let depois = lado("2026-01-30", "900.00", ptax("5.20", "2026-01-30", calendario: false), cashDepois)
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
