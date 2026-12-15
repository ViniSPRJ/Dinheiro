#if os(macOS)
import SwiftUI

struct ClosingReferencePanel: View {
    let ledger: WealthLedger
    let refresh: () async throws -> WealthLedger
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var reviewed = false
    @State private var request: UUID?
    @State private var report: ClosingReference?
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Conferir planilha independente").font(.title2.bold())
            Text("Saldos de \(ledger.accounts.count) contas em \(ledger.asOf ?? "data indisponível"). Diferença = sistema − planilha.")
            if let report {
                ScrollView { ClosingReferenceResult(report: report) }
                Text("A conferência cobre as contas desta consulta. Posições e cobertura de passivos exigem revisão separada.")
            } else {
                Text("Cole dados fictícios de uma planilha independente, com tabulações ou ponto e vírgula. Use o nome exato de cada conta, a moeda original e dívidas negativas.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("data;conta;moeda;saldo\n\(ledger.asOf ?? "AAAA-MM-DD");Caixa;BRL;990,00")
                    .font(.body.monospaced()).foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .font(.body.monospaced())
                    .accessibilityLabel("Planilha de referência")
                    .border(.secondary.opacity(0.4))
                    .disabled(request != nil)
                    .onChange(of: text) { reviewed = false; failure = nil }
                Toggle("Conferi a data e usei fontes independentes fictícias.", isOn: $reviewed)
                    .disabled(request != nil)
                if let failure { Text(failure).foregroundStyle(.orange) }
                Text("Só o razão é consultado no servidor. O texto fica nesta sessão e é descartado ao fechar.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button("Fechar") { clear(); dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if report != nil {
                    Button("Rever planilha") { report = nil; reviewed = false }
                } else if request != nil {
                    ProgressView().controlSize(.small)
                    Button("Cancelar consulta") { request = nil }
                } else {
                    Button("Conferir saldos") { failure = nil; request = UUID() }
                        .disabled(!reviewed || text.isEmpty)
                }
            }
        }
        .padding(22).frame(width: 630, height: 520)
        .task(id: request) { [request] in
            guard let request else { return }
            await check(request)
        }
        .onDisappear { clear() }
    }

    private func clear() {
        request = nil
        report = nil
        text = ""
        failure = nil
        reviewed = false
    }

    private func check(_ id: UUID) async {
        defer { if request == id { request = nil } }
        do {
            let fresh = try await refresh()
            guard !Task.isCancelled, request == id else { return }
            report = try ClosingReference.compare(text: text, original: ledger, fresh: fresh)
        } catch {
            guard !Task.isCancelled, request == id else { return }
            failure = (error as? ClosingReference.Problem)?.errorDescription
                ?? "Não foi possível validar o razão. Confira a sessão e reabra a conciliação."
        }
    }
}
#endif
