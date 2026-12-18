import Foundation

/// Importação integral de um PDF Santander já revisado.
///
/// Cada linha do documento precisa estar explicada antes do envio: vinculada
/// manualmente a um candidato ainda válido e exclusivo do razão (`.linked`,
/// que não entra no lote) ou declarada explicitamente no manifesto como nova.
/// O manifesto não tem cabeçalho e traz uma nova por linha, no formato
/// `numeroDaLinha1Based;AAAA-MM-DD;valorAssinadoComPontoDuasCasas;ID`, com
/// quebras LF ou CRLF e última quebra opcional, sem espaços, zeros à esquerda,
/// "+" ou ambiguidades, limitado a 32768 bytes. Toda linha pendente ou
/// distinta precisa constar no manifesto; índice, data ISO e valor canônico
/// conferem exatamente com a revisão, o ID é fornecido (nunca gerado) e são
/// rejeitados omissão, sobra, repetição, linha vinculada no manifesto,
/// duplicidade interna entre novas, conta inválida, zero ou mais de 200
/// novas. Os vínculos são recomparados, as manifestadas viram `.distinct` em
/// uma cópia das decisões — a tela nunca é mutada — e `PDFImport.make` faz a
/// validação final, a duplicidade e a ordem do lote. Qualquer falha lança
/// `APIError.invalidResponse`.
enum PDFCompleteImport {
    /// Tamanho máximo do manifesto em bytes UTF-8.
    private static let byteLimit = 32_768

    /// Nova declarada no manifesto, já conferida com a revisão.
    private struct Entry {
        let index: Int
        let date: String
        let amount: String
        let sourceID: String
    }

    static func make(review: SantanderReview, decisions: PDFDecisions, ledger: WealthLedger,
                     accountID: String, manifest: String) throws -> BankImportDraft {
        guard manifest.utf8.count <= byteLimit else { throw APIError.invalidResponse }
        let entries = try parse(manifest)
        guard (1...200).contains(entries.count) else { throw APIError.invalidResponse }

        // Recomparação com o razão atual: também valida histórico e conta.
        let lines = try PDFReconciliation.compare(review: review, ledger: ledger, accountID: accountID)
        guard lines.count == review.rows.count,
              decisions.linkedCount + decisions.distinctCount + decisions.pendingCount == lines.count
        else { throw APIError.invalidResponse }

        // Cada manifestada: índice da revisão, número sem repetição, ID único
        // e campos exatos da linha revisada. Linha vinculada no manifesto é
        // rejeitada no switch de vínculos abaixo.
        var declared: [Int: Entry] = [:]
        var usedIDs = Set<String>()
        for entry in entries {
            guard review.rows.indices.contains(entry.index),
                  declared[entry.index] == nil,
                  usedIDs.insert(entry.sourceID).inserted else {
                throw APIError.invalidResponse
            }
            let row = review.rows[entry.index]
            guard entry.date.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil,
                  CivilDay(serverDate: entry.date)?.iso == entry.date,
                  entry.date == row.date,
                  entry.amount.wholeMatch(of: /-?(0|[1-9][0-9]{0,11})\.[0-9]{2}/) != nil,
                  PDFImport.amountText(row.amount) == entry.amount,
                  entry.sourceID.wholeMatch(of: /[a-zA-Z0-9_.:-]{1,100}/) != nil else {
                throw APIError.invalidResponse
            }
            declared[entry.index] = entry
        }

        // Omissão e recomparação dos vínculos: quem está vinculado continua
        // dono exclusivo de um candidato que ainda pertence à linha e não
        // consta no manifesto; quem está pendente ou distinto precisa estar
        // no manifesto.
        var usedLinks = Set<String>()
        for index in review.rows.indices {
            switch decisions.choice(for: index) {
            case .pending, .distinct:
                guard declared[index] != nil else { throw APIError.invalidResponse }
            case .linked(let entryID):
                guard declared[index] == nil,
                      lines[index].candidates.contains(where: { $0.id == entryID }),
                      decisions.owner(of: entryID) == index,
                      usedLinks.insert(entryID).inserted else {
                    throw APIError.invalidResponse
                }
            }
        }

        // Cópia das decisões com as manifestadas marcadas `.distinct`; as
        // decisões da tela não são tocadas.
        var revised = decisions
        for index in declared.keys {
            try revised.set(.distinct, for: index)
        }
        let sourceIDs = Dictionary(uniqueKeysWithValues: declared.map { ($0.key, $0.value.sourceID) })
        return try PDFImport.make(review: review, decisions: revised, ledger: ledger,
                                  accountID: accountID, sourceIDs: sourceIDs)
    }

    /// Divide o manifesto sem cabeçalho em novas. Normaliza CRLF para LF e
    /// rejeita CR isolado; aceita uma quebra final opcional. Cada linha é
    /// exatamente quatro campos não vazios separados por ponto e vírgula.
    /// Qualquer desvio lança `APIError.invalidResponse`.
    private static func parse(_ manifest: String) throws -> [Entry] {
        let normalized = manifest.replacingOccurrences(of: "\r\n", with: "\n")
        guard !normalized.contains("\r") else { throw APIError.invalidResponse }
        var body = Substring(normalized)
        if body.hasSuffix("\n") { body = body.dropLast() }
        guard !body.isEmpty else { throw APIError.invalidResponse }
        var entries: [Entry] = []
        for raw in body.split(separator: "\n", omittingEmptySubsequences: false) {
            guard !raw.isEmpty else { throw APIError.invalidResponse }
            let fields = raw.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 4, fields.allSatisfy({ !$0.isEmpty }) else { throw APIError.invalidResponse }
            guard fields[0].wholeMatch(of: /[1-9][0-9]*/) != nil,
                  let number = Int(fields[0]), number >= 1 else {
                throw APIError.invalidResponse
            }
            entries.append(Entry(index: number - 1, date: fields[1], amount: fields[2], sourceID: fields[3]))
        }
        return entries
    }
}