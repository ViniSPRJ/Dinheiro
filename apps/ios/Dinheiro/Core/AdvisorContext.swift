import Foundation

/// Máquina de estados da demonstração. Não recebe carteira, texto livre ou credenciais.
struct AdvisorContext: Sendable {
    enum Mode: String, CaseIterable, Sendable {
        case local = "Local", cloud = "Nuvem", hybrid = "Híbrido"
    }

    enum Model: String, CaseIterable, Sendable {
        case glm = "oMLX · GLM", qwen = "Splash · Qwen"
        case claude = "Anthropic · Claude", compatible = "Compatível com OpenAI · Modelo A"

        var isLocal: Bool { self == .glm || self == .qwen }
    }

    enum Scenario: String, CaseIterable, Sendable {
        case regular = "Dados completos", offline = "Mac indisponível"
        case incomplete = "Dados incompletos", empty = "Resposta vazia"
        case timeout = "Tempo esgotado na nuvem", unsafe = "Sugestão de ordem"
    }

    struct Scope: Equatable, Sendable {
        let user, server, session: UUID
    }

    struct Review: Equatable, Sendable {
        fileprivate let id: UUID
        let model: Model
        let costCents: Int
    }

    struct Record: Sendable {
        let date: Date
        let model: Model
        let status: String
        let costCents: Int
    }

    // Exemplo fixo, sem identificadores. As porcentagens já vêm calculadas.
    static let fixedIncome = 60
    static let equities = 40
    static let cutoff = "12/12/2026"
    static let priceCents = 2

    private(set) var scope: Scope
    private(set) var pending: Review?
    private(set) var history: [Record] = []
    private(set) var dailyCents: Int
    private(set) var monthlyCents: Int
    private(set) var localAnswer: String?
    private(set) var cloudAnswer: String?
    private(set) var notice: String?

    var enabled = false { didSet { resetReview() } }
    var mode = Mode.hybrid { didSet { resetReview() } }
    var scenario = Scenario.regular { didSet { resetReview() } }
    var local = Model.glm { didSet { resetReview() } }
    var cloud = Model.claude { didSet { resetReview() } }

    init(scope: Scope, dailyCents: Int = 6, monthlyCents: Int = 10) {
        self.scope = scope
        self.dailyCents = dailyCents
        self.monthlyCents = monthlyCents
    }

    var hasBudget: Bool { min(dailyCents, monthlyCents) >= Self.priceCents }

    mutating func clearHistory() { history.removeAll() }

    mutating func cancel() { pending = nil }

    private mutating func resetReview() {
        pending = nil
        localAnswer = nil
        cloudAnswer = nil
        notice = nil
    }

    mutating func preview(cloudRequested: Bool, id: UUID) {
        pending = nil
        notice = nil
        guard enabled else { return }
        guard scenario != .incomplete else {
            notice = "Faltam cotações. A comparação está indisponível."
            return
        }
        if cloudRequested {
            guard !cloud.isLocal, mode == .cloud || (mode == .hybrid && localAnswer != nil),
                  hasBudget else { return }
            pending = Review(id: id, model: cloud, costCents: Self.priceCents)
        } else {
            guard local.isLocal, mode != .cloud else { return }
            guard scenario != .offline else {
                notice = "Mac indisponível. Tente novamente no modo local."
                return
            }
            pending = Review(id: id, model: local, costCents: 0)
        }
    }

    /// Uma confirmação só consome a prévia ainda visível. Nenhuma ação de transporte.
    @discardableResult
    mutating func confirm(_ review: Review, for current: Scope, at date: Date) -> [String: Int]? {
        guard scope == current else {
            self = AdvisorContext(scope: current)
            return nil
        }
        guard enabled, pending == review else { return nil }
        pending = nil
        let privateRoute = review.model.isLocal
        if privateRoute {
            localAnswer = nil
            cloudAnswer = nil
        } else {
            guard hasBudget else { return nil }
            dailyCents -= review.costCents
            monthlyCents -= review.costCents
            cloudAnswer = nil
        }
        switch scenario {
        case .empty:
            notice = "O modelo não retornou uma explicação."
        case .unsafe:
            notice = "A resposta sugeriu uma ordem e foi descartada."
        case .timeout where !privateRoute:
            notice = "Tempo esgotado. A reserva foi mantida."
        default:
            notice = nil
            if privateRoute {
                localAnswer = "A renda fixa representa a maior parte da carteira simulada."
            } else {
                cloudAnswer = "A parcela de ações é menor que a de renda fixa. Esses pesos não indicam rentabilidade."
            }
        }
        history.append(Record(date: date, model: review.model,
                              status: notice == nil ? "Concluída" : "Sem explicação", costCents: review.costCents))
        return ["rendaFixaPct": Self.fixedIncome, "acoesPct": Self.equities]
    }
}
