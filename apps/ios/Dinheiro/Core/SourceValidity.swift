import Foundation

/// Classe de fonte patrimonial. A validade depende da classe, não da fonte individual.
enum SourceClass: String, CaseIterable, Hashable, Sendable {
    case bankAccount
    case brokeragePosition
    case debt
    case physicalAsset
    case taxReference
    case unclassified

    var label: String {
        switch self {
        case .bankAccount: "Conta bancária"
        case .brokeragePosition: "Posição em corretora"
        case .debt: "Passivo / dívida"
        case .physicalAsset: "Bem físico / estimativa"
        case .taxReference: "Referência fiscal histórica"
        case .unclassified: "Sem classe definida"
        }
    }
}

/// Política de validade por classe. Sem critério documentado, a fonte fica pendente.
struct SourceValidityPolicy: Equatable, Sendable {
    /// Idade máxima em dias civis por classe documentada.
    let rules: [SourceClass: Int]

    /// Prazos apenas do exemplo sintético. A política real depende de definição do titular.
    static let syntheticExample = SourceValidityPolicy(rules: [
        .bankAccount: 1, .brokeragePosition: 1, .debt: 1, .physicalAsset: 30
    ])

    static let earliestDay = "1994-07-01"

    /// Referência fiscal histórica e classe indefinida nunca valem como avaliação corrente,
    /// mesmo que constem em `rules`. Regra negativa é inválida e equivale a sem critério.
    func maxAgeDays(for sourceClass: SourceClass) -> Int? {
        guard sourceClass != .taxReference, sourceClass != .unclassified,
              let days = rules[sourceClass], days >= 0 else { return nil }
        return days
    }

    enum State: Equatable, Sendable {
        case valid(ageDays: Int, expiresOn: String)
        case partial(missingCount: Int, ageDays: Int, expiresOn: String)
        case expired(reason: String)
        case future
        case missingPolicy
        case invalidDate
        case invalidCurrency

        var isValid: Bool {
            if case .valid = self { return true }
            return false
        }

        var contributesToSubtotal: Bool {
            switch self {
            case .valid, .partial: true
            default: false
            }
        }

        var issueDescription: String? {
            switch self {
            case .valid: nil
            case .partial(let missing, _, _): "Carteira parcial: \(missing) posição(ões) sem preço"
            case .expired(let reason): reason
            case .future: "Data da fonte posterior ao fechamento"
            case .missingPolicy: "Sem critério de validade documentado para a classe"
            case .invalidDate: "Data civil inválida"
            case .invalidCurrency: "Moeda fora de BRL/USD"
            }
        }
    }

    // MARK: Datas civis exatas

    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    /// Valida data ISO exata, sem sufixo, a partir de 1994-07-01.
    static func validDay(_ iso: String) -> CivilDay? {
        guard let day = CivilDay(serverDate: iso), day.iso == iso, iso >= earliestDay else { return nil }
        return day
    }

