import Combine
import Foundation

/// Único erro que garante que a gravação não aconteceu. Qualquer outro erro, timeout ou cancelamento
/// durante a chamada deixa o resultado incerto.
enum EntrySubmitError: Error, Equatable, Sendable {
    case notApplied(String)
}

/// Serviço simulado de lançamentos. Não usa rede nem grava: o envio é um callback injetado.
/// Só "não aplicado" libera nova tentativa. Confirmação e resultado incerto bloqueiam novos envios.
@MainActor
final class EntryService: ObservableObject {
    typealias Submit = @Sendable (EntryDraft.Valid) async throws -> Void

    enum Phase: Equatable {
        case idle
        case submitting
        case confirmed
        case notApplied(String)
        case uncertain
    }

    @Published private(set) var phase: Phase = .idle
    /// Tentativa em andamento. Exposta só para leitura, para verificar o término nos testes.
    private(set) var inFlight: Task<Void, Never>?
    private let submit: Submit

    init(submit: @escaping Submit) {
        self.submit = submit
    }

    /// Falso durante a tentativa, depois de confirmação ou com resultado incerto.
    var canSend: Bool {
        switch phase {
        case .idle, .notApplied:
            return inFlight == nil
        case .submitting, .confirmed, .uncertain:
            return false
        }
    }

    /// Dispara uma única tentativa. Chamadas repetidas enquanto `canSend` for falso são ignoradas.
    func send(_ entry: EntryDraft.Valid) {
        guard canSend else { return }
        phase = .submitting
        let submit = self.submit
        inFlight = Task { [weak self] in
            guard !Task.isCancelled else {
                self?.finish(.notApplied("Envio cancelado antes de começar. Nada foi enviado."))
                return
            }
            do {
                try await submit(entry)
                self?.finish(.confirmed)
            } catch let error as EntrySubmitError {
                switch error {
                case .notApplied(let message):
                    self?.finish(.notApplied(message))
                }
            } catch {
                // Timeout, cancelamento durante a chamada ou erro desconhecido: a gravação pode ter ocorrido.
                self?.finish(.uncertain)
            }
        }
    }

    /// Cancela a tentativa em andamento. Se a chamada já começou, o resultado fica incerto.
    func cancelInFlight() {
        inFlight?.cancel()
    }

    private func finish(_ result: Phase) {
        inFlight = nil
        phase = result
    }
}
