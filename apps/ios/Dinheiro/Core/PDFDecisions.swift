import Foundation

/// Registra as decisões de conciliação de um PDF: para cada linha do extrato
/// revisado o usuário escolhe vincular a um candidato do razão, marcar como
/// distinto ou deixar pendente. Guarda apenas estado em memória; nada é
/// persistido nem enviado. As linhas são armazenadas sem copiar os buckets de
/// candidatos (copy-on-write do Swift).
struct PDFDecisions: Sendable {
    /// Decisão de uma linha.
    enum Choice: Equatable, Sendable {
        /// Sem decisão.
        case pending
        /// Vinculada ao lançamento do razão com este id.
        case linked(String)
        /// Distinta dos candidatos; aceita mesmo sem candidato.
        case distinct
    }

    /// Linhas na ordem do documento, com índices contíguos 0..<count.
    private let lines: [PDFReconciliation.Line]
    /// Decisão de cada linha, na mesma ordem de `lines`.
    private var choices: [Choice]
    /// Dono atual de cada id já vinculado: id → índice da linha.
    private var owners: [String: Int]

    /// Cria decisões para `lines`, começando tudo pendente. Exige índices
    /// contíguos 0..<count na ordem; qualquer falha lança
    /// `APIError.invalidResponse`.
    init(lines: [PDFReconciliation.Line]) throws {
        for (position, line) in lines.enumerated() where line.index != position {
            throw APIError.invalidResponse
        }
        self.lines = lines
        self.choices = Array(repeating: .pending, count: lines.count)
        self.owners = [:]
    }

    /// Decisão da linha `index`. Fora do intervalo responde `.pending`.
    func choice(for index: Int) -> Choice {
        guard choices.indices.contains(index) else { return .pending }
        return choices[index]
    }

    /// Índice da linha que possui o lançamento `entryID`, ou nil.
    func owner(of entryID: String) -> Int? {
        owners[entryID]
    }

    /// Linhas vinculadas a um lançamento do razão.
    var linkedCount: Int {
        var total = 0
        for choice in choices {
            if case .linked = choice { total += 1 }
        }
        return total
    }

    /// Linhas marcadas como distintas.
    var distinctCount: Int {
        var total = 0
        for choice in choices where choice == .distinct { total += 1 }
        return total
    }

    /// Linhas ainda sem decisão.
    var pendingCount: Int {
        var total = 0
        for choice in choices where choice == .pending { total += 1 }
        return total
    }

    /// Aplica `choice` à linha `index`, liberando um vínculo anterior.
    /// Valida tudo antes de gravar: qualquer falha lança
    /// `APIError.invalidResponse` sem alterar o estado.
    mutating func set(_ choice: Choice, for index: Int) throws {
        guard lines.indices.contains(index) else { throw APIError.invalidResponse }
        let line = lines[index]
        switch choice {
        case .pending, .distinct:
            break
        case .linked(let entryID):
            // Id não branco, presente entre os candidatos da linha e livre ou
            // já pertencente a esta linha.
            guard !entryID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  line.candidates.contains(where: { $0.id == entryID }),
                  owners[entryID] == nil || owners[entryID] == index
            else { throw APIError.invalidResponse }
        }
        // Válid: libera o vínculo anterior e grava a nova decisão.
        if case .linked(let anterior) = choices[index], owners[anterior] == index {
            owners[anterior] = nil
        }
        choices[index] = choice
        if case .linked(let novo) = choice {
            owners[novo] = index
        }
    }

    /// Volta todas as linhas para pendente e libera todos os vínculos.
    mutating func reset() {
        choices = Array(repeating: .pending, count: lines.count)
        owners = [:]
    }
}