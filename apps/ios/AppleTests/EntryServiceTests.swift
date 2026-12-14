import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import DinheiroCore
#else
@testable import Dinheiro
#endif

// Dados sintéticos. Nenhuma chamada de rede: o callback é injetado e apenas registra as chamadas.
private let sintBRL = EntryDraft.Account(id: "sint-brl", currency: "BRL")
private let sintBRLSecond = EntryDraft.Account(id: "sint-brl-2", currency: "BRL")
private let sintUSD = EntryDraft.Account(id: "sint-usd", currency: "USD")

private actor CallRecorder {
    private(set) var entries: [EntryDraft.Valid] = []

    var count: Int { entries.count }

    func record(_ entry: EntryDraft.Valid) {
        entries.append(entry)
    }
}

private func validExpense() throws -> EntryDraft.Valid {
    try EntryDraft(kind: .expense, date: "2026-01-15", amountText: "10,00",
                   description: "Mercado sintético", account: sintBRL).validated().get()
}

private func validTransfer() throws -> EntryDraft.Valid {
    try EntryDraft(kind: .transfer, date: "2026-01-15", amountText: "50,00",
                   description: "Reserva sintética", account: sintBRL,
                   destination: sintBRLSecond).validated().get()
}

// Duplo toque: a segunda chamada enquanto a primeira está em andamento é ignorada.
@MainActor @Test func doubleTapProducesSingleCall() async throws {
    let recorder = CallRecorder()
    let service = EntryService { entry in await recorder.record(entry) }
    let entry = try validExpense()

    service.send(entry)
    service.send(entry)
    await service.inFlight?.value

    let count = await recorder.count

    #expect(count == 1)
    #expect(service.phase == .confirmed)
    #expect(!service.canSend)
}

// Não aplicado: o rascunho continua utilizável e uma nova tentativa é permitida.
@MainActor @Test func notAppliedAllowsRetryWithSameDraft() async throws {
    let recorder = CallRecorder()
    let service = EntryService { entry in
        await recorder.record(entry)
        throw EntrySubmitError.notApplied("Sem saldo sintético suficiente.")
    }
    let entry = try validExpense()

    service.send(entry)
    await service.inFlight?.value
    #expect(service.phase == .notApplied("Sem saldo sintético suficiente."))
    #expect(service.canSend)

    service.send(entry)
    await service.inFlight?.value
    let count = await recorder.count
    #expect(count == 2)
    let recorded = await recorder.entries
    #expect(recorded == [entry, entry])
}

// Timeout após aceite: resultado incerto, e nenhum novo envio é aceito.
@MainActor @Test func timeoutAfterAcceptanceBlocksFurtherSends() async throws {
    let recorder = CallRecorder()
    let service = EntryService { entry in
        await recorder.record(entry)
        throw URLError(.timedOut)
    }
    let entry = try validExpense()

    service.send(entry)
    await service.inFlight?.value
    #expect(service.phase == .uncertain)
    #expect(!service.canSend)

    service.send(entry)
    let count = await recorder.count
    #expect(count == 1)
}

// Cancelamento durante a chamada: a chamada já começou, então o resultado é incerto e fica bloqueado.
@MainActor @Test func cancellationDuringCallIsUncertainAndBlocks() async throws {
    let (started, signal) = AsyncStream.makeStream(of: Void.self)
    let recorder = CallRecorder()
    let service = EntryService { entry in
        await recorder.record(entry)
        signal.yield()
        try await Task.sleep(for: .seconds(30))
    }
    let entry = try validExpense()

    service.send(entry)
    for await _ in started { break }
    service.cancelInFlight()
    await service.inFlight?.value

    #expect(service.phase == .uncertain)
    #expect(!service.canSend)
    service.send(entry)
    let count = await recorder.count
    #expect(count == 1)
}

// Cancelamento antes de começar: nenhuma chamada chega ao callback, e o envio pode ser tentado de novo.
@MainActor @Test func cancellationBeforeStartNeverCallsCallback() async throws {
    let recorder = CallRecorder()
    let service = EntryService { entry in await recorder.record(entry) }
    let entry = try validExpense()

    service.send(entry)
    service.cancelInFlight()
    await service.inFlight?.value

    let count = await recorder.count

    #expect(count == 0)
    if case .notApplied = service.phase {} else { Issue.record("Esperava não aplicado: \(service.phase)") }
    #expect(service.canSend)
}

// Transferência: um único lançamento com origem e destino, sem duplicar a chamada.
@MainActor @Test func transferIsSubmittedOnceAsSingleEntry() async throws {
    let recorder = CallRecorder()
    let service = EntryService { entry in await recorder.record(entry) }
    let transfer = try validTransfer()

    service.send(transfer)
    service.send(transfer)
    await service.inFlight?.value

    let entries = await recorder.entries
    #expect(entries.count == 1)
    #expect(entries.first?.kind == .transfer)
    #expect(entries.first?.account == sintBRL)
    #expect(entries.first?.destination == sintBRLSecond)
    #expect(service.phase == .confirmed)
}

// O rascunho validado nunca carrega moeda diferente entre origem e destino: o serviço só recebe o que o núcleo aceitou.
@MainActor @Test func crossCurrencyTransferNeverReachesService() throws {
    let problems = EntryDraft(kind: .transfer, date: "2026-01-15", amountText: "50,00",
                              description: "Câmbio sintético", account: sintBRL,
                              destination: sintUSD).validated()
    guard case .failure(let error) = problems else {
        Issue.record("Transferência entre moedas distintas não deveria validar")
        return
    }
    #expect(error.problems == [.currencyMismatch])
}
