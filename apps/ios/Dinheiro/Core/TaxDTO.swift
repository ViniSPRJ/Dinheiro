import Foundation

/// GET tax/summary sem filtro de ano. O servidor agrupa por mês e classe.
/// Os eventos individuais têm estimativas próprias e não substituem o resumo.
struct TaxDTO: Decodable, Sendable {
    struct Month: Decodable, Sendable {
        let month: String
        let assetClass: String
        let totalSaleValue: Money
        let totalGain: Money
        let taxDue: Money
        let exempt: Bool?
    }

    let monthly: [Month]
    let totalTaxDue: Money
    let totalGain: Money

    private enum CodingKeys: String, CodingKey { case monthly, totalTaxDue, totalGain }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        monthly = try fields.decode([Month].self, forKey: .monthly)
        guard monthly.allSatisfy({ CivilDate.monthKey($0.month) == $0.month }) else {
            throw DecodingError.dataCorruptedError(forKey: .monthly, in: fields, debugDescription: "Mês fiscal inválido")
        }
        totalTaxDue = try fields.decode(Money.self, forKey: .totalTaxDue)
        totalGain = try fields.decode(Money.self, forKey: .totalGain)
    }
}
