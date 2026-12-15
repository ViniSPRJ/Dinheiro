#if os(macOS)
import SwiftUI

struct WeeklyHistoryPanel: View {
    let load: @Sendable () async throws -> WeeklyHistory
    @Environment(\.dismiss) private var dismiss
    @State private var revision = 0
    @State private var history: WeeklyHistory?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Fechamentos do perfil de teste").font(.title2.bold())
            if let history {
                ScrollView { WeeklyHistoryResult(history: history).padding(.trailing, 12) }
            } else if failed {
                ContentUnavailableView("Comparação suspensa", systemImage: "doc.text.magnifyingglass",
                    description: Text("Confira a sessão de teste, as datas, as fontes e as referências independentes."))
            } else {
                ProgressView("Conferindo os dois fechamentos…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Consultar novamente") { history = nil; failed = false; revision += 1 }
                    .disabled(history == nil && !failed)
            }
        }
        .padding(22).frame(width: 690, height: 620).privacySensitive()
        .task(id: revision) {
            do {
                let value = try await load().validated()
                try Task.checkCancellation()
                history = value
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
        .onDisappear { history = nil }
    }
}
#endif
