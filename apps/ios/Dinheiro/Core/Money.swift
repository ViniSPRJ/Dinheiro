import Foundation

// Prisma serializes Decimal columns as strings and analytics aggregates as numbers.
struct Money: Decodable, Sendable {
    let value: Decimal

    init(_ value: Decimal) { self.value = value }

    init(from decoder: Decoder) throws {
        let field = try decoder.singleValueContainer()
        if let string = try? field.decode(String.self) {
            // Decimal tem 38 dígitos de precisão garantida. Não aceitar truncamento.
            guard string.utf8.count <= 128,
                  string.wholeMatch(of: /-?[0-9]+(?:\.[0-9]+)?/) != nil,
                  string.filter(\.isNumber).drop(while: { $0 == "0" }).count <= 38,
                  let amount = Decimal(string: string, locale: Locale(identifier: "en_US_POSIX")) else {
                throw DecodingError.dataCorruptedError(in: field, debugDescription: "Valor inválido")
            }
            value = amount
        } else {
            // Os agregados numéricos vêm de Number no servidor. A partir de 2^46
            // a distância entre valores binários supera um centavo. Exigir texto
            // decimal para essa faixa. O cliente não corrige erros anteriores à serialização.
            let amount = try field.decode(Decimal.self)
            let limit = Decimal(1 << 46)
            guard amount.isFinite, amount > -limit, amount < limit else {
                throw DecodingError.dataCorruptedError(in: field, debugDescription: "Valor fora da precisão monetária")
            }
            value = amount
        }
    }

    func formatted(_ currency: String) -> String {
        value.formatted(.currency(code: currency).locale(Locale(identifier: "pt_BR")))
    }
}
