import Foundation

/// Converte escolhas revisadas de um PDF em um rascunho de importação explícito.
///
/// Entram no lote apenas as linhas marcadas `.distinct` e confirmadas `.noMatch`
/// na comparação refeita, sem coincidência interna, com ID explícito único e data
/// até o corte do ledger. As demais linhas são ignoradas: o lote é parcial e só o
/// que foi escolhido entra, com o valor decimal exato do documento.
enum PDFImport {
    static func make(review: SantanderReview, decisions: PDFDecisions, ledger: WealthLedger,
                     accountID: String, sourceIDs: [Int: String]) throws -> BankImportDraft {
        guard ledger.coverageReady == true, !sourceIDs.isEmpty, (1...200).contains(sourceIDs.count) else {
            throw APIError.invalidResponse
        }
        let lines: [PDFReconciliation.Line]
        do {
            _ = try PDFReconciliation.validatedHistory(ledger)
            lines = try PDFReconciliation.compare(review: review, ledger: ledger, accountID: accountID)
        } catch {
            throw APIError.invalidResponse
        }
        guard let asOf = ledger.asOf else { throw APIError.invalidResponse }
        let noMatch = Set(lines.filter { $0.status == .noMatch }.map(\.index))
        var usedIDs = Set<String>()
        var rows: [BankImportRow] = []
        for (index, sourceID) in sourceIDs.sorted(by: { $0.key < $1.key }) {
            guard review.rows.indices.contains(index),
                  decisions.choice(for: index) == .distinct,
                  !review.possibleDuplicates.contains(index),
                  sourceID.wholeMatch(of: /[a-zA-Z0-9_.:-]{1,100}/) != nil,
                  usedIDs.insert(sourceID).inserted,
                  noMatch.contains(index) else {
                throw APIError.invalidResponse
            }
            let row = review.rows[index]
            guard let day = CivilDay(serverDate: row.date), day.iso <= asOf,
                  let amount = amountText(row.amount),
                  validDescription(row.description) else {
                throw APIError.invalidResponse
            }
            rows.append(.init(sourceId: sourceID, date: day.iso, description: row.description, amount: amount))
        }
        var draft = BankImportDraft(source: "santander-pdf-test", accountId: accountID,
                                    currency: "BRL", rows: rows)
        draft.pdfVersion = ledger.version
        return draft
    }

    /// Decimal exato assinado em string com ponto e duas casas, até 12 inteiros, não zero.
    /// O limite é conferido antes de multiplicar por 100; os centavos exatos saem de
    /// `NSDecimalRound`, no mesmo padrão dos demais validadores monetários do núcleo.
    private static func amountText(_ amount: Decimal) -> String? {
        guard amount.isFinite, amount != 0, abs(amount) < 10_000_000_000_000 else { return nil }
        var exact = amount, rounded = Decimal()
        NSDecimalRound(&rounded, &exact, 2, .plain)
        guard rounded == amount else { return nil }
        let cents = NSDecimalNumber(decimal: amount * 100).int64Value
        let negative = cents < 0
        let magnitude = negative ? -cents : cents
        let text = String(format: "%@%lld.%02lld", negative ? "-" : "", magnitude / 100, magnitude % 100)
        guard text != "0.00", text != "-0.00",
              text.wholeMatch(of: /-?[0-9]{1,12}\.[0-9]{2}/) != nil else { return nil }
        return text
    }

    /// Mesmas regras do controlador de importação da API para `description`.
    private static func validDescription(_ raw: String) -> Bool {
        guard !raw.isEmpty, raw.utf16.count <= 500 else { return false }
        let whitespace = CharacterSet.whitespacesAndNewlines
        guard !raw.trimmingCharacters(in: whitespace).isEmpty else { return false }
        guard !raw.unicodeScalars.contains(where: { $0.value <= 0x1f || $0.value == 0x7f }) else { return false }
        if let first = raw.unicodeScalars.first(where: { !whitespace.contains($0) }),
           "=+@-".unicodeScalars.contains(first) {
            return false
        }
        return true
    }
}