#if os(macOS)
import AppKit
import CryptoKit
import Foundation
import SwiftUI
import Testing
@testable import Dinheiro

@MainActor
private func signedStore() async throws -> SessionStore {
    let store = SessionStore(transport: { request in
        let url = try #require(request.url)
        let body = url.lastPathComponent == "login" ? #"{"status":"success","data":{"accessToken":"synthetic"}}"#
                                                    : #"{"status":"success","data":{}}"#
        return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }, authenticate: { true })
    try await store.signIn(URL(string: "https://demo.invalid/api")!, "synthetic@example.invalid", "synthetic")
    return store
}

@MainActor
struct PilotPersistenceSessionTests {
    private func makeModel(_ store: SessionStore) throws -> PilotPersistenceModel {
        let repository = try #require(FinanceRepository(session: store))
        return PilotPersistenceModel(isSessionAuthenticated: { MainActor.assumeIsolated { repository.isSessionActive } })
    }

    @Test func lockedSessionImmediatelyHidesStateAndDeniesPanelActions() async throws {
        let store = try await signedStore()
        #expect(store.client != nil)
        let model = try makeModel(store)

        model.grantConsent()
        model.writeRecords()
        model.addAlert()
        #expect(model.visibleClosings.count == 1)
        #expect(model.visibleGoals.count == 1)
        #expect(model.visibleReviews.count == 1)
        #expect(model.visibleAlerts.count == 1)
        #expect(model.visibleCiphertextText == "Sim")

        // Bloqueio da sessão oculta imediatamente qualquer dado visível, antes mesmo de refresh().
        store.lock()
        #expect(store.client == nil)
        #expect(model.effectiveAuthenticated == false)
        #expect(model.visibleClosings.isEmpty)
        #expect(model.visibleGoals.isEmpty)
        #expect(model.visibleReviews.isEmpty)
        #expect(model.visibleAlerts.isEmpty)
        #expect(model.visibleStatusMessage == nil)
        #expect(model.visibleConsentText == "Sessão não autenticada")
        #expect(model.visibleCiphertextText == "Oculto sem autenticação")

        // Todas as ações do painel passam a ser negadas.
        model.writeRecords()
        #expect(model.errorMessage == "Requisição negada: sessão não autenticada.")
        model.revokeConsent()
        #expect(model.errorMessage == "Requisição negada: sessão não autenticada.")
        model.discard()
        #expect(model.errorMessage == "Requisição negada: sessão não autenticada.")
        model.restart()
        #expect(model.errorMessage == "Requisição negada: sessão não autenticada.")

        // Mesmo que o toggle local caia, restart() sem autenticação não apaga alertas existentes nem substitui o cofre.
        let store2 = try await signedStore()
        let model2 = try makeModel(store2)
        model2.grantConsent()
        model2.addAlert()
        #expect(model2.visibleAlerts.count == 1)
        model2.authenticated = false
        model2.restart()
        #expect(model2.errorMessage == "Requisição negada: sessão não autenticada.")
        model2.authenticated = true
        #expect(model2.visibleAlerts == ["Alerta temporário da sessão"])
    }

    @Test func signOutAndResetClearEphemeralCacheAndWipeRam() async throws {
        let store = try await signedStore()
        let model = try makeModel(store)
        model.grantConsent()
        model.writeRecords()
        model.addAlert()
        #expect(model.visibleAlerts == ["Alerta temporário da sessão"])

        store.signOut()
        #expect(store.client == nil)
        #expect(model.visibleAlerts.isEmpty)
        #expect(model.visibleClosings.isEmpty)
        model.addAlert()
        #expect(model.errorMessage == "Requisição negada: sessão não autenticada.")

        model.reset()
        #expect(model.snapshot == nil)
        #expect(model.hasCiphertext == false)
    }

    @Test func panelModelCoversSevenCriteriaEndToEnd() async throws {
        let store = try await signedStore()
        let model = try makeModel(store)

        // 1. Gravação sem aceite é recusada.
        model.writeRecords()
        #expect(model.errorMessage == "Aceite explícito obrigatório. Nada foi gravado.")
        #expect(model.hasCiphertext == false)

        // 2. Aceite + gravação + timeout idempotente + alerta + reinício simulado.
        model.grantConsent()
        model.writeRecords()
        model.timeoutRetry()
        #expect(model.visibleStatusMessage?.contains("alreadyCommitted") == true)
        #expect(model.visibleClosings.count == 1)
        model.addAlert()
        #expect(model.visibleAlerts.count == 1)

        model.restart()
        #expect(model.visibleClosings.count == 1)
        #expect(model.visibleGoals.count == 1)
        #expect(model.visibleReviews.count == 1)
        #expect(model.visibleAlerts.isEmpty)

        // Nova versão de fonte e data expirada marcam o fechamento sem sustentar conclusão (sem precisar de onChange).
        model.staleSource = true
        #expect(model.visibleClosings.first?.health.sustainsConclusion == false)
        model.staleSource = false
        model.asOf = PilotPersistenceModel.days[1]
        #expect(model.visibleClosings.first?.health.sustainsConclusion == false)
        model.asOf = PilotPersistenceModel.days[0]

        // 3. Troca de titular isola imediatamente a partição sem depender de onChange.
        model.owner = PilotPersistenceModel.owners[1]
        #expect(model.visibleClosings.isEmpty && model.visibleGoals.isEmpty && model.hasCiphertext == false)
        model.grantConsent()
        model.writeRecords()
        #expect(model.visibleGoals.count == 1)

        // 4. Revogação bloqueia nova gravação e descarte preserva a outra partição.
        model.owner = PilotPersistenceModel.owners[0]
        model.revokeConsent()
        model.writeRecords()
        #expect(model.errorMessage == "Consentimento revogado. Novas gravações bloqueadas.")
        model.discard()
        #expect(model.hasCiphertext == false && model.visibleGoals.isEmpty)

        model.owner = PilotPersistenceModel.owners[1]
        #expect(model.hasCiphertext == true && model.visibleGoals.count == 1)
    }

    @Test func panelsRenderWithValidLayout() {
        let views: [AnyView] = [
            AnyView(PilotPersistencePanel()),
            AnyView(WeeklyPanel(loadReserves: { throw CancellationError() },
                                loadHistory: { throw CancellationError() })),
        ]
        for view in views {
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: 800, height: 680)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.width > 0)
            #expect(host.fittingSize.height > 0)
        }
    }
}
#endif
