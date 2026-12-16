import Foundation

/// Compara o extrato revisado com o razão exportado pelo servidor.
/// Gera apenas sugestões de revisão: nunca confirma nem exclui movimentos
/// automaticamente e nunca inventa identificadores ou valores.
enum PDFReconciliation {
    enum Status: Equatable, Sendable {
        case noMatch, candidate, ambiguous, differentDescription
    }

    struct Line: Sendable {
        let index: Int
        let status: Status
        let candidates: [WealthLedger.Entry]
    }

    /// Chave do índice: dia civil e valor assinado do movimento na conta.
    /// Débito entra negativo, crédito positivo já líquido de juros.
    private struct Key: Hashable {
        let day: String
        let amount: Decimal
    }

    /// Valida o histórico usado na conciliação de PDF: razão consistente,
    /// version com 64 dígitos hexadecimais minúsculas e asOf obrigatório em
    /// data civil ISO yyyy-MM-dd, sem timestamp. Qualquer falha lança
    /// APIError.invalidResponse.
    static func validatedHistory(_ ledger: WealthLedger) throws -> WealthLedger {
        _ = try ledger.validated()
        guard ledger.version.wholeMatch(of: /[a-f0-9]{64}/) != nil,
              let asOf = ledger.asOf,
              CivilDay(serverDate: asOf)?.iso == asOf
        else { throw APIError.invalidResponse }
        return ledger
    }

    /// Uma Line por linha revisada, na ordem original do documento.
    /// Lança APIError.invalidResponse quando o razão não é aproveitável:
    /// histórico inválido (ver validatedHistory), accountID vazio ou com
    /// espaços nas pontas, conta inexistente fora de CHECKING BRL ou um
    /// lançamento da conta com id vazio ou data inválida.
    static func compare(review: SantanderReview, ledger: WealthLedger, accountID: String) throws -> [Line] {
        _ = try Self.validatedHistory(ledger)
        guard !accountID.isEmpty,
              accountID == accountID.trimmingCharacters(in: .whitespacesAndNewlines),
              ledger.accounts.contains(where: { $0.id == accountID && $0.kind == "CHECKING" && $0.currency == "BRL" })
        else { throw APIError.invalidResponse }

        // Índice construído uma única vez por data civil e valor assinado,
        // em vez de varrer todas as entradas por linha. Entradas de outras
        // contas são ignoradas; nas da conta em análise, id vazio ou data
        // inválida invalidam o razão. Transferências internas contam nos
        // dois lados: débito cheio pela origem, crédito líquido de juros
        // pelo destino. A chave já codifica direção e valor exatos — débito é
        // sempre negativo e crédito não negativo — então o lookup não
        // precisa de filtro adicional.
        var index: [Key: [WealthLedger.Entry]] = [:]
        for entry in ledger.entries {
            let fromAccount = entry.from == accountID
            let toAccount = entry.to == accountID
            guard fromAccount || toAccount else { continue }
            guard !entry.id.isEmpty, let day = CivilDay(serverDate: entry.date) else {
                throw APIError.invalidResponse
            }
            if fromAccount {
                index[Key(day: day.iso, amount: -entry.amount.value), default: []].append(entry)
            }
            if toAccount {
                index[Key(day: day.iso, amount: entry.amount.value - entry.interest.value), default: []].append(entry)
            }
        }

        // Disputa pelo mesmo grupo de candidatos: duas linhas do PDF com a
        // mesma chave recebem exatamente os mesmos candidatos, então nenhuma
        // delas tem candidato exclusivo.
        var rowsByKey: [Key: Int] = [:]
        for row in review.rows {
            if let day = CivilDay(serverDate: row.date), row.amount != 0 {
                rowsByKey[Key(day: day.iso, amount: row.amount), default: 0] += 1
            }
        }

        var lines: [Line] = []
        lines.reserveCapacity(review.rows.count)
        for (position, row) in review.rows.enumerated() {
            guard let day = CivilDay(serverDate: row.date), row.amount != 0 else {
                lines.append(Line(index: position, status: .noMatch, candidates: []))
                continue
            }
            let key = Key(day: day.iso, amount: row.amount)
            // O buffer do bucket é compartilhado por copy-under-write: linhas
            // repetidas da mesma chave não copiam milhares de candidatos.
            let candidates = index[key] ?? []
            let status: Status
            if candidates.isEmpty {
                status = .noMatch
            } else if candidates.count > 1 || (rowsByKey[key] ?? 0) > 1 {
                status = .ambiguous
            } else {
                // Comparação só de descrição: trim e minúsculas, sem normalizar acentos.
                let description = row.description
                    .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let reference = candidates[0].description
                    .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                status = description == reference ? .candidate : .differentDescription
            }
            lines.append(Line(index: position, status: status, candidates: candidates))
        }
        return lines
    }
}