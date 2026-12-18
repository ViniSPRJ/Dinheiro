#if os(macOS)
import AppKit
import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import Dinheiro

private final class LedgerServer: @unchecked Sendable {
    private let lock = NSLock()
    private var storedVersion: String
    private var storedRequests: [URLRequest] = []

    init(version: String) { storedVersion = version }

    var version: String {
        get { lock.lock(); defer { lock.unlock() }; return storedVersion }
        set { lock.lock(); storedVersion = newValue; lock.unlock() }
    }

    func record(_ request: URLRequest) {
        lock.lock(); storedRequests.append(request); lock.unlock()
    }

    var requests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return storedRequests }

    func payload() -> String {
        """
        {"status":"success","data":{
          "asOf":"2026-12-17","version":"\(version)","coverageReady":true,
          "holdings":[
            {"id":"pos-fundo","name":"Fundo Horizonte","brokerageId":"acc-corretora"},
            {"id":"buy-cdb","name":"CDB Aurora"}],
          "accounts":[
            {"id":"acc-brl","name":"Conta Principal","kind":"CHECKING","currency":"BRL",
             "opening":1000,"closing":1000,"expected":1000,"difference":0},
            {"id":"acc-corretora","name":"Corretora Fictícia","kind":"INVESTMENT","currency":"BRL",
             "opening":3000,"closing":3000,"expected":3000,"difference":0},
            {"id":"acc-usd","name":"Conta Dólar","kind":"CHECKING","currency":"USD",
             "opening":50,"closing":50,"expected":50,"difference":0}],
          "totals":[
            {"currency":"BRL","opening":4000,"closing":4000,"income":0,"expense":0,
             "internalTransfers":0,"cardPayments":0,"pendingCredits":0,"pendingDebits":0,
             "unsplitDebt":0,"purchases":0,"principal":0,"interest":0,"difference":0},
            {"currency":"USD","opening":50,"closing":50,"income":0,"expense":0,
             "internalTransfers":0,"cardPayments":0,"pendingCredits":0,"pendingDebits":0,
             "unsplitDebt":0,"purchases":0,"principal":0,"interest":0,"difference":0}],
          "entries":[],"positions":[
            "Fundo Horizonte · custo BRL 2500.00 · Corretora fictícia",
            "CDB Aurora · custo BRL 500.00 · Conta Principal"],
          "issues":["Custos de aquisição não são preços de mercado. Posições fora da soma para evitar dupla contagem.",
                    "Ausência de passivos não confirmada."],
          "availablePurchases":[{"id":"buy-cdb","name":"CDB Aurora","date":"2026-12-01",
            "currency":"BRL","accountId":"acc-brl","cost":500}]}}
        """
    }
}

private struct Spec {
    let group: String, code: String, description: String, previous: String, base: String, page: Int
}

private let assetsSpec: [Spec] = [
    Spec(group: "06", code: "01", description: "Conta Principal", previous: "R$ 900,00", base: "R$ 1.000,00", page: 1),
    Spec(group: "07", code: "01", description: "Fundo Horizonte", previous: "R$ 2.000,00", base: "R$ 2.500,00", page: 1),
    Spec(group: "04", code: "02", description: "CDB Aurora", previous: "R$ 400,00", base: "R$ 500,00", page: 2),
    Spec(group: "02", code: "99", description: "Bicicleta Aurora", previous: "R$ 0,00", base: "R$ 1.200,00", page: 2)
]
private let debtsSpec: [Spec] = [
    Spec(group: "11", code: "01", description: "Empréstimo Solar", previous: "R$ 800,00", base: "R$ 500,00", page: 3)
]

private func declarationLines(cpf: String = "***.***.***-42", assets: [Spec] = assetsSpec,
                              debts: [Spec] = debtsSpec) -> [String] {
    func block(_ spec: Spec) -> [String] {
        ["Grupo: \(spec.group)", "Código: \(spec.code)", "Discriminação: \(spec.description)",
         "Situação em 31/12/2024: \(spec.previous)", "Situação em 31/12/2025: \(spec.base)", "Página: \(spec.page)"]
    }
    return ["Exercício: 2026", "Ano-calendário: 2025", "Data-base: 31/12/2025", "CPF do titular: \(cpf)",
            "BENS E DIREITOS"] + assets.flatMap(block) + ["DÍVIDAS E ÔNUS REAIS"] + debts.flatMap(block)
}

private func declarationText(cpf: String = "***.***.***-42", assets: [Spec] = assetsSpec,
                             debts: [Spec] = debtsSpec) -> String {
    declarationLines(cpf: cpf, assets: assets, debts: debts).joined(separator: "\n")
}

