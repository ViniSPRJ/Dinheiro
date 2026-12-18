import SwiftUI

/// Seções de navegação do app, em pt-BR.
enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case overview = "Visão geral"
    case accounts = "Contas"
    case entries = "Lançamentos"
    case portfolio = "Carteira"
    case planning = "Planejamento"

    var id: String { rawValue }

    var title: String { rawValue }

    var systemImage: String {
        switch self {
        case .overview: return "chart.pie.fill"
        case .accounts: return "creditcard.fill"
        case .entries: return "list.bullet.rectangle.fill"
        case .portfolio: return "chart.line.uptrend.xyaxis"
        case .planning: return "target"
        }
    }
}

/// Navegação do app: barra lateral no macOS, abas no iOS compacto.
struct AppNavigation<Content: View>: View {
    private let onLogout: () -> Void
    private let content: (AppSection) -> Content

    #if os(iOS)
    // A troca entre abas e barra lateral recria o extrato. Guarde apenas
    // a página na navegação da sessão e consulte os dados de novo.
    @State private var statementPage = 1
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var selection: AppSection = .overview

    init(
        onLogout: @escaping () -> Void,
        @ViewBuilder content: @escaping (AppSection) -> Content
    ) {
        self.onLogout = onLogout
        self.content = content
    }

    var body: some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            tabNavigation.environment(\.statementPage, $statementPage)
        } else {
            sidebarNavigation.environment(\.statementPage, $statementPage)
        }
        #else
        sidebarNavigation
            .focusedSceneValue(\.navigateDinheiro, { selection = $0 })
        #endif
    }

    // MARK: - macOS / regular

    // A lista pode sinalizar uma seleção vazia ao mudar de largura.
    // Mantenha a mesma seção na transição entre barra lateral e abas.
    private var sidebarSelection: Binding<AppSection?> {
        Binding(get: { selection }, set: { if let section = $0 { selection = section } })
    }

    private var sidebarNavigation: some View {
        NavigationSplitView {
            List(selection: sidebarSelection) {
                ForEach(AppSection.allCases) { section in
                    Button { selection = section } label: {
                        Label(section.title, systemImage: section.systemImage)
                            .foregroundStyle(Color.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .tag(section)
                    .keyboardShortcut(shortcutKey(for: section), modifiers: .command)
                }
            }
            .tint(Color.primaryBrand)
            .scrollContentBackground(.hidden)
            .background(Color.surface)
            .navigationSplitViewColumnWidth(min: 180, ideal: 212)
            .navigationTitle("Dinheiro")
            #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Sair", role: .destructive, action: onLogout)
                        .accessibilityIdentifier("app-navigation-logout")
                }
            }
            #else
            .safeAreaInset(edge: .bottom) {
                Button(role: .destructive) {
                    onLogout()
                } label: {
                    Label("Sair", systemImage: "rectangle.portrait.and.arrow.right")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .accessibilityIdentifier("app-navigation-logout")
            }
            #endif
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Seções do aplicativo")
        } detail: {
            detailPane
                #if os(macOS)
                // O aviso de câmbio medido na largura mínima não deve
                // impor sua altura à janela inteira e cortar a barra lateral.
                .frame(minHeight: 0, maxHeight: .infinity)
                #endif
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        NavigationStack {
            content(selection)
                .navigationTitle(selection.title)
        }
    }

    // MARK: - iOS compacto

    private var tabNavigation: some View {
        TabView(selection: $selection) {
            ForEach(AppSection.allCases) { section in
                NavigationStack {
                    content(section)
                        .navigationTitle(section.title)
                        .toolbar { Button("Sair", action: onLogout) }
                }
                .tabItem {
                    Label(section.title, systemImage: section.systemImage)
                }
                .tag(section)
            }
        }
    }

    // MARK: - Helpers

    /// Atalhos cmd+1..5 na ordem de AppSection.allCases.
    private func shortcutKey(for section: AppSection) -> KeyEquivalent {
        guard let index = AppSection.allCases.firstIndex(of: section) else { return "1" }
        let digits = ["1", "2", "3", "4", "5"]
        return KeyEquivalent(Character(digits[min(index, digits.count - 1)]))
    }
}

#if DEBUG
struct AppNavigation_Previews: PreviewProvider {
    static var previews: some View {
        AppNavigation(onLogout: {}) { section in
            Text(section.title)
        }
    }
}
#endif
