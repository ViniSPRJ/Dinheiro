import Foundation

/// GET risk/benchmark. Os retornos já chegam em porcentagem.
/// periodDays limita a consulta, mas não comprova a cobertura das séries.
enum BenchmarkDTO: Decodable, Sendable {
    struct Portfolio: Decodable, Sendable {
        let cumulativeReturnPercent: Decimal
    }

    struct Index: Decodable, Sendable {
        let name: String
        let cumulativeReturnPercent: Decimal
        let dataPoints: Int

        var observedPercent: Decimal? {
            dataPoints > 0 ? cumulativeReturnPercent : nil
        }
    }

    case unavailable
    case available(periodDays: Int, portfolio: Portfolio, benchmarks: [Index])

    private enum CodingKeys: String, CodingKey { case available, periodDays, portfolio, benchmarks }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        guard try fields.decode(Bool.self, forKey: .available) else {
            self = .unavailable
            return
        }
        let days = try fields.decode(Int.self, forKey: .periodDays)
        guard days > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .periodDays, in: fields, debugDescription: "Período inválido")
        }
        self = .available(periodDays: days, portfolio: try fields.decode(Portfolio.self, forKey: .portfolio),
                          benchmarks: try fields.decode([Index].self, forKey: .benchmarks))
    }

    /// Evidência externa ao contrato atual. Sem as datas observadas e a
    /// mesma base monetária, os retornos só podem ser lidos isoladamente.
    struct Basis: Equatable, Sendable {
        let start: String
        let end: String
        let currency: String
    }

    static func differenceInPoints(portfolio: Portfolio, index: Index,
                                   portfolioBasis: Basis?, indexBasis: Basis?) -> Decimal? {
        guard let basis = portfolioBasis, basis == indexBasis,
              basis.start.count == 10, basis.end.count == 10,
              CivilDate.display(basis.start) != nil, CivilDate.display(basis.end) != nil,
              basis.start < basis.end, ["BRL", "USD"].contains(basis.currency),
              let percent = index.observedPercent else { return nil }
        return portfolio.cumulativeReturnPercent - percent
    }
}