    private static func date(_ iso: String) -> Date? {
        guard let day = validDay(iso) else { return nil }
        let parts = day.iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    static func civilDaysBetween(_ start: String, _ end: String) -> Int? {
        guard let first = date(start), let last = date(end) else { return nil }
        return utc.dateComponents([.day], from: first, to: last).day
    }

    static func addingCivilDays(_ days: Int, to iso: String) -> String? {
        guard (-4_000_000...4_000_000).contains(days), let start = date(iso),
              let result = utc.date(byAdding: .day, value: days, to: start) else { return nil }
        let parts = utc.dateComponents([.era, .year, .month, .day], from: result)
        guard parts.era == 1, let year = parts.year, let month = parts.month, let day = parts.day,
              let civil = CivilDay(year: year, month: month, day: day), civil.iso >= earliestDay
        else { return nil }
        return civil.iso
    }

    // MARK: Avaliação

    func evaluate(_ source: ScopedSource, on closingDate: String) -> State {
        guard Self.validDay(closingDate) != nil else { return .invalidDate }
        guard let maxAge = maxAgeDays(for: source.sourceClass) else { return .missingPolicy }
        guard Self.validDay(source.asOf) != nil else { return .invalidDate }
        if let through = source.validThrough {
            guard Self.validDay(through) != nil, through >= source.asOf else { return .invalidDate }
        }
        guard ["BRL", "USD"].contains(source.currency) else { return .invalidCurrency }
        if source.asOf > closingDate { return .future }
        guard let age = Self.civilDaysBetween(source.asOf, closingDate) else { return .invalidDate }
        let policyExpiry = Self.addingCivilDays(maxAge, to: source.asOf)
        let effective: String
        if let through = source.validThrough {
            effective = policyExpiry.map { min($0, through) } ?? through
        } else {
            effective = policyExpiry ?? "9999-12-31"
        }
        if closingDate > effective || age > maxAge {
            let shown = CivilDate.display(effective) ?? effective
            return .expired(reason: "Validade encerrada em \(shown)")
        }
        if source.missingCount > 0 {
            return .partial(missingCount: source.missingCount, ageDays: age, expiresOn: effective)
        }
        return .valid(ageDays: age, expiresOn: effective)
    }
}

/// Fonte patrimonial sintética com perímetro, classe e data de observação.
struct ScopedSource: Identifiable, Equatable, Sendable {
    enum Kind: String, Equatable, Sendable {
        case asset, debt, portfolio
        var label: String {
            switch self {
            case .asset: "Ativo"
            case .debt: "Passivo"
            case .portfolio: "Carteira"
            }
        }
    }

    let id: String
    let name: String
    let owner: String
    let sourceClass: SourceClass
    let kind: Kind
    let currency: String
    /// Não negativo. Dívida entra positiva e é subtraída exatamente uma vez.
    let amountCents: Int64
    let asOf: String
    let validThrough: String?
    let missingCount: Int

    init(id: String, name: String, owner: String, sourceClass: SourceClass, kind: Kind,
         currency: String, amountCents: Int64, asOf: String, validThrough: String? = nil,
         missingCount: Int = 0) {
        self.id = id
        self.name = name
        self.owner = owner
        self.sourceClass = sourceClass
        self.kind = kind
        self.currency = currency
        self.amountCents = amountCents
        self.asOf = asOf
        self.validThrough = validThrough
        self.missingCount = missingCount
    }
}

/// Fechamento com validade por fonte e conciliação individual.
struct ScopedClosing: Equatable, Sendable {
    enum Problem: Error, Equatable, Sendable {
        case invalidDate, invalidIdentity, emptySources, duplicateSourceID, ownerMismatch
        case negativeAmount, negativeMissingCount, inconsistentSourceClass, contradictoryLiabilities, overflow
    }

    enum LiabilitiesStatus: Equatable, Sendable { case declared, confirmedNone, unconfirmed }

    struct EvaluatedSource: Identifiable, Equatable, Sendable {
        let source: ScopedSource
        let state: SourceValidityPolicy.State
        let signedCents: Int64?
        var id: String { source.id }
    }

    struct ReferenceEntry: Equatable, Sendable {
        let id: String
        let currency: String
        let signedCents: Int64
    }

    struct SourceDiscrepancy: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let currency: String
        let referenceCurrency: String?
        let observedCents: Int64?
        let referenceCents: Int64?
        let deltaCents: Int64?
        let reason: String
    }

    let date: String
    let owner: String
    let version: String
    let liabilities: LiabilitiesStatus
    let liabilitiesKnown: Bool
    let evaluated: [EvaluatedSource]
    let validCount: Int
    let declaredCount: Int
    let knownSubtotalByCurrency: [String: Int64]
    let completeTotalByCurrency: [String: Int64]?
    let blockingReasons: [String]

    var isComplete: Bool { blockingReasons.isEmpty }

    static func isOpaqueKey(_ value: String) -> Bool {
        value.wholeMatch(of: /[A-Za-z0-9_@.:\-]{1,128}/) != nil
    }

