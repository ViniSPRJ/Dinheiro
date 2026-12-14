import Foundation

enum ReceiptMatch {
    static func candidates(in entries: [WealthLedger.Entry], accountID: String, date: String,
                           currency: String, amount: String) -> [WealthLedger.Entry]? {
        guard !accountID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              ["BRL", "USD"].contains(currency),
              date.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil,
              let day = CivilDay(serverDate: date), day.iso == date, date >= "1994-07-01",
              amount.wholeMatch(of: /[0-9]{1,12},[0-9]{2}/) != nil,
              let requestedAmount = Decimal(string: amount.replacingOccurrences(of: ",", with: "."),
                                            locale: Locale(identifier: "en_US_POSIX")),
              requestedAmount > 0
        else { return nil }

        return entries.filter { entry in
            guard let entryDay = CivilDay(serverDate: entry.date) else { return false }
            return entryDay.iso == day.iso && entry.currency == currency &&
                entry.amount.value == requestedAmount && entry.from == accountID && entry.to == nil &&
                entry.interest.value == 0 && ["Saída", "Compra no cartão"].contains(entry.kind)
        }
    }
}
