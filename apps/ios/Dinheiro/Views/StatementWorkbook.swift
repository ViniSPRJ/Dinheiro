#if os(macOS)
import Foundation

/// Perfil de demonstração: uma única aba, 3 a 12 colunas, datas ISO em texto.
enum StatementWorkbook {
    private static let bad = WorkbookArchive.Problem.invalid

    static func csv(_ data: Data) throws -> String {
        let parts = try WorkbookArchive.files(data)
        let allowed: Set<String> = ["[Content_Types].xml", "_rels/.rels", "xl/workbook.xml",
            "xl/_rels/workbook.xml.rels", "xl/worksheets/sheet1.xml", "xl/sharedStrings.xml",
            "xl/styles.xml", "xl/theme/theme1.xml", "docProps/core.xml", "docProps/app.xml"]
        guard Set(parts.keys).isSubset(of: allowed) else { throw bad }
        var roots = [String: XMLElement]()
        for (path, bytes) in parts {
            try Task.checkCancellation()
            guard let xml = String(data: bytes, encoding: .utf8), !xml.utf8.contains(0),
                  !xml.contains("<!"), !xml.localizedCaseInsensitiveContains("macroEnabled"),
                  !xml.localizedCaseInsensitiveContains("vbaProject"),
                  !xml.contains("<?xml-stylesheet"),
                  let root = try XMLDocument(xmlString: xml, options: [.nodeLoadExternalEntitiesNever]).rootElement()
            else { throw bad }
            roots[path] = root
        }
        guard roots["[Content_Types].xml"]?.name == "Types",
              let book = roots["xl/workbook.xml"], book.name == "workbook",
              book.elements(forName: "definedNames").allSatisfy({ $0.childCount == 0 }),
              book.elements(forName: "externalReferences").isEmpty,
              let sheets = book.only("sheets"), sheets.nodes.count == 1,
              let sheet = sheets.only("sheet"), sheet.attr("state") ?? "visible" == "visible",
              let id = sheet.attr("r:id"),
              let page = roots["xl/worksheets/sheet1.xml"], page.name == "worksheet",
              page.elements(forName: "mergeCells").isEmpty,
              let table = page.only("sheetData"), (2...1001).contains(table.nodes.count) else { throw bad }
        for path in ["_rels/.rels", "xl/_rels/workbook.xml.rels"] {
            guard let rels = roots[path], rels.name == "Relationships" else { throw bad }
            var found = false
            for rel in rels.nodes {
                guard rel.name == "Relationship", rel.attr("TargetMode") == nil,
                      let target = rel.attr("Target"), let kind = rel.attr("Type"),
                      !target.contains(":"), !target.contains(".."), !target.hasPrefix("//") else { throw bad }
                if path == "_rels/.rels" && kind.hasSuffix("/officeDocument") {
                    guard !found, ["xl/workbook.xml", "/xl/workbook.xml"].contains(target) else { throw bad }
                    found = true
                } else if kind.hasSuffix("/worksheet") {
                    guard path != "_rels/.rels", !found, rel.attr("Id") == id,
                          ["worksheets/sheet1.xml", "/xl/worksheets/sheet1.xml"].contains(target) else { throw bad }
                    found = true
                } else if !["/styles","/sharedStrings","/theme","/extended-properties","/core-properties"].contains(where: { kind.hasSuffix($0) }) {
                    throw bad
                }
            }
            guard found else { throw bad }
        }
        for node in page.elements(forName: "cols").flatMap({ $0.nodes }) + page.elements(forName: "sheetFormatPr") {
            guard node.visible, node.attr("zeroHeight") == nil, node.positive("width"), node.positive("defaultRowHeight"), node.positive("defaultColWidth") else { throw bad }
        }
        let dictionary = try (roots["xl/sharedStrings.xml"]?.nodes ?? []).map { try literal($0) }
        var lines = [String]()
        let columns = Array("ABCDEFGHIJKL")
        let width = table.nodes[0].nodes.count
        guard (3...12).contains(width) else { throw bad }
        var numericColumn: Character?
        var length = 0
        for (index, row) in table.nodes.enumerated() {
            try Task.checkCancellation()
            guard row.name == "row", row.attr("r") == String(index + 1), row.visible,
                  row.positive("ht"), row.nodes.count == width else { throw bad }
            var values = [String]()
            for (column, cell) in zip(columns, row.nodes) {
                guard cell.name == "c", cell.attr("r") == String(column) + String(index + 1),
                      cell.nodes.count == 1, let child = cell.nodes.first else { throw bad }
                let value: String
                switch (cell.attr("t") ?? "n", child.name) {
                case ("inlineStr", "is"): value = try literal(child)
                case ("s", "v"):
                    guard let i = Int(child.stringValue ?? ""), dictionary.indices.contains(i),
                          child.nodes.isEmpty else { throw bad }
                    value = dictionary[i]
                case ("n", "v"):
                    guard column == numericColumn, index > 0, child.nodes.isEmpty, let number = child.stringValue,
                          number.wholeMatch(of: /-?[0-9]{1,12}(?:\.[0-9]{1,2})?/) != nil else { throw bad }
                    let parts = number.components(separatedBy: ".")
                    value = parts[0] + "," + (parts.count == 1 ? "00" : (parts[1] + "0").prefix(2).description)
                default: throw bad
                }
                values.append(value)
            }
            if index == 0 {
                let role = BankMapping.suggested(values).amount
                if columns.indices.contains(role) { numericColumn = columns[role] }
            }
            let line = values.joined(separator: ";")
            length += line.utf8.count + 1
            guard length <= 262144, line.utf8.count <= 2048 else { throw bad }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    private static func literal(_ container: XMLElement) throws -> String {
        guard container.nodes.count == 1, let text = container.only("t"), text.nodes.isEmpty,
              let value = text.stringValue, value.utf8.count <= 2048,
              value.rangeOfCharacter(from: .controlCharacters.union(CharacterSet(charactersIn: ";\""))) == nil,
              !value.trimmingCharacters(in: .whitespaces).hasPrefix("=") else { throw bad }
        return value
    }
}

private extension XMLElement {
    var nodes: [XMLElement] { (children ?? []).compactMap { $0 as? XMLElement } }
    func attr(_ key: String) -> String? { attribute(forName: key)?.stringValue }
    func positive(_ name: String) -> Bool {
        guard let raw = attr(name) else { return true }
        guard let value = Double(raw) else { return false }
        return value.isFinite && value > 0
    }
    var visible: Bool { ["0", "false"].contains(attr("hidden") ?? "0") }
    func only(_ key: String) -> XMLElement? {
        let elements = elements(forName: key)
        return elements.count == 1 ? elements.first : nil
    }
}
#endif