    init(date: String, owner: String, version: String, sources: [ScopedSource],
         liabilities: LiabilitiesStatus, policy: SourceValidityPolicy) throws {
        guard SourceValidityPolicy.validDay(date) != nil else { throw Problem.invalidDate }
        guard Self.isOpaqueKey(owner), Self.isOpaqueKey(version) else { throw Problem.invalidIdentity }
        guard !sources.isEmpty else { throw Problem.emptySources }
        var seen = Set<String>()
        for source in sources {
            guard Self.isOpaqueKey(source.id) else { throw Problem.invalidIdentity }
            guard seen.insert(source.id).inserted else { throw Problem.duplicateSourceID }
            guard source.owner == owner else { throw Problem.ownerMismatch }
            guard source.amountCents >= 0 else { throw Problem.negativeAmount }
            guard source.missingCount >= 0 else { throw Problem.negativeMissingCount }
            if source.sourceClass == .debt, source.kind != .debt { throw Problem.inconsistentSourceClass }
            if source.kind == .debt,
               source.sourceClass != .debt, source.sourceClass != .unclassified, source.sourceClass != .taxReference {
                throw Problem.inconsistentSourceClass
            }
        }
        let hasDebt = sources.contains { $0.kind == .debt }
        if hasDebt && liabilities == .confirmedNone { throw Problem.contradictoryLiabilities }
        let known = liabilities == .confirmedNone || (liabilities == .declared && hasDebt)

        var rows: [EvaluatedSource] = []
        var subtotals: [String: Int64] = [:]
        for source in sources {
            let state = policy.evaluate(source, on: date)
            var signed: Int64?
            if state.contributesToSubtotal {
                if source.kind == .debt {
                    let (value, overflow) = Int64(0).subtractingReportingOverflow(source.amountCents)
                    guard !overflow else { throw Problem.overflow }
                    signed = value
                } else {
                    signed = source.amountCents
                }
                let (sum, overflow) = (subtotals[source.currency] ?? 0).addingReportingOverflow(signed ?? 0)
                guard !overflow else { throw Problem.overflow }
                subtotals[source.currency] = sum
            }
            rows.append(EvaluatedSource(source: source, state: state, signedCents: signed))
        }

        var reasons: [String] = []
        if !known { reasons.append("Passivos sem confirmação") }
        for row in rows where !row.state.isValid {
            reasons.append("\(row.source.name): \(row.state.issueDescription ?? "pendente")")
        }

        self.date = date
        self.owner = owner
        self.version = version
        self.liabilities = liabilities
        liabilitiesKnown = known
        evaluated = rows
        validCount = rows.filter { $0.state.isValid }.count
        declaredCount = rows.count
        knownSubtotalByCurrency = subtotals
        blockingReasons = reasons
        completeTotalByCurrency = reasons.isEmpty ? subtotals : nil
    }

