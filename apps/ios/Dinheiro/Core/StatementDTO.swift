import Foundation

/// Extrato paginado. Cada entrada associa tipo, status e conta à moeda
/// comprovada por `currency(in:)` — nunca inferida da ausência.
struct StatementDTO: Decodable, Sendable {
    struct Entry: Decodable, Identifiable, Sendable {
        let id, description, date, type, status: String
        let accountId, transferFromId, transferToId: String?
        let amount: Money

        func currency(in currencies: [String: String]) -> String? {
            func code(_ id: String?) -> String? {
                guard let id, let value = currencies[id], value.wholeMatch(of: /[A-Z]{3}/) != nil else { return nil }
                return value
            }
            if type == "TRANSFER" {
                guard let from = code(transferFromId), from == code(transferToId) else { return nil }
                return from
            }
            return code(accountId)
        }
    }

    struct Pagination: Decodable, Sendable {
        let page, limit, total, totalPages: Int
    }

    let transactions: [Entry]
    let pagination: Pagination
}

/// Estado puro de paginação do extrato, sem dependência de rede ou UI.
/// O identificador da última solicitação permite descartar respostas
/// que chegaram depois de uma solicitação mais recente.
struct StatementPageState: Sendable {
    let page: Int
    let totalPages: Int
    let total: Int
    let entries: [StatementDTO.Entry]
    private(set) var lastRequestId: UUID?

    init(page: Int = 1, totalPages: Int = 1, total: Int = 0,
         entries: [StatementDTO.Entry] = [], lastRequestId: UUID? = nil) {
        self.page = page
        self.totalPages = totalPages
        self.total = total
        self.entries = entries
        self.lastRequestId = lastRequestId
    }

    /// Estado vazio, para extrato sem registros.
    static let empty = StatementPageState()

    /// Cria um identificador único ao iniciar uma nova solicitação de página.
    mutating func requesting(_ page: Int) -> (id: UUID, page: Int) {
        let id = UUID()
        lastRequestId = id
        return (id, page)
    }

    func receive(_ response: StatementDTO, requestId: UUID, for requestedPage: Int) -> StatementPageState {
        guard requestId == lastRequestId, response.pagination.page == requestedPage else { return self }
        return StatementPageState(page: requestedPage, totalPages: response.pagination.totalPages,
                                  total: response.pagination.total,
                                  entries: response.transactions, lastRequestId: requestId)
    }

    var canGoBack: Bool { page > 1 }
    var canGoForward: Bool { page < totalPages }
    var isEmpty: Bool { entries.isEmpty }
}