/// PDF textual com três páginas, uma linha de texto por linha do documento.
private func textPDF(lines: [String], pages: Int = 3) throws -> Data {
    let data = NSMutableData()
    let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    let perPage = Int((Double(lines.count) / Double(pages)).rounded(.up))
    for number in 0..<pages {
        context.beginPDFPage(nil)
        let slice = lines.dropFirst(number * perPage).prefix(perPage)
        for (offset, line) in slice.enumerated() {
            let label = NSAttributedString(string: line, attributes: [.font: NSFont.systemFont(ofSize: 10)])
            context.textPosition = CGPoint(x: 24, y: 760 - Double(offset) * 16)
            CTLineDraw(CTLineCreateWithAttributedString(label), context)
        }
        context.endPDFPage()
    }
    context.closePDF()
    return data as Data
}

private func temp(_ name: String, _ data: Data) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent(name)
    try data.write(to: url)
    return url
}

private func declaration(from url: URL) async throws -> IRPFDeclaration {
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    switch try await LocalIRPFDocument.read(url) {
    case .text(let raw): return try IRPFLocalDocument.parseText(Data(raw.utf8))
    case .pdfPages(let pages): return try IRPFLocalDocument.parsePages(pages)
    case .failure(let message): throw NSError(domain: "IRPF", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

@MainActor private func signedIn(_ server: LedgerServer) async throws -> (SessionStore, FinanceRepository) {
    let store = SessionStore(transport: { request in
        let url = try #require(request.url)
        let ok = { (body: String) in
            (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        if url.lastPathComponent == "login" { return ok(#"{"status":"success","data":{"accessToken":"synthetic"}}"#) }
        if url.lastPathComponent == "logout" { return ok(#"{"status":"success","data":{}}"#) }
        server.record(request)
        #expect(request.httpMethod == "GET" || request.httpMethod == nil)
        #expect(request.httpBody == nil)
        #expect(url.path == "/api/analytics/irpf-test-history")
        return ok(server.payload())
    }, authenticate: { true })
    try await store.signIn(URL(string: "https://demo.invalid/api")!, "synthetic@example.invalid", "synthetic")
    return (store, try #require(FinanceRepository(session: store)))
}

/// Decisões completas: tudo vinculado ou declarado, com avaliações na data do razão.
private func complete(_ session: inout IRPFReconciliation,
                      brokerage: BrokerageInclusion = .includedInBrokerage) throws {
    try session.decide(index: 0, as: .linked(candidateID: "acc-brl"))
    try session.decide(index: 1, as: .linked(candidateID: "pos-fundo"))
    try session.setBrokerageInclusion(positionID: "pos-fundo", brokerage)
    if brokerage == .separateFromBrokerage {
        try session.setValuation(index: 1, cents: 250_000, source: "Corretora fictícia", date: "2026-12-17")
    }
    try session.decide(index: 2, as: .linked(candidateID: "buy-cdb"))
    try session.setValuation(index: 2, cents: 50_000, source: "Banco fictício", date: "2026-12-17")
    try session.decide(index: 3, as: .declaredNew)
    try session.setValuation(index: 3, cents: 120_000, source: "Estimativa fictícia", date: "2026-12-17")
    try session.decide(index: 4, as: .declaredNew)
    try session.setValuation(index: 4, cents: 50_000, source: "Saldo devedor fictício", date: "2026-12-17")
    session.debtsCovered = true
}

@MainActor private func checkCompleteTotal(_ session: IRPFReconciliation, cents: Int64 = 520_000) throws {
    let snapshot = try session.snapshot()
    #expect(snapshot.brlCompleteTotalCents == cents)
    #expect(snapshot.brlSubtotalCents == cents)
    // Vínculos sem dupla contagem: cada linha do razão aparece uma vez.
    #expect(Set(snapshot.rows.map(\.id)).count == snapshot.rows.count)
    #expect(snapshot.rows.filter { $0.id == "acc-brl" }.count == 1)
    // Conta USD isolada, fora da soma em BRL.
    #expect(snapshot.rows.contains { $0.id == "acc-usd" } == false)
    #expect(snapshot.foreignBalances.map(\.id) == ["acc-usd"])
    #expect(snapshot.foreignBalances.first?.currency == "USD")
    #expect(snapshot.foreignBalances.first?.closingCents == 5_000)
}

@MainActor struct IRPFAuthenticatedSessionTests {
    @Test func authenticatedSessionReconcilesTextAndPDFWithoutDoubleCounting() async throws {
        let server = LedgerServer(version: String(repeating: "a", count: 64))
        let (store, repository) = try await signedIn(server)
        defer { withExtendedLifetime(store) {} }

        let txtLedger = try await repository.irpfTestHistory()
        let fromText = try await declaration(from: try temp("declaracao.txt", Data(declarationText().utf8)))
        var textSession = try IRPFReconciliation(declaration: fromText, ledger: txtLedger)
        #expect(textSession.matches.allSatisfy { $0.decision == .pending })
        try complete(&textSession)
        try checkCompleteTotal(textSession)

        let pdfLedger = try await repository.irpfTestHistory()
        let fromPDF = try await declaration(from: try temp("declaracao.pdf", try textPDF(lines: declarationLines())))
        #expect(fromPDF.items.map(\.identity) == fromText.items.map(\.identity))
        #expect(fromPDF.pageCount == 3)
        var pdfSession = try IRPFReconciliation(declaration: fromPDF, ledger: pdfLedger)
        try complete(&pdfSession)
        try checkCompleteTotal(pdfSession)

        // A mesma posição não pode ser vinculada a dois itens.
        var duplicate = try IRPFReconciliation(declaration: fromText, ledger: txtLedger)
        try duplicate.decide(index: 0, as: .linked(candidateID: "acc-brl"))
        #expect(throws: IRPFMatching.Problem.self) {
            try duplicate.decide(index: 1, as: .linked(candidateID: "acc-brl"))
        }
        #expect(server.requests.count == 2)
    }

    @Test func brokerageConfirmationBlocksTotalAndAvoidsDoubleCounting() async throws {
        let server = LedgerServer(version: String(repeating: "a", count: 64))
        let (store, repository) = try await signedIn(server)
        defer { withExtendedLifetime(store) {} }
        let ledger = try await repository.irpfTestHistory()
        let parsed = try await declaration(from: try temp("declaracao.txt", Data(declarationText().utf8)))

        // Sem confirmação, o total completo fica bloqueado e a linha pede confirmação.
        var pending = try IRPFReconciliation(declaration: parsed, ledger: ledger)
        try complete(&pending, brokerage: .unconfirmed)
        #expect(pending.requiresBrokerageConfirmation(for: "pos-fundo"))
        #expect(pending.requiresBrokerageConfirmation(for: "acc-brl") == false)
        #expect(pending.brokerageInclusion(for: "pos-fundo") == .unconfirmed)
        let blocked = try pending.snapshot()
        #expect(blocked.brlCompleteTotalCents == nil)
        let row = try #require(blocked.rows.first { $0.id == "pos-fundo" })
        #expect(row.issue == "Confirme se a posição já integra o saldo da corretora")

        // Incluída no saldo da corretora: entra com 0 extra, total completo liberado.
        var included = try IRPFReconciliation(declaration: parsed, ledger: ledger)
        try complete(&included, brokerage: .includedInBrokerage)
        try checkCompleteTotal(included, cents: 520_000)
        #expect(try included.snapshot().rows.first { $0.id == "pos-fundo" }?.observedCents == 0)

        // Separada: exige avaliação válida em BRL na data do razão e soma uma única vez.
        var separate = try IRPFReconciliation(declaration: parsed, ledger: ledger)
        try complete(&separate, brokerage: .separateFromBrokerage)
        try checkCompleteTotal(separate, cents: 770_000)
        try separate.setValuation(index: 1, cents: 250_000, source: "Corretora fictícia", date: "2026-12-16")
        let stale = try separate.snapshot()
        #expect(stale.brlCompleteTotalCents == nil)
        #expect(stale.brlSubtotalCents == 520_000)
    }

    @Test func forbiddenStatusSurfacesAsForbiddenError() async throws {
        let store = SessionStore(transport: { request in
            let url = try #require(request.url)
            let status = url.lastPathComponent == "login" || url.lastPathComponent == "logout" ? 200 : 403
            let body = status == 200 ? #"{"status":"success","data":{"accessToken":"synthetic"}}"# : "{}"
            #expect(status == 200 || url.path == "/api/analytics/irpf-test-history")
            return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }, authenticate: { true })
        try await store.signIn(URL(string: "https://demo.invalid/api")!, "synthetic@example.invalid", "synthetic")
        let repository = try #require(FinanceRepository(session: store))
        do {
            _ = try await repository.irpfTestHistory()
            Issue.record("HTTP 403 foi aceito")
        } catch APIError.forbidden {}
    }

    @Test func lockedOrSignedOutSessionBlocksLedgerRead() async throws {
        let server = LedgerServer(version: String(repeating: "a", count: 64))
        let (store, repository) = try await signedIn(server)
        _ = try await repository.irpfTestHistory()
        #expect(server.requests.count == 1)

        store.lock()
        do {
            _ = try await repository.irpfTestHistory()
            Issue.record("A sessão bloqueada permitiu ler o razão")
        } catch APIError.expired {}
        #expect(server.requests.count == 1)

        let (other, otherRepository) = try await signedIn(server)
        other.signOut()
        do {
            _ = try await otherRepository.wealthLedger()
            Issue.record("A sessão encerrada permitiu ler o razão")
        } catch APIError.expired {}
        #expect(server.requests.count == 1)
    }

    @Test func reloadingNewLedgerVersionClearsLinksAndKeepsDeclaredNew() async throws {
        let server = LedgerServer(version: String(repeating: "a", count: 64))
        let (store, repository) = try await signedIn(server)
        defer { withExtendedLifetime(store) {} }
        let ledger = try await repository.irpfTestHistory()
        let parsed = try await declaration(from: try temp("declaracao.txt", Data(declarationText().utf8)))
        var session = try IRPFReconciliation(declaration: parsed, ledger: ledger)
        try complete(&session)

        // Mesma versão preserva tudo.
        #expect(try session.reloadLedger(try await repository.irpfTestHistory()) == 0)
        #expect(session.matches[0].decision == .linked(candidateID: "acc-brl"))

        server.version = String(repeating: "b", count: 64)
        let cleared = try session.reloadLedger(try await repository.irpfTestHistory())
        #expect(cleared == 3)
        #expect(session.ledger.version == String(repeating: "b", count: 64))
        for index in 0...2 { #expect(session.matches[index].decision == .pending) }
        #expect(session.matches[3].decision == .declaredNew)
        #expect(session.matches[4].decision == .declaredNew)
        #expect(session.brokerageInclusion(for: "pos-fundo") == .unconfirmed)
        #expect(try session.snapshot().brlCompleteTotalCents == nil)
    }

    @Test func localReimportAndRectificationPreserveActiveSession() async throws {
        let server = LedgerServer(version: String(repeating: "a", count: 64))
        let (store, repository) = try await signedIn(server)
        defer { withExtendedLifetime(store) {} }
        let ledger = try await repository.irpfTestHistory()
        let original = try await declaration(from: try temp("original.txt", Data(declarationText().utf8)))
        var session = try IRPFReconciliation(declaration: original, ledger: ledger)
        try complete(&session)
        let before = session.matches.map(\.decision)

        // Reimportação: versão e escolhas preservadas.
        let again = try await declaration(from: try temp("repetida.txt", Data(declarationText().utf8)))
        let reimport = try session.compareIncoming(again)
        #expect(reimport.isReimport)
        #expect(reimport.perimeterChanged == false)
        #expect(session.matches.map(\.decision) == before)
        #expect(session.versionCount == 1)

        // Retificação: remove a bicicleta e inclui um novo bem.
        let changedAssets = Array(assetsSpec.prefix(3)) + [
            Spec(group: "03", code: "01", description: "Terreno Solar", previous: "R$ 0,00", base: "R$ 9.000,00", page: 2)
        ]
        let rectified = try await declaration(from: try temp("retificadora.pdf",
            try textPDF(lines: declarationLines(assets: changedAssets))))
        let report = try session.compareIncoming(rectified)
        #expect(report.isReimport == false)
        #expect(report.perimeterChanged)
        let changes = report.comparison?.changes ?? []
        #expect(changes.contains { if case .included = $0 { return true }; return false })
        #expect(changes.contains { if case .removed = $0 { return true }; return false })
        #expect(session.declaration.items == original.items)
        #expect(session.matches.map(\.decision) == before)
        #expect(session.matches.count == 5)

        // CPF sem máscara é rejeitado e a sessão ativa fica intacta.
        let unmasked = temp_unmasked()
        do {
            _ = try await declaration(from: try temp("sem-mascara.txt", Data(unmasked.utf8)))
            Issue.record("O arquivo com CPF sem máscara foi aceito")
        } catch let problem as IRPFDeclaration.Problem {
            #expect(problem == .unmaskedTaxpayer)
        }
        #expect(session.matches.map(\.decision) == before)
        try checkCompleteTotal(session)
    }
}

private func temp_unmasked() -> String { declarationText(cpf: "123.456.789-42") }
#endif