    /// Compara cada fonte, por id e moeda, com uma referência independente.
    func reconcile(against references: [ReferenceEntry]) throws -> [SourceDiscrepancy] {
        var byID: [String: ReferenceEntry] = [:]
        for entry in references {
            guard byID.updateValue(entry, forKey: entry.id) == nil else { throw Problem.duplicateSourceID }
        }
        var result: [SourceDiscrepancy] = []
        for row in evaluated {
            let source = row.source
            guard let reference = byID[source.id] else {
                result.append(SourceDiscrepancy(
                    id: source.id, name: source.name, currency: source.currency, referenceCurrency: nil,
                    observedCents: row.signedCents, referenceCents: nil, deltaCents: nil,
                    reason: "Sem referência independente para a fonte"))
                continue
            }
            if reference.currency != source.currency {
                result.append(SourceDiscrepancy(
                    id: source.id, name: source.name, currency: source.currency,
                    referenceCurrency: reference.currency,
                    observedCents: row.signedCents, referenceCents: reference.signedCents, deltaCents: nil,
                    reason: "Moeda divergente da referência (\(source.currency) × \(reference.currency))"))
                continue
            }
            guard row.state.isValid, let observed = row.signedCents else {
                result.append(SourceDiscrepancy(
                    id: source.id, name: source.name, currency: source.currency,
                    referenceCurrency: reference.currency,
                    observedCents: row.signedCents, referenceCents: reference.signedCents, deltaCents: nil,
                    reason: "Fonte não validada: \(row.state.issueDescription ?? "pendente")"))
                continue
            }
            if observed != reference.signedCents {
                let (delta, overflow) = observed.subtractingReportingOverflow(reference.signedCents)
                guard !overflow else { throw Problem.overflow }
                result.append(SourceDiscrepancy(
                    id: source.id, name: source.name, currency: source.currency,
                    referenceCurrency: reference.currency,
                    observedCents: observed, referenceCents: reference.signedCents, deltaCents: delta,
                    reason: "Valor diverge da referência independente"))
            }
        }
        let known = Set(evaluated.map(\.id))
        for reference in references where !known.contains(reference.id) {
            result.append(SourceDiscrepancy(
                id: reference.id, name: reference.id, currency: reference.currency,
                referenceCurrency: reference.currency,
                observedCents: nil, referenceCents: reference.signedCents, deltaCents: nil,
                reason: "Referência sem fonte correspondente no fechamento"))
        }
        return result.sorted { $0.id < $1.id }
    }
}

/// Comparação entre fechamentos. Mudança de perímetro nunca vira variação econômica.
struct ClosingScopeComparison: Equatable, Sendable {
    enum Problem: Error, Equatable, Sendable { case ownerMismatch, invalidChronology, overflow }

    struct PerimeterChange: Identifiable, Equatable, Sendable {
        enum Kind: Equatable, Sendable { case added, removed, reclassified }
        let id: String
        let name: String
        let kind: Kind
        let detail: String
    }

    enum Status: Equatable, Sendable {
        case comparable
        case blockedByPerimeterChange
        case blockedByCoverage
        case blockedByReconciliation
    }

    /// Visão consultiva sobre as fontes comuns. Não substitui os fechamentos oficiais.
    struct CommonBasePreview: Equatable, Sendable {
        let includedSourceIDs: [String]
        let excludedChanges: [PerimeterChange]
        let deltaByCurrency: [String: Int64]?
    }

    let before: ScopedClosing
    let after: ScopedClosing
    let status: Status
    let perimeterChanges: [PerimeterChange]
    let economicDeltaByCurrency: [String: Int64]?
    let beforeDiscrepancies: [ScopedClosing.SourceDiscrepancy]
    let afterDiscrepancies: [ScopedClosing.SourceDiscrepancy]
    let commonBase: CommonBasePreview?

    var perimeterChanged: Bool { !perimeterChanges.isEmpty }

