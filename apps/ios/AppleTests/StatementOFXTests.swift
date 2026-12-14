#if os(macOS)
import Foundation
import Testing
@testable import Dinheiro

private let ofxCredit = """
<STMTTRN>
<TRNTYPE>CREDIT</TRNTYPE><DTPOSTED>20261210</DTPOSTED>
<TRNAMT>20.00</TRNAMT><FITID>a1</FITID><NAME>Reembolso</NAME>
</STMTTRN>
"""

private func ofxBank(_ rows: String, account: String = "A", currency: String = "BRL") -> String {
    """
    <OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS>
    <CURDEF>\(currency)</CURDEF><BANKACCTFROM><ACCTID>\(account)</ACCTID></BANKACCTFROM>
    <BANKTRANLIST>\(rows)</BANKTRANLIST>
    </STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>
    """
}

@Test func ofxMantemIdentificadorParaDeduplicacao() throws {
    let xml = ofxBank(ofxCredit + ofxCredit)
    let csv = try StatementOFX.csv(xml)
    #expect(csv == "origem;conta;data;descricao;moeda;valor\na1;A;2026-12-10;Reembolso;BRL;20,00\na1;A;2026-12-10;Reembolso;BRL;20,00")
    let report = try StatementCSV.preview(csv, accounts: ["A": "BRL"])
    #expect(report.credits["BRL"] == 20)
    #expect(report.rows.last?.status == .duplicate)
    let prior = try StatementCSV.preview(csv, accounts: ["A": "BRL"], existing: csv)
    #expect(prior.credits.isEmpty)
}

@Test func ofxDebitoEmDolar() throws {
    let debit = ofxCredit.replacing("CREDIT", with: "DEBIT").replacing("20.00", with: "-12.50")
    let xml = ofxBank(debit, account: "C", currency: "USD")
    let csv = try StatementOFX.csv(xml)
    #expect(csv.hasSuffix("a1;C;2026-12-10;Reembolso;USD;-12,50"))
}

@Test func ofxRecusaConteudoAmbiguoOuExterno() {
    let xml = ofxBank(ofxCredit)
    let invalid = [
        "", ofxBank(""), xml + xml, "<!DOCTYPE OFX>" + xml,
        xml.replacing("Reembolso", with: "&externo;"),
        xml.replacing("Reembolso", with: "Reem;bolso"),
        xml.replacing("Reembolso", with: "=1+1"),
        xml.replacing("Reembolso", with: "A\nB"),
        xml.replacing("a1", with: ""),
        xml.replacing("a1", with: "1</FITID><FITID>2"),
        xml.replacing("20261210", with: "20260229"),
        xml.replacing("20.00", with: "-20.00"),
        xml.replacing("20.00", with: "0.00"),
        xml.replacing("20.00", with: "20.001"),
        xml.replacing("CREDIT", with: "DEBIT"),
        xml.replacing("CREDIT", with: "OTHER"),
        ofxBank(ofxCredit, account: "C"), ofxBank(ofxCredit, currency: "USD"),
        ofxBank(String(repeating: ofxCredit, count: 1001)),
        xml + String(repeating: " ", count: 256 * 1024)
    ]
    for item in invalid {
        #expect(throws: (any Error).self) { try StatementOFX.csv(item) }
    }
}
#endif
