#if os(macOS)
import CryptoKit
import Foundation
import SwiftUI

/// Estado e operações do ensaio sintético de persistência (somente RAM, AES-256-GCM, sem disco e sem rede).
@MainActor
final class PilotPersistenceModel: ObservableObject {
    static let owners = ["titular-a@example.invalid", "titular-b@example.invalid"]
    static let servers = ["https://demo-a.invalid/api", "https://demo-b.invalid/api"]
    static let days = ["2026-12-18", "2027-02-20"]
    private static let closingVersion = String(repeating: "a", count: 64)
    private static let categories = ["fechamentos", "metas", "revisões"]

    private final class AuthToggleBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value = true
        var isOn: Bool {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }

    private let externalAuth: @Sendable () -> Bool
    private let localAuth = AuthToggleBox()
    private let storage = InMemoryPilotCipherStore()
    private var key = SymmetricKey(size: .bits256)
    private var vault: PilotVault?
    private var activeScope: PilotScope?
    private var snapshotScope: PilotScope?
    private var resetting = false

    @Published var owner = PilotPersistenceModel.owners[0] {
        didSet { if !resetting && owner != oldValue { scopeChanged() } }
    }
    @Published var server = PilotPersistenceModel.servers[0] {
        didSet { if !resetting && server != oldValue { scopeChanged() } }
    }
    @Published var authenticated = true {
        didSet {
            localAuth.isOn = authenticated
            guard !resetting else { return }
            statusMessage = nil
            errorMessage = nil
            refresh()
        }
    }
    @Published var staleSource = false {
        didSet { if !resetting && staleSource != oldValue { refresh() } }
    }
    @Published var asOf = PilotPersistenceModel.days[0] {
        didSet { if !resetting && asOf != oldValue { refresh() } }
    }
    @Published private(set) var statusMessage: String?
    @Published private(set) var errorMessage: String?
    @Published private(set) var snapshot: PilotSnapshotView?
    @Published private(set) var hasCiphertext = false

    init(isSessionAuthenticated: @escaping @Sendable () -> Bool = { true }) {
        self.externalAuth = isSessionAuthenticated
        refresh()
    }

    var effectiveAuthenticated: Bool { externalAuth() && authenticated }

    private var activeSnapshot: PilotSnapshotView? {
        guard effectiveAuthenticated,
              let current = try? PilotScope(owner: owner, server: server),
              snapshotScope == current
        else { return nil }
        return snapshot
    }

    var visibleStatusMessage: String? { effectiveAuthenticated ? statusMessage : nil }
    var visibleClosings: [EvaluatedClosing] { activeSnapshot?.closings ?? [] }
    var visibleGoals: [PilotGoalRecord] { activeSnapshot?.goals ?? [] }
    var visibleReviews: [PilotReviewRecord] { activeSnapshot?.reviews ?? [] }
    var visibleAlerts: [String] { activeSnapshot?.ephemeralAlerts ?? [] }

    var visibleConsentText: String {
        guard effectiveAuthenticated else { return "Sessão não autenticada" }
        guard let consent = activeSnapshot?.consent else { return "Sem aceite" }
        if let revoked = consent.revokedAt { return "Revogado em \(revoked)" }
        return "Ativo até +\(consent.retentionDays)d"
    }

    var visibleCiphertextText: String {
        guard effectiveAuthenticated else { return "Oculto sem autenticação" }
        guard let current = try? PilotScope(owner: owner, server: server), snapshotScope == current else { return "Não" }
        return hasCiphertext ? "Sim" : "Não"
    }

    // MARK: Cofre

    private func openVault(for scope: PilotScope) throws -> PilotVault {
        let external = externalAuth
        let toggle = localAuth
        let opened = try PilotVault(scope: scope, key: key, storage: storage, isAuthenticated: {
            external() && toggle.isOn
        })
        vault = opened
        activeScope = scope
        return opened
    }

    private func currentVault() throws -> PilotVault {
        let scope = try PilotScope(owner: owner, server: server)
        if let vault, activeScope == scope { return vault }
        return try openVault(for: scope)
    }

    // MARK: Ações

    func scopeChanged() {
        statusMessage = nil
        errorMessage = nil
        snapshot = nil
        snapshotScope = nil
        hasCiphertext = false
        vault?.clearEphemeralCache()
        vault = nil
        activeScope = nil
        refresh()
    }

