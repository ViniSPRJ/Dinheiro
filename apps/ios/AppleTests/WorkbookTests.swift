#if os(macOS)
import Foundation
import Testing
import zlib
@testable import Dinheiro

// ZIP sem compressão, em memória. As variações de XML mantêm CRCs válidos.
private func storedWorkbook(_ parts: [(String, String)]) -> Data {
    func word(_ value: Int) -> Data {
        Data([UInt8(truncatingIfNeeded: value), UInt8(truncatingIfNeeded: value >> 8)])
    }
    func dword(_ value: Int) -> Data { word(value) + word(value >> 16) }

    var archive = Data()
    var directory = Data()
    for (path, xml) in parts {
        let offset = archive.count
        let name = Data(path.utf8)
        let bytes = Array(xml.utf8)
        let checksum = bytes.withUnsafeBufferPointer { crc32(0, $0.baseAddress, UInt32($0.count)) }
        var fields = word(20) + word(0) + word(0) + word(0) + word(33)
        fields += dword(Int(checksum)) + dword(bytes.count) + dword(bytes.count)
        fields += word(name.count) + word(0)
        archive += dword(0x04034b50) + fields + name
        archive.append(contentsOf: bytes)
        directory += dword(0x02014b50) + word(20) + fields
        directory += Data(repeating: 0, count: 10) + dword(offset) + name
    }
    let start = archive.count
    archive += directory + dword(0x06054b50) + dword(0)
    archive += word(parts.count) + word(parts.count)
    archive += dword(directory.count) + dword(start) + word(0)
    return archive
}

private func workbookFixture(state: String = "visible", formula: String = "", rowAttributes: String = "") -> Data {
    let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    let package = "http://schemas.openxmlformats.org/package/2006/relationships"
    func cells(_ values: [String], row: Int) -> String {
        zip("ABCDEF", values).map { column, value in
            #"<c r="\#(column)\#(row)" t="inlineStr"><is><t>\#(value)</t></is></c>"#
        }.joined()
    }
    let header = cells(["origem", "conta", "data", "descricao", "moeda", "valor"], row: 1)
    let entry = cells(["a2", "C", "2026-12-10", "Livro", "USD"], row: 2)
    return storedWorkbook([
        ("[Content_Types].xml", """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
          <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
        </Types>
        """),
        ("_rels/.rels", """
        <Relationships xmlns="\(package)">
          <Relationship Id="rId1" Type="\(rel)/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """),
        ("xl/workbook.xml", """
        <workbook xmlns="\(main)" xmlns:r="\(rel)">
          <sheets><sheet name="Extrato" sheetId="1" state="\(state)" r:id="rId1"/></sheets>
        </workbook>
        """),
        ("xl/_rels/workbook.xml.rels", """
        <Relationships xmlns="\(package)">
          <Relationship Id="rId1" Type="\(rel)/worksheet" Target="worksheets/sheet1.xml"/>
        </Relationships>
        """),
        ("xl/worksheets/sheet1.xml", """
        <worksheet xmlns="\(main)">
          <dimension ref="A1:F2"/>
          <sheetData>
            <row r="1">\(header)</row>
            <row r="2"\(rowAttributes)>\(entry)<c r="F2" t="n">\(formula)<v>-12.5</v></c></row>
          </sheetData>
        </worksheet>
        """)
    ])
}

@Test func workbookConvertsNumericDebitToStatement() throws {
    let csv = try StatementWorkbook.csv(workbookFixture())
    #expect(csv.split(separator: "\n") == ["origem;conta;data;descricao;moeda;valor", "a2;C;2026-12-10;Livro;USD;-12,50"])
    let report = try StatementCSV.preview(csv, accounts: ["C": "USD"])
    #expect(report.rows.first?.status == .accepted)
    #expect(report.debits["USD"] == Decimal(125) / 10)
    #expect(report.credits.isEmpty)
}

@Test func workbookRejectsFormulaEvenWithCachedValue() {
    let data = workbookFixture(formula: "<f>-25/2</f>")
    #expect(throws: (any Error).self) { try StatementWorkbook.csv(data) }
}

@Test(arguments: ["hidden", "veryHidden"])
func workbookRejectsHiddenSheet(state: String) {
    let data = workbookFixture(state: state)
    #expect(throws: (any Error).self) { try StatementWorkbook.csv(data) }
}

@Test(arguments: ["0", "0.0", "0.00"])
func workbookRejectsZeroHeight(_ height: String) {
    let data = workbookFixture(rowAttributes: #" ht="\#(height)""#)
    #expect(throws: (any Error).self) { try StatementWorkbook.csv(data) }
}

@Test func workbookRejectsHiddenRow() {
    let data = workbookFixture(rowAttributes: #" hidden="1""#)
    #expect(throws: (any Error).self) { try StatementWorkbook.csv(data) }
}

@Test func workbookRejectsInvalidArchive() throws {
    var data = workbookFixture()
    #expect(throws: (any Error).self) { try StatementWorkbook.csv(Data(data.dropLast())) }
    let range = try #require(data.range(of: Data("Livro".utf8)))
    data[range.lowerBound] = 0x4D // Texto continua válido, CRC diverge.
    #expect(throws: (any Error).self) { try StatementWorkbook.csv(data) }
}
#endif
