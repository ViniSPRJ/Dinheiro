import Foundation

/// Revisão diária M1 como o cliente a representa. Só leitura.
/// Não usa o tipo legado `Review`. Cada estado decodifica só os campos que ele usa.
/// Campos fora do estado (total, peso, proposta) nunca chegam ao `State`.
struct ReviewDTO: Decodable, Sendable {
    enum State: Sendable {
        /// Recurso desativado: a interface oculta o bloco.
        case disabled
        /// Ativo, mas sem nenhuma execução registrada.
        case noRun
        case pending
        case running
        case failed
        /// Estado ou avaliação desconhecidos, ou resultado sem relatório.
        case unavailable
        case complete(asOf: Date, currency: String, total: Money)
        /// Sem total, peso ou proposta: só o subtotal conhecido e a contagem de faltantes.
        case incomplete(asOf: Date, currency: String, knownSubtotal: Money, missingCount: Int)
    }

    let state: State

    init(from decoder: Decoder) throws {
        let root = try Root(from: decoder)
        state = try Self.map(root)
    }

    // MARK: - Decodificação por camadas

    private struct Root: Decodable {
        let enabled: Bool
        let result: Run?

        enum CodingKeys: String, CodingKey { case enabled, result }
    }

    /// `state` desconhecido ou malformado vira `nil` e não impede a leitura.
    /// `report` só é decodificado quando o estado é `complete`.
    private struct Run: Decodable {
        let state: String?
        let report: Report?

        enum CodingKeys: String, CodingKey { case state, report }

        init(from decoder: Decoder) throws {
            let keys = try decoder.container(keyedBy: CodingKeys.self)
            state = try? keys.decodeIfPresent(String.self, forKey: .state)
            if state == "complete" {
                report = try keys.decodeIfPresent(Report.self, forKey: .report)
            } else {
                report = nil
            }
        }
    }

    private struct Report: Decodable {
        let asOf: String
        let valuation: Valuation

        enum CodingKeys: String, CodingKey { case asOf, valuation }

        init(from decoder: Decoder) throws {
            let keys = try decoder.container(keyedBy: CodingKeys.self)
            valuation = try keys.decode(Valuation.self, forKey: .valuation)
            if case .unknown = valuation { asOf = "" }
            else { asOf = try keys.decode(String.self, forKey: .asOf) }
        }
    }

    /// Lê só `valuation.status` e, conforme o status, decodifica apenas os campos desse caso.
    private enum Valuation: Decodable {
        case complete(Complete)
        case incomplete(Incomplete)
        case unknown

        struct Complete: Decodable {
            let currency: String?
            let total: Money?
        }

        struct Incomplete: Decodable {
            let currency: String?
            let knownSubtotal: Money?
            let missingCount: Int?
        }

        init(from decoder: Decoder) throws {
            let status = try Status(from: decoder).status
            switch status {
            case "complete":
                self = .complete(try Complete(from: decoder))
            case "incomplete":
                self = .incomplete(try Incomplete(from: decoder))
            default:
                self = .unknown
            }
        }

        /// Status malformado (não texto) vira desconhecido.
        private struct Status: Decodable {
            let status: String?

            enum CodingKeys: String, CodingKey { case status }

            init(from decoder: Decoder) throws {
                let keys = try decoder.container(keyedBy: CodingKeys.self)
                status = try? keys.decodeIfPresent(String.self, forKey: .status)
            }
        }
    }

    // MARK: - Mapeamento

    private static func map(_ root: Root) throws -> State {
        guard root.enabled else { return .disabled }
        guard let run = root.result else { return .noRun }
        switch run.state {
        case "pending":
            return .pending
        case "running":
            return .running
        case "failed":
            return .failed
        case "complete":
            guard let report = run.report else { return .unavailable }
            return try mapValuation(report)
        default:
            return .unavailable
        }
    }

    private static func mapValuation(_ report: Report) throws -> State {
        switch report.valuation {
        case .complete(let fields):
            let asOf = try parseAsOf(report.asOf)
            let currency = try requireCurrency(fields.currency)
            guard let total = fields.total else {
                throw invalid("Total ausente na revisão completa")
            }
            return .complete(asOf: asOf, currency: currency, total: total)

        case .incomplete(let fields):
            let asOf = try parseAsOf(report.asOf)
            let currency = try requireCurrency(fields.currency)
            guard let subtotal = fields.knownSubtotal else {
                throw invalid("Subtotal ausente na revisão incompleta")
            }
            guard let missing = fields.missingCount else {
                throw invalid("Contagem de faltantes ausente")
            }
            guard missing >= 0 else {
                throw invalid("Contagem de faltantes negativa")
            }
            return .incomplete(asOf: asOf, currency: currency, knownSubtotal: subtotal, missingCount: missing)

        case .unknown:
            return .unavailable
        }
    }

    /// Aceita somente o formato UTC do backend: `AAAA-MM-DDTHH:MM:SSZ`, com ou sem `.mmm`.
    /// A data passa pela validação gregoriana de `CivilDate`. Texto extra é rejeitado.
    private static func parseAsOf(_ raw: String) throws -> Date {
        guard let match = raw.wholeMatch(of: /([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.([0-9]{3}))?Z/),
              CivilDate.display("\(match.1)-\(match.2)-\(match.3)") != nil,
              let year = Int(match.1),
              let month = Int(match.2),
              let day = Int(match.3),
              let hour = Int(match.4), hour <= 23,
              let minute = Int(match.5), minute <= 59,
              let second = Int(match.6), second <= 59,
              let millis = Int(match.7 ?? "0"),
              let utc = TimeZone(secondsFromGMT: 0)
        else { throw invalid("Data da revisão inválida") }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let components = DateComponents(
            calendar: calendar, timeZone: utc,
            year: year, month: month, day: day,
            hour: hour, minute: minute, second: second,
            nanosecond: millis * 1_000_000
        )
        guard let date = calendar.date(from: components) else {
            throw invalid("Data da revisão inválida")
        }
        return date
    }

    private static func requireCurrency(_ raw: String?) throws -> String {
        guard let raw, !raw.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw invalid("Moeda ausente ou vazia")
        }
        return raw
    }

    private static func invalid(_ message: String) -> DecodingError {
        .dataCorrupted(.init(codingPath: [], debugDescription: message))
    }
}
