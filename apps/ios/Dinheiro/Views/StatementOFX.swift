#if os(macOS)
import Foundation

/// Perfil sintético fechado de extrato bancário. Sem SGML, atributos, DTD,
/// entidades, referências externas ou campos opcionais ignorados.
enum StatementOFX {
    enum Problem: LocalizedError, Equatable {
        case invalid, account, transaction, limit

        var errorDescription: String? {
            switch self {
            case .invalid: return "Confira a estrutura do OFX XML. Use apenas campos simples, sem entidades."
            case .account: return "Confira a conta e a moeda do OFX. Use A em BRL ou C em USD."
            case .transaction: return "Confira data, identificador, descrição e sinal de cada transação OFX."
            case .limit: return "Use um OFX de até 256 KiB com no máximo 1.000 transações."
            }
        }
    }

    // Consome apenas a gramática abaixo, sem abrir um resolvedor XML.
    private struct Reader {
        var rest: Substring

        mutating func take(_ token: String) -> Bool {
            rest = rest.drop(while: { $0 == " " || $0 == "\t" || $0 == "\r" || $0 == "\n" || $0 == "\r\n" })
            guard rest.hasPrefix(token) else { return false }
            rest = rest.dropFirst(token.count)
            return true
        }

        mutating func expect(_ token: String) throws {
            guard take(token) else { throw Problem.invalid }
        }

        mutating func field(_ key: String) throws -> String {
            try expect("<\(key)>")
            let value = rest.prefix(while: { $0 != "<" })
            guard !value.isEmpty, value.utf8.count <= 2048,
                  String(value).rangeOfCharacter(from: .controlCharacters) == nil,
                  !value.unicodeScalars.contains(where: { "<>;\"".unicodeScalars.contains($0) || $0.value == 0xFFFE || $0.value == 0xFFFF }) else {
                throw Problem.invalid
            }
            rest = rest[value.endIndex...]
            try expect("</\(key)>")
            return String(value)
        }
    }

    static func csv(_ text: String) throws -> String {
        guard text.utf8.count <= 256 * 1024 else { throw Problem.limit }
        guard !text.unicodeScalars.contains("&"),
              !text.contains("<!"), !text.utf8.contains(0) else { throw Problem.invalid }
        var reader = Reader(rest: text.hasPrefix("\u{FEFF}") ? text.dropFirst() : text[...])
        _ = reader.take("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        let envelope = ["OFX", "BANKMSGSRSV1", "STMTTRNRS", "STMTRS"]
        for tag in envelope { try reader.expect("<\(tag)>") }
        let currency = try reader.field("CURDEF")
        try reader.expect("<BANKACCTFROM>")
        let account = try reader.field("ACCTID")
        try reader.expect("</BANKACCTFROM>")
        guard (account == "A" && currency == "BRL") || (account == "C" && currency == "USD") else {
            throw Problem.account
        }
        try reader.expect("<BANKTRANLIST>")
        var lines = ["origem;conta;data;descricao;moeda;valor"]
        while reader.take("<STMTTRN>") {
            guard lines.count <= 1000 else { throw Problem.limit }
            let type = try reader.field("TRNTYPE")
            let posted = try reader.field("DTPOSTED")
            let amount = try reader.field("TRNAMT")
            let id = try reader.field("FITID")
            let name = try reader.field("NAME")
            try reader.expect("</STMTTRN>")
            guard posted.wholeMatch(of: /[0-9]{8}/) != nil,
                  id.wholeMatch(of: /[a-zA-Z0-9_.:][a-zA-Z0-9_.:-]{0,99}/) != nil,
                  amount.wholeMatch(of: /-?[0-9]{1,12}\.[0-9]{2}/) != nil,
                  type == (amount.hasPrefix("-") ? "DEBIT" : "CREDIT"),
                  EntryDraft.isValidDescription(name),
                  !["=", "+", "-", "@", "`"].contains(where: { name.utf8.starts(with: $0.utf8) }) else {
                throw Problem.transaction
            }
            let date = "\(posted.prefix(4))-\(posted.dropFirst(4).prefix(2))-\(posted.suffix(2))"
            let value = amount.replacing(".", with: ",")
            guard EntryDraft.isCivilDate(date),
                  EntryDraft.parseAmount(value.replacing("-", with: "")) != nil else { throw Problem.transaction }
            lines.append([id, account, date, name, currency, value].joined(separator: ";"))
        }
        try reader.expect("</BANKTRANLIST>")
        for tag in envelope.reversed() { try reader.expect("</\(tag)>") }
        guard lines.count > 1, reader.rest.allSatisfy({ $0.isWhitespace }) else { throw Problem.invalid }
        return lines.joined(separator: "\n")
    }
}
#endif
