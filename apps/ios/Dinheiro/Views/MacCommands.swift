#if os(macOS)
import SwiftUI

extension FocusedValues {
    @Entry var navigateDinheiro: ((AppSection) -> Void)?
    @Entry var refreshDinheiro: (() -> Void)?
}

/// Os atalhos ficam nos controles das telas. O menu usa as mesmas ações
/// da janela autenticada em foco, sem registrar combinações duplicadas.
struct MacCommands: Commands {
    @FocusedValue(\.navigateDinheiro) private var navigate
    @FocusedValue(\.refreshDinheiro) private var refresh

    var body: some Commands {
        CommandMenu("Consultar") {
            ForEach(AppSection.allCases) { section in
                Button(section.title) { navigate?(section) }
                    .disabled(navigate == nil)
            }
            Divider()
            Button("Atualizar seção") { refresh?() }
                .disabled(refresh == nil || navigate == nil)
        }
    }
}
#endif
