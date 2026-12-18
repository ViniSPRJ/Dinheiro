#if os(macOS)
import AppKit
import CoreGraphics
import CoreText
import Foundation
import Security
import SwiftUI
import Testing
@testable import Dinheiro

/// Delegate TLS estrito para homologação privada local: confia exclusivamente na CA efêmera informada
/// e registra o handshake validado e a versão TLS negociada nas métricas de cada tarefa.
private final class PrivateCATrustDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let anchors: [SecCertificate]
    private let lock = NSLock()
    private var handshakeCount = 0
    private var tlsVersions: [tls_protocol_version_t] = []

    var validatedTLSHandshakeCount: Int { lock.withLock { handshakeCount } }
    var observedTLSProtocols: [tls_protocol_version_t] { lock.withLock { tlsVersions } }

    init(caPEM: Data) throws {
        guard let pem = String(data: caPEM, encoding: .utf8) else { throw APIError.unavailable }
        let body = pem
            .components(separatedBy: "\n")
            .filter { !$0.hasPrefix("-----") && !$0.isEmpty }
            .joined()
        guard let der = Data(base64Encoded: body),
              let cert = SecCertificateCreateWithData(nil, der as CFData) else {
            throw APIError.unavailable
        }
        self.anchors = [cert]
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        guard SecTrustSetAnchorCertificates(trust, anchors as CFArray) == errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
              SecTrustEvaluateWithError(trust, nil) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        lock.withLock { handshakeCount += 1 }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        let versions = metrics.transactionMetrics.compactMap(\.negotiatedTLSProtocolVersion)
        if !versions.isEmpty {
            lock.withLock { tlsVersions.append(contentsOf: versions) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
struct MacConferenciaRoteirosTests {
    private static func makeSyntheticPDF(pages: [String]) throws -> Data {
        let data = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        var box = CGRect(x: 0, y: 0, width: 420, height: 650)
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        for pageText in pages {
            context.beginPDFPage(nil)
            if !pageText.isEmpty {
                var y: CGFloat = 610
                for line in pageText.components(separatedBy: "\n") {
                    let attr = NSAttributedString(string: line, attributes: [.font: NSFont.systemFont(ofSize: 11)])
                    context.textPosition = CGPoint(x: 16, y: y)
                    CTLineDraw(CTLineCreateWithAttributedString(attr), context)
                    y -= 16
                }
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    private static func writeTemp(_ name: String, _ data: Data) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private static func renderCheck(_ view: some View) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 820, height: 680)
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width > 0)
        #expect(host.fittingSize.height > 0)
    }

    // MARK: Roteiro 1 — Validade por classe de fonte e mudança de perímetro (passos 1–7 em memória + render)

    @Test func roteiroValidadePerimetroOitoPassosERender() throws {
        // Passo 1: Estado inicial completo
        var example = ScopeValidityExample()
        let step1 = try example.build()
        #expect(step1.status == .comparable)
        #expect(step1.after.validCount == 5 && step1.after.declaredCount == 5)
        #expect(step1.after.completeTotalByCurrency?["BRL"] != nil && step1.after.completeTotalByCurrency?["USD"] != nil)

        // Passo 2: Avançar data do fechamento (D+2: conta D+1 expira, bem físico D+30 permanece válido)
        example.closingDayOffset = 2
        let step2 = try example.build()
        #expect(step2.after.validCount == 1 && step2.after.declaredCount == 5)
        if case .valid = step2.after.evaluated.first(where: { $0.source.sourceClass == .physicalAsset })?.state {} else {
            Issue.record("Esperava bem físico válido em D+2")
        }
        #expect(step2.status == .blockedByCoverage)

        // Passo 3: Remover critério de Bem físico (missingPolicy)
        example.closingDayOffset = 0
        example.dropPhysicalAssetPolicy = true
        let step3 = try example.build()
        #expect(step3.after.evaluated.first(where: { $0.source.sourceClass == .physicalAsset })?.state == .missingPolicy)
        #expect(step3.after.completeTotalByCurrency == nil)

        // Passo 4: Incluir referência fiscal histórica (sempre missingPolicy)
        example.dropPhysicalAssetPolicy = false
        example.includeTaxReferenceSource = true
        let step4 = try example.build()
        #expect(step4.after.evaluated.first(where: { $0.source.sourceClass == .taxReference })?.state == .missingPolicy)
        #expect(step4.after.completeTotalByCurrency == nil)

        // Passo 5: Incluir conta antiga no fechamento final (mudança de perímetro + base comum consultiva)
        example.includeTaxReferenceSource = false
        example.includeOldAccountInAfter = true
        let step5 = try example.build()
        #expect(step5.status == .blockedByPerimeterChange)
        #expect(step5.commonBase != nil)
        #expect(step5.before.completeTotalByCurrency?["BRL"] != nil && step5.after.completeTotalByCurrency?["BRL"] != nil)

        // Passo 6: +R$ 10 no caixa e +R$ 10 na dívida (líquido igual, mas bloqueia por conciliação)
        example.includeOldAccountInAfter = false
        example.simulateOffsettingMismatch = true
        let step6 = try example.build()
        #expect(step6.status == .blockedByReconciliation)
        #expect(step6.afterDiscrepancies.count == 2)
        #expect(step6.afterDiscrepancies.compactMap(\.deltaCents).sorted() == [-1_000, 1_000])

        // Passo 7 e render do painel (estado em memória sem persistência)
        example = ScopeValidityExample()
        let restored = try example.build()
        #expect(restored == step1)
        Self.renderCheck(ScopeValidityPanel())
    }

    // MARK: Roteiro 2 — IRPF local isolado (leitura TXT, PDF multipágina, rejeições + render)

    @Test func roteiroIRPFLocalIsoladoEReconciliacao() async throws {
        let txtDeclaration = """
        Exercício: 2026
        Ano-calendário: 2025
        Data-base: 31/12/2025
        CPF do titular: ***.***.***-42
        BENS E DIREITOS
        Grupo: 06
        Código: 01
        Discriminação: Conta Corrente Sintética
        Situação em 31/12/2024: R$ 1.000,00
        Situação em 31/12/2025: R$ 1.200,00
        Página: 1
        Grupo: 07
        Código: 01
        Discriminação: Fundo Horizonte
        Situação em 31/12/2024: R$ 2.500,00
        Situação em 31/12/2025: R$ 3.000,00
        Página: 2
        Grupo: 02
        Código: 99
        Discriminação: Bicicleta Aurora
        Situação em 31/12/2024: R$ 900,00
        Situação em 31/12/2025: R$ 1.000,00
        Página: 3
        DÍVIDAS E ÔNUS REAIS
        """
        let txtURL = try Self.writeTemp("irpf-sintetico.txt", Data(txtDeclaration.utf8))
        defer { try? FileManager.default.removeItem(at: txtURL.deletingLastPathComponent()) }
        guard case let .text(readTxt) = try await LocalIRPFDocument.read(txtURL) else {
            Issue.record("Falha ao ler TXT sintético no subprocesso isolado.")
            return
        }
        let parsedTxt = try IRPFLocalDocument.parseText(Data(readTxt.utf8))
        #expect(parsedTxt.items.count == 3)

        let page1 = """
        Exercício: 2026
        Ano-calendário: 2025
        Data-base: 31/12/2025
        CPF do titular: ***.***.***-42
        BENS E DIREITOS
        Grupo: 06
        Código: 01
        Discriminação: Conta Corrente Sintética
        Situação em 31/12/2024: R$ 1.000,00
        Situação em 31/12/2025: R$ 1.200,00
        Página: 1
        """
        let page2 = """
        Grupo: 02
        Código: 99
        Discriminação: Bicicleta Aurora
        Situação em 31/12/2024: R$ 900,00
        Situação em 31/12/2025: R$ 1.000,00
        Página: 2
        DÍVIDAS E ÔNUS REAIS
        """
        let pdfURL = try Self.writeTemp("irpf-multipagina.pdf", try Self.makeSyntheticPDF(pages: [page1, page2]))
        defer { try? FileManager.default.removeItem(at: pdfURL.deletingLastPathComponent()) }
        guard case let .pdfPages(pages) = try await LocalIRPFDocument.read(pdfURL) else {
            Issue.record("Falha ao ler PDF multipágina no subprocesso isolado.")
            return
        }
        #expect(pages.count == 2)
        let parsedPDF = try IRPFLocalDocument.parsePages(pages)
        #expect(parsedPDF.items.count == 2)

        // CPF sem máscara e PDF sem texto rejeitados
        let unmasked = txtDeclaration.replacingOccurrences(of: "***.***.***-42", with: "123.456.789-09")
        #expect(throws: Error.self) {
            _ = try IRPFLocalDocument.parseText(Data(unmasked.utf8))
        }
        let scannedURL = try Self.writeTemp("digitalizado.pdf", try Self.makeSyntheticPDF(pages: [""]))
        defer { try? FileManager.default.removeItem(at: scannedURL.deletingLastPathComponent()) }
        if case .failure = try await LocalIRPFDocument.read(scannedURL) {} else {
            Issue.record("Esperava rejeição de PDF sem texto selecionável.")
        }

        Self.renderCheck(IRPFPreviewPanel(loadLedger: { throw CancellationError() }))
    }

    // MARK: Roteiros 2, 3 e 4 — Conferência real sobre Servidor Privado HTTPS (scripts/private-https-hml.sh)

    @Test func conferenciaCompletaSobreServidorPrivadoHTTPS() async throws {
        let env = ProcessInfo.processInfo.environment
        let requireHTTPS = env["DINHEIRO_HML_REQUIRE_HTTPS"] == "1"
        guard let address = env["DINHEIRO_HML_HTTPS_URL"],
              let caPath = env["DINHEIRO_HML_CA_PEM"],
              let passA = env["DINHEIRO_HML_PASS_A"],
              let passB = env["DINHEIRO_HML_PASS_B"] else {
            if requireHTTPS {
                Issue.record("DINHEIRO_HML_REQUIRE_HTTPS=1 exige DINHEIRO_HML_HTTPS_URL, DINHEIRO_HML_CA_PEM, DINHEIRO_HML_PASS_A e DINHEIRO_HML_PASS_B.")
                return
            }
            Self.renderCheck(ReservePreview(loadAuthenticated: { throw CancellationError() }))
            Self.renderCheck(PilotPersistencePanel())
            return
        }

        let url = try #require(URL(string: address))
        try #require(url.scheme?.lowercased() == "https")

        let caData = try Data(contentsOf: URL(fileURLWithPath: caPath))
        let delegate = try PrivateCATrustDelegate(caPEM: caData)
        let urlSession = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { urlSession.finishTasksAndInvalidate() }
        let transport: API.Transport = { try await urlSession.data(for: $0) }

        // 1. Login conta sintética A sobre HTTPS privado (TLS estrito contra CA efêmera)
        let storeA = SessionStore(transport: transport, authenticate: { true })
        try await storeA.signIn(url, "hml-a@example.invalid", passA)
        let repoA = try #require(FinanceRepository(session: storeA))
        #expect(repoA.isSessionActive == true)

        // 2. Contas BRL e USD separadas via HTTPS real
        let accountsA = try await repoA.accounts()
        #expect(accountsA.accounts.filter { $0.currency == "BRL" }.count == 2)
        #expect(accountsA.accounts.filter { $0.currency == "USD" }.count == 1)

        // 3. IRPF: consulta real GET /api/analytics/irpf-test-history sobre HTTPS + conciliação + retificação + reimportação
        let ledger = try await repoA.irpfTestHistory()
        #expect(ledger.accounts.count == 3)
        #expect(ledger.holdings?.count == 1)

        let declText = """
        Exercício: 2026
        Ano-calendário: 2025
        Data-base: 31/12/2025
        CPF do titular: ***.***.***-42
        BENS E DIREITOS
        Grupo: 06
        Código: 01
        Discriminação: Conta Corrente Sintética
        Situação em 31/12/2024: R$ 1.000,00
        Situação em 31/12/2025: R$ 1.200,00
        Página: 1
        Grupo: 07
        Código: 01
        Discriminação: Fundo Horizonte
        Situação em 31/12/2024: R$ 2.500,00
        Situação em 31/12/2025: R$ 3.000,00
        Página: 2
        Grupo: 02
        Código: 99
        Discriminação: Bicicleta Aurora
        Situação em 31/12/2024: R$ 900,00
        Situação em 31/12/2025: R$ 1.000,00
        Página: 3
        DÍVIDAS E ÔNUS REAIS
        """
        let decl = try IRPFLocalDocument.parseText(Data(declText.utf8))
        var rec = try IRPFReconciliation(declaration: decl, ledger: ledger)
        let checkingID = try #require(ledger.accounts.first(where: { $0.kind == "CHECKING" && $0.currency == "BRL" })?.id)
        let holdingID = try #require(ledger.holdings?.first?.id)
        let asOf = try #require(ledger.asOf)
        try rec.decide(index: 0, as: .linked(candidateID: checkingID))
        try rec.decide(index: 1, as: .linked(candidateID: holdingID))
        try rec.decide(index: 2, as: .declaredNew)
        try rec.setBrokerageInclusion(positionID: holdingID, .includedInBrokerage)
        try rec.setValuation(index: 2, cents: 100_000, source: "Estimativa sintética", date: asOf)

        let snapValid = try rec.snapshot()
        #expect(snapValid.foreignBalances.count == 1 && snapValid.foreignBalances[0].currency == "USD")
        #expect(snapValid.brlSubtotalCents == 520_000)

        // Avaliação com data divergente suspende linha e total completo
        try rec.setValuation(index: 2, cents: 100_000, source: "Data antiga", date: "2026-12-01")
        let snapStale = try rec.snapshot()
        #expect(snapStale.brlCompleteTotalCents == nil)
        #expect(snapStale.brlSubtotalCents == 420_000)

        // Recarga mesma versão preserva vínculos; retificação sinaliza perímetro; reimportação idêntica preserva versão
        #expect(try rec.reloadLedger(ledger) == 0)
        let retif = try IRPFLocalDocument.parseText(Data("""
        Exercício: 2026
        Ano-calendário: 2025
        Data-base: 31/12/2025
        CPF do titular: ***.***.***-42
        BENS E DIREITOS
        Grupo: 06
        Código: 01
        Discriminação: Conta Corrente Sintética
        Situação em 31/12/2024: R$ 1.000,00
        Situação em 31/12/2025: R$ 1.200,00
        Página: 1
        Grupo: 02
        Código: 99
        Discriminação: Bicicleta Aurora
        Situação em 31/12/2024: R$ 900,00
        Situação em 31/12/2025: R$ 1.500,00
        Página: 2
        DÍVIDAS E ÔNUS REAIS
        """.utf8))
        let report = try rec.compareIncoming(retif)
        #expect(!report.isReimport && report.perimeterChanged)
        let reimport = try rec.compareIncoming(decl)
        #expect(reimport.isReimport && !reimport.perimeterChanged)

        // 4. Liquidez: consulta real GET /api/analytics/liquidity-test-preview sobre HTTPS
        let liqSnap = try await repoA.liquidityTestPreview()
        var review = try LiquidityReview(snapshot: liqSnap, goalMonths: 6)
        let eval1 = try review.evaluate()
        #expect(eval1.availableCents == 8_000_000)
        #expect(eval1.monthlyBudgetCents == 4_000_001)
        #expect(eval1.blockingReasons.isEmpty)

        try review.reclassify(entryID: "exp-1", to: .nonEssential)
        #expect(try review.evaluate().monthlyBudgetCents != eval1.monthlyBudgetCents)
        review.resetClassifications()
        #expect(try review.evaluate().monthlyBudgetCents == 4_000_001)
        review.goalMonths = 1
        let evalGoal1 = try review.evaluate()
        #expect(evalGoal1.coverage?.progress == Decimal(1))
        #expect((evalGoal1.coverage?.months ?? 0) > Decimal(1))

        // 5. V2-07: todos os 7 critérios sobre PilotPersistenceModel ligado ao FinanceRepository HTTPS real
        let pilot = PilotPersistenceModel(isSessionAuthenticated: { MainActor.assumeIsolated { repoA.isSessionActive } })
        // Critério 1: gravação sem aceite recusada
        pilot.writeRecords()
        #expect(pilot.errorMessage == "Aceite explícito obrigatório. Nada foi gravado.")
        #expect(pilot.hasCiphertext == false)

        // Critérios 4 e 5: aceite, gravação, timeout idempotente, alerta efêmero, restart, stale/expired
        pilot.grantConsent()
        pilot.writeRecords()
        pilot.timeoutRetry()
        #expect(pilot.visibleStatusMessage?.contains("alreadyCommitted") == true)
        #expect(pilot.visibleClosings.count == 1)
        pilot.addAlert()
        #expect(pilot.visibleAlerts.count == 1)
        pilot.restart()
        #expect(pilot.visibleClosings.count == 1 && pilot.visibleGoals.count == 1 && pilot.visibleReviews.count == 1)
        #expect(pilot.visibleAlerts.isEmpty)
        pilot.staleSource = true
        #expect(pilot.visibleClosings.first?.health.sustainsConclusion == false)
        pilot.staleSource = false
        pilot.asOf = PilotPersistenceModel.days[1]
        #expect(pilot.visibleClosings.first?.health.sustainsConclusion == false)
        pilot.asOf = PilotPersistenceModel.days[0]

        // Critério 2: troca de titular e servidor isola a partição (zero cruzamento)
        pilot.owner = PilotPersistenceModel.owners[1]
        #expect(pilot.visibleClosings.isEmpty && pilot.visibleGoals.isEmpty && pilot.hasCiphertext == false)
        pilot.grantConsent()
        pilot.writeRecords()
        #expect(pilot.visibleGoals.count == 1)
        pilot.server = PilotPersistenceModel.servers[1]
        #expect(pilot.visibleClosings.isEmpty && pilot.visibleGoals.isEmpty && pilot.hasCiphertext == false)
        pilot.server = PilotPersistenceModel.servers[0]

        // Critérios 3 e 6: revogação bloqueia gravação e descarte limpa partição preservando a outra
        pilot.owner = PilotPersistenceModel.owners[0]
        pilot.revokeConsent()
        pilot.writeRecords()
        #expect(pilot.errorMessage == "Consentimento revogado. Novas gravações bloqueadas.")
        pilot.discard()
        #expect(pilot.hasCiphertext == false && pilot.visibleGoals.isEmpty)
        pilot.owner = PilotPersistenceModel.owners[1]
        #expect(pilot.hasCiphertext == true && pilot.visibleGoals.count == 1)

        // Critério 7: bloqueio e encerramento da sessão real negam imediatamente repositório e painel
        storeA.lock()
        #expect(repoA.isSessionActive == false)
        #expect(pilot.visibleClosings.isEmpty && pilot.visibleGoals.isEmpty)
        pilot.writeRecords()
        #expect(pilot.errorMessage == "Requisição negada: sessão não autenticada.")
        await #expect(throws: APIError.expired) { _ = try await repoA.irpfTestHistory() }
        await #expect(throws: APIError.expired) { _ = try await repoA.liquidityTestPreview() }
        storeA.signOut()

        // 6. Conta sintética B sobre HTTPS: isolamento total (0 contas), HTTP 403 e signOut -> APIError.expired
        let storeB = SessionStore(transport: transport, authenticate: { true })
        try await storeB.signIn(url, "hml-b@example.invalid", passB)
        let repoB = try #require(FinanceRepository(session: storeB))
        #expect(try await repoB.accounts().accounts.isEmpty)
        await #expect(throws: APIError.forbidden) { _ = try await repoB.irpfTestHistory() }
        await #expect(throws: APIError.forbidden) { _ = try await repoB.liquidityTestPreview() }
        storeB.signOut()
        await #expect(throws: APIError.expired) { _ = try await repoB.irpfTestHistory() }
        await #expect(throws: APIError.expired) { _ = try await repoB.liquidityTestPreview() }
        try? await Task.sleep(for: .milliseconds(150))

        // Prova explícita de handshake TLS validado contra a CA efêmera e protocolo TLS 1.2/1.3 observado.
        #expect(delegate.validatedTLSHandshakeCount >= 1)
        let hasModernTLS = delegate.observedTLSProtocols.contains(.TLSv13) || delegate.observedTLSProtocols.contains(.TLSv12)
        #expect(hasModernTLS)
        print("LIVE_HTTPS_TLS_EVIDENCE handshakes=\(delegate.validatedTLSHandshakeCount) protocols=\(delegate.observedTLSProtocols.map(\.rawValue))")
    }
}
#endif