    func refresh() {
        guard effectiveAuthenticated else {
            hasCiphertext = false
            snapshot = nil
            snapshotScope = nil
            return
        }
        if let scope = try? PilotScope(owner: owner, server: server) {
            hasCiphertext = storage.hasData(partitionKey: scope.partitionKey)
            let active: [String: String]? = staleSource ? ["bank": "v2"] : nil
            snapshot = try? currentVault().load(asOf: asOf, activeSourceVersions: active)
            snapshotScope = scope
        } else {
            hasCiphertext = false
            snapshot = nil
            snapshotScope = nil
        }
    }

    func grantConsent() {
        perform("Aceite concedido por 30 dias.") { vault in
            try vault.grantConsent(PilotConsent(grantedAt: "2026-12-18", retentionDays: 30,
                                                allowedCategories: Self.categories,
                                                noModelTraining: true, revokedAt: nil), confirmed: true)
            return nil
        }
    }

    func revokeConsent() {
        perform("Aceite revogado.") { vault in
            try vault.revokeConsent(on: max("2026-12-18", asOf), confirmed: true)
            return nil
        }
    }

    private var closingRecord: PilotRecord {
        .closing(PilotClosingRecord(id: "fechamento-demo", date: "2026-12-17", version: Self.closingVersion,
                                    sourceVersions: ["bank": "v1"], brlNetCents: 123_456, usdNetCents: nil,
                                    complete: true, referenceMatched: true, note: nil))
    }

    func writeRecords() {
        perform("Fechamento, meta e revisão gravados.") { vault in
            _ = try vault.write(closingRecord, requestID: "req-closing", confirmed: true)
            _ = try vault.write(.goal(PilotGoalRecord(id: "meta-demo", name: "Reserva sintética", currency: "BRL",
                                                      targetCents: 100_000, reservedCents: 40_000,
                                                      monthlyCents: 5_000, deadline: "2027-06-30")),
                                requestID: "req-goal", confirmed: true)
            _ = try vault.write(.review(PilotReviewRecord(id: "revisao-demo", weekDate: "2026-12-18",
                                                          closingVersion: Self.closingVersion,
                                                          decision: .maintainPlan, summary: "Revisão sintética concluída")),
                                requestID: "req-review", confirmed: true)
            return nil
        }
    }

    func timeoutRetry() {
        perform(nil) { vault in
            do {
                _ = try vault.write(closingRecord, requestID: "req-timeout-demo", confirmed: true,
                                    simulateTimeoutAfterCommit: true)
            } catch PilotStoreError.writeTimeout {
                // Timeout simulado após o commit: repete com o mesmo requestID.
            }
            let outcome = try vault.write(closingRecord, requestID: "req-timeout-demo", confirmed: true)
            return outcome == .alreadyCommitted
                ? "Timeout simulado; a repetição retornou alreadyCommitted sem duplicar o registro."
                : "Repetição gravada como novo registro."
        }
    }

    func addAlert() {
        perform("Alerta temporário adicionado (somente memória).") { vault in
            try vault.addEphemeralAlert("Alerta temporário da sessão")
            return nil
        }
    }

    func restart() {
        errorMessage = nil
        statusMessage = nil
        guard effectiveAuthenticated else {
            errorMessage = Self.message(PilotStoreError.unauthenticated)
            refresh()
            return
        }
        do {
            let scope = try PilotScope(owner: owner, server: server)
            vault?.clearEphemeralCache()
            let reopened = try openVault(for: scope)
            let active: [String: String]? = staleSource ? ["bank": "v2"] : nil
            let loaded = try reopened.load(asOf: asOf, activeSourceVersions: active)
            statusMessage = "App reiniciado: \(loaded.closings.count) fechamento(s), \(loaded.goals.count) meta(s), \(loaded.reviews.count) revisão(ões) recuperados; alertas temporários descartados (\(loaded.ephemeralAlerts.count))."
        } catch {
            errorMessage = Self.message(error)
        }
        refresh()
    }

    func discard() {
        perform("Partição descartada. Outras partições preservadas.") { vault in
            try vault.discardAll(confirmed: true)
            return nil
        }
    }

