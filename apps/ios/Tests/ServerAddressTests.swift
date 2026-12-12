import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

private func expectRejection(_ raw: String, sourceLocation: SourceLocation = #_sourceLocation) {
    do {
        let url = try ServerAddress.validate(raw)
        Issue.record("\(raw) foi aceito como \(url.absoluteString)", sourceLocation: sourceLocation)
    } catch APIError.address {
        // esperado
    } catch {
        Issue.record("\(raw) falhou com \(error), e não com APIError.address", sourceLocation: sourceLocation)
    }
}

@Test(arguments: [
    "https://api.example.com/api",
    "https://api.example.com/api/",
    "  https://api.example.com/api  ",
    "HTTPS://api.example.com/api",
    "https://api.example.com:8443/api",
    "https://example.com/v1/api",
    "https://localhost/api",
    "https://127.0.0.1/api",
    "https://example.invalid/minha%20empresa/api",
    "https://example.invalid/minha%20empresa/api/",
    "https://example.invalid/%C3%A1rea/sub%20pasta/api",
])
func acceptsHTTPS(_ raw: String) throws {
    let url = try ServerAddress.validate(raw)
    #expect(url.scheme?.lowercased() == "https")
    #expect(url.lastPathComponent == "api")
    #expect(!url.absoluteString.hasSuffix("/"))
}

@Test func normalizesTrailingSlashAndKeepsPort() throws {
    let trailing = try ServerAddress.validate("https://api.example.com/api/")
    #expect(trailing.absoluteString == "https://api.example.com/api")

    let withPort = try ServerAddress.validate("https://api.example.com:8443/api/")
    #expect(withPort.port == 8443)
    #expect(withPort.absoluteString == "https://api.example.com:8443/api")
}

@Test(arguments: [
    "",
    "   ",
    "/",
    "https://",
    "https:///api",
    "https://api.example.com",
    "https://api.example.com/",
    "https://api.example.com/apix",
    "https://api.example.com/v1api",
    "https://api.example.com/api/v1",
    "https://api.example.com/api/v1/",
    "https://api.example.com//api",
    "https://api.example.com/%61pi",
])
func rejectsWrongPathOrHost(_ raw: String) {
    expectRejection(raw)
}

@Test(arguments: [
    "https://user@api.example.com/api",
    "https://user:pass@api.example.com/api",
    "https://:pass@api.example.com/api",
    "https://@api.example.com/api",
    "https://api.example.com/api?",
    "https://api.example.com/api?x=1",
    "https://api.example.com/api#",
    "https://api.example.com/api#frag",
])
func rejectsUserInfoQueryAndFragment(_ raw: String) {
    expectRejection(raw)
}

@Test(arguments: [
    "https://api.example.com:0/api",
    "https://api.example.com:65536/api",
    "https://api.example.com:99999/api",
    "https://api.example.com:-1/api",
    "https://api.example.com:/api",
    "https://api.example.com:abc/api",
])
func rejectsInvalidPort(_ raw: String) {
    expectRejection(raw)
}

@Test(arguments: [
    "ftp://api.example.com/api",
    "ws://api.example.com/api",
    "file:///api",
    "api.example.com/api",
])
func rejectsOtherSchemesAndNoScheme(_ raw: String) {
    expectRejection(raw)
}

@Test(arguments: [
    "http://api.example.com/api",
    "http://192.168.0.10/api",
    "http://10.0.0.5:3000/api",
])
func rejectsRemoteHTTPInEveryBuild(_ raw: String) {
    expectRejection(raw)
}

@Test(arguments: [
    "http://localhost.example.com/api",
    "http://LOCALHOST.evil.com/api",
    "http://localhost.evil.com:80/api",
    "http://127.0.0.1.nip.io/api",
    "http://evil-localhost/api",
    "http://localhost@evil.com/api",
    "http://127.0.0.2/api",
    "http://127.1/api",
    "http://0.0.0.0/api",
    "http://[::ffff:127.0.0.1]/api",
])
func rejectsFalseLoopbackInEveryBuild(_ raw: String) {
    expectRejection(raw)
}

@Test func keepsEncodedIntermediateSegmentWithoutDoubleEncoding() throws {
    let url = try ServerAddress.validate("https://example.invalid/minha%20empresa/api/")
    #expect(url.absoluteString == "https://example.invalid/minha%20empresa/api")
    #expect(url.host == "example.invalid")
}

@Test(arguments: [
    "https://example.invalid/%61pi",
    "https://example.invalid/%61PI",
    "https://example.invalid/Api",
    "https://example.invalid/api%20",
    "https://example.invalid/minha empresa/api",
    "https://example.invalid/minha\tempresa/api",
    "https://ex ample.invalid/api",
    "https://example.invalid /api",
    "https://example.invalid/./api",
    "https://example.invalid/../api",
    "https://example.invalid/%2e/api",
    "https://example.invalid/%2E/api",
    "https://example.invalid/.%2e/api",
    "https://example.invalid/%2e%2E/api",
    "https://example.invalid/%2e%2e/api",
    "https://example.invalid/a/%2e%2e/api",
    "https://example.invalid/a%2Fb/api",
    "https://example.invalid/%zz/api",
    "https://example.invalid/%/api",
    "https://exa%6Dple.invalid/api",
    "https://example%2Einvalid/api",
    "https://example.invalid%2F/api",
])
func rejectsEncodedPathSegmentsHostsAndLiteralSpaces(_ raw: String) {
    expectRejection(raw)
}

@Test(arguments: [
    "https://[nonsense]/api",
    "https://[12345::]/api",
    "https://[1:2:3:4:5:6:7:8:9]/api",
    "https://[:::]/api",
    "https://[]/api",
    "https://[::1/api",
    "https://[::1]x/api",
    "https://[::1]:/api",
    "https://[::1].example.com/api",
    "https://[fe80::1%25en0]/api",
    "https://::1/api",
    "https://api.example.com:8443:9/api",
    "http://[nonsense]/api",
])
func rejectsInvalidIPv6AndAmbiguousAuthority(_ raw: String) {
    expectRejection(raw)
}

@Test(arguments: [
    "https://[::1]/api",
    "https://[2001:db8::1]/api",
    "https://[::ffff:203.0.113.5]/api",
    "https://[2001:db8::1]:8443/api",
])
func acceptsValidIPv6Literals(_ raw: String) throws {
    let url = try ServerAddress.validate(raw)
    #expect(url.scheme?.lowercased() == "https")
    #expect(url.lastPathComponent == "api")
}

#if DEBUG
@Test(arguments: [
    "http://localhost/api",
    "http://localhost:3000/api",
    "http://LOCALHOST/api",
    "http://localhost/api/",
    "http://127.0.0.1:3000/api",
    "http://[::1]:3000/api",
])
func debugAcceptsHTTPLoopbackLiterals(_ raw: String) throws {
    let url = try ServerAddress.validate(raw)
    #expect(url.scheme?.lowercased() == "http")
    #expect(url.lastPathComponent == "api")
}
#else
@Test(arguments: [
    "http://localhost/api",
    "http://localhost:3000/api",
    "http://LOCALHOST/api",
    "http://localhost/api/",
    "http://127.0.0.1:3000/api",
    "http://[::1]:3000/api",
])
func releaseRejectsHTTPLoopbackLiterals(_ raw: String) {
    expectRejection(raw)
}
#endif