    init(before: ScopedClosing, after: ScopedClosing,
         beforeReference: [ScopedClosing.ReferenceEntry]? = nil,
         afterReference: [ScopedClosing.ReferenceEntry]? = nil) throws {
        guard before.owner == after.owner else { throw Problem.ownerMismatch }
        guard before.date < after.date else { throw Problem.invalidChronology }

        let old = Dictionary(uniqueKeysWithValues: before.evaluated.map { ($0.id, $0.source) })
        let new = Dictionary(uniqueKeysWithValues: after.evaluated.map { ($0.id, $0.source) })
        var changes: [PerimeterChange] = []
        for id in Set(old.keys).union(new.keys) {
            switch (old[id], new[id]) {
            case (nil, let added?):
                changes.append(PerimeterChange(
                    id: id, name: added.name, kind: .added,
                    detail: "Fonte incluída no fechamento final (mudança de perímetro)"))
            case (let removed?, nil):
                changes.append(PerimeterChange(
                    id: id, name: removed.name, kind: .removed,
                    detail: "Fonte ausente no fechamento final (mudança de perímetro)"))
            case (let a?, let b?):
                if a.kind != b.kind || a.currency != b.currency || a.sourceClass != b.sourceClass {
                    changes.append(PerimeterChange(
                        id: id, name: b.name, kind: .reclassified,
                        detail: "Tipo, moeda ou classe mudou (\(a.kind.label) · \(a.sourceClass.label) \(a.currency) → \(b.kind.label) · \(b.sourceClass.label) \(b.currency))"))
                }
            default: break
            }
        }
        changes.sort { $0.id < $1.id }

        let beforeIssues = try beforeReference.map { try before.reconcile(against: $0) } ?? []
        let afterIssues = try afterReference.map { try after.reconcile(against: $0) } ?? []

        self.before = before
        self.after = after
        perimeterChanges = changes
        beforeDiscrepancies = beforeIssues
        afterDiscrepancies = afterIssues

        if !before.isComplete || !after.isComplete {
            status = .blockedByCoverage
            economicDeltaByCurrency = nil
            commonBase = nil
        } else if !changes.isEmpty {
            status = .blockedByPerimeterChange
            economicDeltaByCurrency = nil
            commonBase = try Self.commonBase(before: before, after: after, changes: changes,
                                             discrepancies: beforeIssues + afterIssues)
        } else if !beforeIssues.isEmpty || !afterIssues.isEmpty {
            status = .blockedByReconciliation
            economicDeltaByCurrency = nil
            commonBase = nil
        } else {
            status = .comparable
            var delta: [String: Int64] = [:]
            let totalBefore = before.completeTotalByCurrency ?? [:]
            let totalAfter = after.completeTotalByCurrency ?? [:]
            for currency in Set(totalBefore.keys).union(totalAfter.keys) {
                let (value, overflow) = (totalAfter[currency] ?? 0).subtractingReportingOverflow(totalBefore[currency] ?? 0)
                guard !overflow else { throw Problem.overflow }
                delta[currency] = value
            }
            economicDeltaByCurrency = delta
            commonBase = nil
        }
    }

    private static func commonBase(before: ScopedClosing, after: ScopedClosing,
                                   changes: [PerimeterChange],
                                   discrepancies: [ScopedClosing.SourceDiscrepancy]) throws -> CommonBasePreview? {
        let old = Dictionary(uniqueKeysWithValues: before.evaluated.map { ($0.id, $0) })
        var common: [(ScopedClosing.EvaluatedSource, ScopedClosing.EvaluatedSource)] = []
        for row in after.evaluated {
            guard let earlier = old[row.id], earlier.source.kind == row.source.kind,
                  earlier.source.currency == row.source.currency,
                  earlier.source.sourceClass == row.source.sourceClass else { continue }
            common.append((earlier, row))
        }
        let ids = Set(common.map { $0.0.id })
        guard !common.isEmpty, !discrepancies.contains(where: { ids.contains($0.id) }) else { return nil }
        var delta: [String: Int64]?
        if before.liabilitiesKnown, after.liabilitiesKnown,
           common.allSatisfy({ $0.0.state.isValid && $0.1.state.isValid }) {
            var sums: [String: Int64] = [:]
            for (earlier, later) in common {
                guard let a = earlier.signedCents, let b = later.signedCents else { continue }
                let (diff, o1) = b.subtractingReportingOverflow(a)
                let (sum, o2) = (sums[later.source.currency] ?? 0).addingReportingOverflow(diff)
                guard !o1, !o2 else { throw Problem.overflow }
                sums[later.source.currency] = sum
            }
            delta = sums
        }
        return CommonBasePreview(includedSourceIDs: ids.sorted(), excludedChanges: changes, deltaByCurrency: delta)
    }
}

/// Cenário 100% fictício para demonstração e teste do núcleo.
struct ScopeValidityExample: Sendable {
    /// 0 = fechamento final em 2026-12-17.
    var closingDayOffset: Int = 0
    var policy: SourceValidityPolicy = .syntheticExample
    var includeOldAccountInAfter = false
    var dropPhysicalAssetPolicy = false
    var simulateOffsettingMismatch = false
    var includeTaxReferenceSource = false

    static let owner = "titular-sintetico"
    static let beforeDate = "2026-12-10"
    static let afterBaseDate = "2026-12-17"