    func reset() {
        resetting = true
        defer { resetting = false }
        if let activeScope { storage.delete(partitionKey: activeScope.partitionKey) }
        for knownOwner in Self.owners {
            for knownServer in Self.servers {
                if let scope = try? PilotScope(owner: knownOwner, server: knownServer) {
                    storage.delete(partitionKey: scope.partitionKey)
                }
            }
        }
        vault?.clearEphemeralCache()
        vault = nil
        activeScope = nil
        snapshotScope = nil
        key = SymmetricKey(size: .bits256)
        owner = Self.owners[0]
        server = Self.servers[0]
        authenticated = true
        staleSource = false
        asOf = Self.days[0]
        statusMessage = nil
        errorMessage = nil
        snapshot = nil
        hasCiphertext = false
    }

    private func perform(_ success: String?, _ action: (PilotVault) throws -> String?) {
        errorMessage = nil
        statusMessage = nil
        do {
            let vault = try currentVault()
            statusMessage = try action(vault) ?? success
        } catch {
            errorMessage = Self.message(error)
        }
        refresh()
    }

    private static func message(_ error: Error) -> String {
        guard let error = error as? PilotStoreError else { return "Falha inesperada." }
        switch error {
        case .consentRequired: return "Aceite explícito obrigatório. Nada foi gravado."
        case .consentRevoked: return "Consentimento revogado. Novas gravações bloqueadas."
        case .unauthenticated: return "Requisição negada: sessão não autenticada."
        case .confirmationRequired: return "Confirmação explícita obrigatória."
        case .writeTimeout: return "Tempo esgotado após a gravação."
        case .idempotencyConflict: return "Conflito de idempotência: mesmo pedido com conteúdo diferente."
        case .invalidKey: return "Chave de cifragem inválida (exige AES-256)."
        case .decryptionFailed: return "Falha ao decifrar a partição."
        default: return "Operação recusada (\(error))."
        }
    }
}

