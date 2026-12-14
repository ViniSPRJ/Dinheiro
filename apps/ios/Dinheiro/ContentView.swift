import SwiftUI

struct ContentView: View {
    @StateObject private var session = SessionStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            if scenePhase != .active {
                Label("Dinheiro", systemImage: "lock.fill").font(.title)
            } else {
                switch session.phase {
                case .signedOut:
                    VStack(spacing: 16) {
                        if let notice = session.notice { Text(notice) }
                        #if os(macOS)
                        ScrollView {
                            LoginForm(signUp: session.signUp, signIn: session.signIn)
                                .frame(maxWidth: .infinity)
                        }
                        .defaultScrollAnchor(.center)
                        #else
                        LoginForm(signIn: session.signIn)
                        #endif
                    }
                    .padding()
                case .locked:
                    VStack(spacing: 18) {
                        Label("Sessão bloqueada", systemImage: "lock.fill").font(.title)
                        if let notice = session.notice { Text(notice) }
                        Button("Desbloquear", action: session.unlock)
                            .buttonStyle(.borderedProminent)
                            .disabled(session.unlocking)
                        Button("Sair e entrar novamente", action: session.signOut)
                    }
                    .padding()
                case .signedIn:
                    if let repository = FinanceRepository(session: session) {
                        AppNavigation(onLogout: session.signOut) { section in
                            CurrencyDisplay(repository: repository) {
                                FinanceViews(section: section, repository: repository).id(section)
                            }
                            .toolbar {
                                Button(action: session.lock) {
                                    Label("Bloquear", systemImage: "lock")
                                }
                            }
                        }
                        .environmentObject(session.offline)
                        .id(session.identity)
                        .privacySensitive()
                    }
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { session.lock() }
        }
        .onDisappear { session.signOut() }
        .tint(.primaryBrand)
        #if os(macOS)
        .frame(minWidth: 780, minHeight: 540)
        #endif
    }
}