    func build() throws -> ClosingScopeComparison {
        guard let afterDate = SourceValidityPolicy.addingCivilDays(closingDayOffset, to: Self.afterBaseDate)
        else { throw ScopedClosing.Problem.invalidDate }
        var rules = policy.rules
        if dropPhysicalAssetPolicy { rules[.physicalAsset] = nil }
        let effective = SourceValidityPolicy(rules: rules)

        func make(_ id: String, _ name: String, _ cls: SourceClass, _ kind: ScopedSource.Kind,
                  _ currency: String, _ cents: Int64, _ asOf: String) -> ScopedSource {
            ScopedSource(id: id, name: name, owner: Self.owner, sourceClass: cls, kind: kind,
                         currency: currency, amountCents: cents, asOf: asOf)
        }
        func signed(_ source: ScopedSource) -> ScopedClosing.ReferenceEntry {
            .init(id: source.id, currency: source.currency,
                  signedCents: source.kind == .debt ? -source.amountCents : source.amountCents)
        }

        var beforeSources = [
            make("conta-corrente-brl", "Conta corrente", .bankAccount, .asset, "BRL", 100_000, Self.beforeDate),
            make("corretora-brl", "Carteira na corretora", .brokeragePosition, .portfolio, "BRL", 300_000, Self.beforeDate),
            make("divida-brl", "Empréstimo", .debt, .debt, "BRL", 20_000, Self.beforeDate),
            make("bem-fisico-brl", "Bem físico estimado", .physicalAsset, .asset, "BRL", 100_000, "2026-12-01"),
            make("conta-usd", "Conta em dólares", .bankAccount, .asset, "USD", 10_000, Self.beforeDate)
        ]
        var cleanAfter = [
            make("conta-corrente-brl", "Conta corrente", .bankAccount, .asset, "BRL", 110_000, Self.afterBaseDate),
            make("corretora-brl", "Carteira na corretora", .brokeragePosition, .portfolio, "BRL", 305_000, Self.afterBaseDate),
            make("divida-brl", "Empréstimo", .debt, .debt, "BRL", 20_000, Self.afterBaseDate),
            make("bem-fisico-brl", "Bem físico estimado", .physicalAsset, .asset, "BRL", 100_000, "2026-12-01"),
            make("conta-usd", "Conta em dólares", .bankAccount, .asset, "USD", 10_000, Self.afterBaseDate)
        ]
        if includeOldAccountInAfter {
            cleanAfter.append(make("conta-antiga-brl", "Conta antiga", .bankAccount, .asset, "BRL", 50_000, Self.afterBaseDate))
        }
        if includeTaxReferenceSource {
            beforeSources.append(make("irpf-referencia", "Referência fiscal histórica", .taxReference, .asset, "BRL", 80_000, Self.beforeDate))
            cleanAfter.append(make("irpf-referencia", "Referência fiscal histórica", .taxReference, .asset, "BRL", 80_000, Self.afterBaseDate))
        }

        var observedAfter = cleanAfter
        if simulateOffsettingMismatch {
            // +R$ 10,00 no caixa e +R$ 10,00 na dívida: o líquido não muda.
            observedAfter = cleanAfter.map { source in
                switch source.id {
                case "conta-corrente-brl", "divida-brl":
                    make(source.id, source.name, source.sourceClass, source.kind, source.currency,
                         source.amountCents + 1_000, source.asOf)
                default: source
                }
            }
        }

        let before = try ScopedClosing(date: Self.beforeDate, owner: Self.owner, version: "v-sintetica-1",
                                       sources: beforeSources, liabilities: .declared, policy: effective)
        let after = try ScopedClosing(date: afterDate, owner: Self.owner, version: "v-sintetica-2",
                                      sources: observedAfter, liabilities: .declared, policy: effective)
        return try ClosingScopeComparison(
            before: before, after: after,
            beforeReference: beforeSources.map(signed), afterReference: cleanAfter.map(signed))
    }
}
