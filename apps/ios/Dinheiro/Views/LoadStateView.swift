import SwiftUI

/// Estado de carregamento compartilhado: carga, vazio e falha com repetição.
struct LoadStateView: View {
    enum State {
        case loading
        case empty(String)
        case failure(String, () -> Void)
    }

    let state: State

    @SwiftUI.State private var retryPending = false

    var body: some View {
        content
            .background(Color.bg)
            .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .loading:
            VStack(spacing: 12) {
                ProgressView()
                Text("Carregando…")
                    .font(.footnote)
                    .foregroundColor(.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Carregando")

        case .empty(let message):
            VStack(spacing: 12) {
                Image(systemName: "tray")
                    .font(.title)
                    .foregroundColor(.muted)
                Text(message)
                    .font(.footnote)
                    .foregroundColor(.muted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
            .accessibilityElement(children: .combine)

        case .failure(let message, let retry):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title)
                    .foregroundColor(.warning)
                Text(message)
                    .font(.footnote)
                    .foregroundColor(.muted)
                    .multilineTextAlignment(.center)
                Button("Tentar novamente", action: retry)
                    .buttonStyle(.bordered)
                    .accessibilityHint("Repete a última operação")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
            .accessibilityElement(children: .contain)
        }
    }
}

#if DEBUG
struct LoadStateView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            LoadStateView(state: .loading)
            LoadStateView(state: .empty("Nenhuma transação neste período."))
            LoadStateView(state: .failure("Não foi possível carregar os dados.", {}))
        }
        .background(Color.bg)
        .previewLayout(.fixed(width: 320, height: 200))
    }
}
#endif
