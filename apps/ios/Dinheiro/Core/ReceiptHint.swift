import Foundation

/// A dica nunca entra nos totais do extrato. Só o usuário identifica um recibo.
enum ReceiptHint {
    static func isExample(_ text: String) -> Bool {
        text.split(whereSeparator: { $0.isNewline }).contains {
            $0.trimmingCharacters(in: .whitespaces).uppercased() == "RECIBO FICTÍCIO"
        }
    }

    private static let currencies = Set(Locale.commonISOCurrencyCodes)

    static func total(_ text: String) -> String? {
        let normalized = text.uppercased()
        let lines = normalized.split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                line.contains(/\bTOTAL\b/) || line.hasPrefix("TOTAL") ||
                    line.contains("A PAGAR") || line.contains("VALOR FINAL") || line.contains("VALOR PAGO")
            }
        guard lines.count == 1, let match = lines[0].wholeMatch(
            of: /TOTAL:?[ \t]+(R\$|BRL|USD)[ \t]+([0-9]{1,12}[.,][0-9]{2})/
        ) else { return nil }
        let code = match.1 == "USD" ? "USD" : "BRL"
        let amount = String(match.2).replacing(".", with: ",")
        let other = normalized.replacing(/\bR\$/, with: "BRL")
        let tokens = other.split(whereSeparator: { !$0.isLetter })
        guard !other.unicodeScalars.contains(where: { $0.properties.generalCategory == .currencySymbol }),
              !tokens.contains(where: { $0 != code && currencies.contains(String($0)) }),
              EntryDraft.parseAmount(amount) != nil else { return nil }
        return code + " " + amount
    }
}
