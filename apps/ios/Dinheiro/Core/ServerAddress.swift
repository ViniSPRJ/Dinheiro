import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Validador puro do endereço do servidor. Não faz rede.
enum ServerAddress {
    /// Hosts aceitos em `http`, somente em builds DEBUG.
    private static let debugLoopbackHosts: Set<String> = ["localhost", "127.0.0.1", "::1"]

    /// Valida e normaliza o endereço informado. Aceita somente `https://host[:porta]/.../api`
    /// (o último segmento é literal `api`), sem usuário, senha, consulta ou fragmento.
    /// Remove barras finais e espaços das bordas. Espaços internos são rejeitados.
    static func validate(_ raw: String) throws -> URL {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }

        guard !text.isEmpty,
              !text.contains(where: \.isWhitespace),
              !text.contains(where: { "?#".contains($0) }),
              let schemeEnd = text.range(of: "://"),
              let url = URL(string: text, encodingInvalidCharacters: false),
              let host = url.host, !host.isEmpty,
              let scheme = url.scheme?.lowercased()
        else { throw APIError.address }

        let rest = text[schemeEnd.upperBound...]
        let authority = rest.prefix { $0 != "/" }
        let path = rest.dropFirst(authority.count)
        guard isValidAuthority(authority), isValidPath(path) else { throw APIError.address }

        if let port = url.port, !(1...65535).contains(port) { throw APIError.address }

        switch scheme {
        case "https":
            return url
        case "http":
            #if DEBUG
            if debugLoopbackHosts.contains(hostName(of: authority)) { return url }
            #endif
            throw APIError.address
        default:
            throw APIError.address
        }
    }

    /// Autoridade: sem usuário, sem codificação percentual, host não vazio,
    /// porta (se houver) não vazia e, para IPv6, literal válido segundo `inet_pton`.
    private static func isValidAuthority(_ authority: Substring) -> Bool {
        guard !authority.isEmpty,
              !authority.contains("@"),
              !authority.contains("%"),
              !authority.hasSuffix(":")
        else { return false }

        if authority.hasPrefix("[") {
            guard let close = authority.firstIndex(of: "]") else { return false }
            let literal = String(authority[authority.index(after: authority.startIndex)..<close])
            let tail = authority[authority.index(after: close)...]
            guard tail.isEmpty || tail.hasPrefix(":") else { return false }
            return isIPv6Literal(literal)
        }
        // Sem colchetes, no máximo um `:` (separador da porta). IPv6 exige colchetes.
        return !authority.contains(where: { "[]".contains($0) })
            && !authority.hasPrefix(":")
            && authority.filter({ $0 == ":" }).count <= 1
    }

    /// Caminho: cada segmento não vazio; o último é exatamente `api` (sem decodificar);
    /// nenhum segmento decodifica para `.` ou `..`, nem contém `/` codificado.
    /// Segmentos intermediários podem ter codificação percentual válida (ex.: `minha%20empresa`).
    private static func isValidPath(_ path: Substring) -> Bool {
        guard path.hasPrefix("/") else { return false }
        let segments = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
        guard segments.last == "api" else { return false }
        return segments.allSatisfy { segment in
            guard !segment.isEmpty,
                  let decoded = String(segment).removingPercentEncoding
            else { return false }
            return decoded != "." && decoded != ".." && !decoded.contains("/")
        }
    }

    private static func isIPv6Literal(_ text: String) -> Bool {
        var address = in6_addr()
        return inet_pton(AF_INET6, text, &address) == 1
    }

    /// Nome do host sem colchetes nem porta, em minúsculas.
    private static func hostName(of authority: Substring) -> String {
        let host = authority.hasPrefix("[")
            ? authority.dropFirst().prefix { $0 != "]" }
            : authority.prefix { $0 != ":" }
        return host.lowercased()
    }
}
