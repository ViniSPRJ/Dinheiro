import Foundation

/// Rascunho local de lançamento. Só valida: não envia, não grava e não converte moedas.
struct EntryDraft: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case income
        case expense
        case transfer
    }

    struct Account: Equatable, Sendable {
        let id: String
        let currency: String
    }

    enum Problem: Equatable, Sendable {
        case date
        case amount
        case description
        case account
        case destination
        case sameAccount
        case currencyMismatch
    }

    struct ValidationError: Error, Equatable, Sendable {
        let problems: [Problem]
    }

    struct Valid: Equatable, Sendable {
        let kind: Kind
        let date: String
        let amount: Decimal
        let description: String
        let account: Account
        let destination: Account?
    }

    /// Moedas aceitas. Transferências só ocorrem na mesma moeda.
    static let supportedCurrencies: Set<String> = ["BRL", "USD"]

    /// Tamanho da descrição em unidades UTF-16, sem espaços nas extremidades.
    static let descriptionLength: ClosedRange<Int> = 1...500

    let kind: Kind
    /// Data civil `YYYY-MM-DD`.
    let date: String
    /// Valor em texto pt-BR: milhar com ponto, decimal com vírgula e até duas casas.
    let amountText: String
    let description: String
    let account: Account
    let destination: Account?

    init(kind: Kind, date: String, amountText: String, description: String,
         account: Account, destination: Account? = nil) {
        self.kind = kind
        self.date = date
        self.amountText = amountText
        self.description = description
        self.account = account
        self.destination = destination
    }

    /// Devolve o lançamento validado ou todos os problemas encontrados, sem parar no primeiro.
    func validated() -> Result<Valid, ValidationError> {
        var problems: [Problem] = []
        if !Self.isCivilDate(date) { problems.append(.date) }
        if Self.parseAmount(amountText) == nil { problems.append(.amount) }
        if !Self.isValidDescription(description) { problems.append(.description) }
        if !Self.isValidAccount(account) { problems.append(.account) }

        switch (kind, destination) {
        case (.transfer, nil):
            problems.append(.destination)
        case (.transfer, let destination?):
            if !Self.isValidAccount(destination) {
                problems.append(.destination)
            } else if destination.id == account.id {
                problems.append(.sameAccount)
            } else if destination.currency != account.currency {
                problems.append(.currencyMismatch)
            }
        case (_, _?):
            // Receita e despesa não têm destino.
            problems.append(.destination)
        case (_, nil):
            break
        }

        guard problems.isEmpty, let amount = Self.parseAmount(amountText) else {
            return .failure(ValidationError(problems: problems))
        }
        return .success(Valid(kind: kind, date: date, amount: amount, description: description,
                              account: account, destination: destination))
    }

    static func isCivilDate(_ text: String) -> Bool {
        text.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil && CivilDate.display(text) != nil
    }

    /// Aceita `1234`, `1.234,56` e `99.999.999.999,99`. Rejeita zero, negativos, espaços e mais de duas casas.
    static func parseAmount(_ text: String) -> Decimal? {
        guard text.wholeMatch(of: /(?:[0-9]{1,3}(?:\.[0-9]{3}){1,3}|[0-9]{1,12})(?:,[0-9]{1,2})?/) != nil else {
            return nil
        }
        let plain = text.replacing(".", with: "").replacing(",", with: ".")
        guard let value = Decimal(string: plain, locale: Locale(identifier: "en_US_POSIX")), value > 0 else {
            return nil
        }
        return value
    }

    static func isValidDescription(_ text: String) -> Bool {
        guard descriptionLength.contains(text.utf16.count),
              let first = text.first, let last = text.last else { return false }
        return !first.isWhitespace && !last.isWhitespace
    }

    static func isValidAccount(_ account: Account) -> Bool {
        !account.id.isEmpty && supportedCurrencies.contains(account.currency)
    }
}