struct PilotPersistencePanel: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: PilotPersistenceModel

    init(isSessionAuthenticated: @escaping @Sendable () -> Bool = { true }) {
        _model = StateObject(wrappedValue: PilotPersistenceModel(isSessionAuthenticated: isSessionAuthenticated))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Ensaio de persistência do piloto").font(.system(.largeTitle, design: .serif).bold())
                Spacer()
                Text("Dados sintéticos").foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    scopeControls
                    consentControls
                    writeControls
                    alertControls
                    discardControls
                    stateView
                }.padding(.trailing, 12)
            }
            Divider()
            HStack {
                Text("Ensaio sintético cifrado apenas em RAM (AES-256-GCM). Nenhum arquivo é gravado em disco e a proposta não libera o piloto.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Fechar") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("pilot-close")
            }
        }
        .padding(22)
        .frame(minWidth: 740, minHeight: 670)
        .tint(.indigo)
        .onAppear { model.refresh() }
        .onDisappear { model.reset() }
    }

    // MARK: Controles

    private var scopeControls: some View {
        GroupBox("Escopo e condições") {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Titular sintético", selection: $model.owner) {
                    ForEach(PilotPersistenceModel.owners, id: \.self) { Text($0).tag($0) }
                }.accessibilityIdentifier("pilot-owner")
                Picker("Servidor fictício", selection: $model.server) {
                    ForEach(PilotPersistenceModel.servers, id: \.self) { Text($0).tag($0) }
                }.accessibilityIdentifier("pilot-server")
                Picker("Data de consulta", selection: $model.asOf) {
                    ForEach(PilotPersistenceModel.days, id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented).accessibilityIdentifier("pilot-asof")
                Toggle("Sessão autenticada ativa", isOn: $model.authenticated).accessibilityIdentifier("pilot-auth")
                Toggle("Simular nova versão de fonte", isOn: $model.staleSource).accessibilityIdentifier("pilot-stale-source")
            }.padding(6)
        }
    }

    private var consentControls: some View {
        GroupBox("1. Consentimento") {
            HStack {
                Button("Conceder aceite (30 dias)") { model.grantConsent() }
                    .accessibilityIdentifier("pilot-grant-consent")
                Button("Revogar aceite") { model.revokeConsent() }
                    .accessibilityIdentifier("pilot-revoke-consent")
                Spacer()
            }.padding(6)
        }
    }

    private var writeControls: some View {
        GroupBox("2. Gravação e idempotência após timeout") {
            HStack {
                Button("Gravar fechamento e meta") { model.writeRecords() }
                    .accessibilityIdentifier("pilot-write")
                Button("Simular timeout e repetir") { model.timeoutRetry() }
                    .accessibilityIdentifier("pilot-timeout-retry")
                Spacer()
            }.padding(6)
        }
    }

    private var alertControls: some View {
        GroupBox("3. Alertas temporários e reinício simulado") {
            HStack {
                Button("Adicionar alerta temporário (V2-06)") { model.addAlert() }
                    .accessibilityIdentifier("pilot-add-alert")
                Button("Simular reinício do app") { model.restart() }
                    .accessibilityIdentifier("pilot-restart")
                Spacer()
            }.padding(6)
        }
    }

    private var discardControls: some View {
        GroupBox("4. Descarte total") {
            HStack {
                Button("Descartar tudo desta partição", role: .destructive) { model.discard() }
                    .accessibilityIdentifier("pilot-discard")
                Spacer()
            }.padding(6)
        }
    }

    // MARK: Estado exibido

    private var stateView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Estado atual").font(.system(.title2, design: .serif).bold())
            if let errorMessage = model.errorMessage {
                Text(errorMessage).foregroundStyle(.red).accessibilityIdentifier("pilot-error")
            }
            if let statusMessage = model.visibleStatusMessage {
                Text(statusMessage).foregroundStyle(.green).accessibilityIdentifier("pilot-status")
            }
            LabeledContent("Titular", value: model.owner)
            LabeledContent("Servidor", value: model.server)
            LabeledContent("Aceite", value: model.visibleConsentText)
            LabeledContent("Ciphertext em RAM", value: model.visibleCiphertextText)
            Text("Fechamentos").font(.headline)
            if !model.visibleClosings.isEmpty {
                ForEach(model.visibleClosings) { item in
                    LabeledContent("\(item.record.id) · \(item.record.date)", value: closingSummary(item))
                }
            } else { Text("Nenhum fechamento").foregroundStyle(.secondary) }
            Text("Metas").font(.headline)
            if !model.visibleGoals.isEmpty {
                ForEach(model.visibleGoals) { goal in
                    LabeledContent(goal.name, value: "\(formatCents(goal.reservedCents, currency: goal.currency)) de \(formatCents(goal.targetCents, currency: goal.currency))")
                }
            } else { Text("Nenhuma meta").foregroundStyle(.secondary) }
            Text("Revisões concluídas").font(.headline)
            if !model.visibleReviews.isEmpty {
                ForEach(model.visibleReviews) { LabeledContent($0.weekDate, value: $0.summary) }
            } else { Text("Nenhuma revisão").foregroundStyle(.secondary) }
            Text("Alertas temporários (somente memória)").font(.headline)
            if model.visibleAlerts.isEmpty { Text("Nenhum alerta").foregroundStyle(.secondary) }
            else { ForEach(Array(model.visibleAlerts.enumerated()), id: \.offset) { Text($0.element) } }
        }
        .padding(16).background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
    }

    private func formatCents(_ cents: Int64, currency: String) -> String {
        Money(Decimal(cents) / 100).formatted(currency)
    }

    private func closingSummary(_ item: EvaluatedClosing) -> String {
        var parts: [String] = []
        if let brl = item.record.brlNetCents { parts.append(formatCents(brl, currency: "BRL")) }
        if let usd = item.record.usdNetCents { parts.append(formatCents(usd, currency: "USD")) }
        parts.append(healthText(item.health))
        return parts.joined(separator: " · ")
    }

    private func healthText(_ health: PilotRecordHealth) -> String {
        switch health {
        case .valid: "Válido"
        case .incomplete(let reason): "Incompleto (\(reason)) · não sustenta conclusão"
        case .staleSourceVersion(let ids): "Versão de fonte obsoleta (\(ids.joined(separator: ", "))) · não sustenta conclusão"
        case .expiredRetention(let age, let limit): "Retenção expirada (\(age)d / \(limit)d) · não sustenta conclusão"
        }
    }
}
#endif
