import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private func decodeMoney(_ json: String) throws -> Money {
    struct Box: Decodable { let m: Money }
    return try JSONDecoder().decode(Box.self, from: Data(#"{"m":\#(json)}"#.utf8)).m
}

@Test func decodesZero() throws {
    #expect(try decodeMoney("0").value == 0)
    #expect(try decodeMoney(#""0""#).value == 0)
}

@Test func decodesNegativeCent() throws {
    let money = try decodeMoney(#""-0.01""#)
    #expect(money.value == Decimal(-1) / 100)
    #expect(money.value.isZero == false)
}

@Test func decodesValueWithCents() throws {
    #expect(try decodeMoney("1234.56").value == Decimal(123456) / 100)
    #expect(try decodeMoney(#""1234.56""#).value == Decimal(123456) / 100)
}

@Test func rejectsGarbageText() throws {
    for junk in ["\"abc\"", "\"12.34.56\"", "\"12,34\"", "\"1e5\"", "\"1E5\"", "\" 12.34\"", "\"12.34 \"", "\"\"", "\"12.34a\"", "\"+12.34\"", "true"] {
        #expect(throws: (any Error).self) { try decodeMoney(junk) }
    }
}

@Test func rejectsRequiredNull() throws {
    #expect(throws: (any Error).self) { try decodeMoney("null") }
}

@Test func preservesPrecisionWithoutRounding() throws {
    let literal = "\"1234.567890123456789012345678901234567\""
    let expected = Decimal(string: literal.dropFirst().dropLast().description, locale: Locale(identifier: "en_US_POSIX"))
    let money = try decodeMoney(literal)
    #expect(money.value == expected)
    #expect(money.value != Decimal(string: "1234.5678901234567890123456789012345", locale: Locale(identifier: "en_US_POSIX")))
}

@Test func formatsBRLAndUSDDistinctly() throws {
    let money = try decodeMoney("1234.56")
    #expect(money.formatted("BRL").contains("R$"))
    #expect(money.formatted("BRL").contains("1.234,56"))
    #expect(money.formatted("USD").contains("US$"))
    #expect(money.formatted("BRL") != money.formatted("USD"))
}

@Test func rejectsTextThatWouldBeTruncated() {
    for text in ["1.00\n", "1234567890123456789012345678901234567891", "0.00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000001"] {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Money.self, from: JSONEncoder().encode(text))
        }
    }
}

@Test(arguments: ["123456789012345678901234567890123456789.12", "-1e36", "1e36", "901234567890123456789012345678901234.139", "90071992547409.92", "70368744177664.02", "-70368744177664"])
func rejectsNumericValuesWithoutRoomForCents(_ raw: String) {
    #expect(throws: DecodingError.self) { try decodeMoney(raw) }
}

@Test func requiresExactTextAboveNumericCentResolution() throws {
    #expect(try decodeMoney(#""70368744177664.01""#).value == Decimal(7036874417766401) / 100)
}
