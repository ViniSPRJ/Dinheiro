import SwiftUI

struct ContentView: View {
    @State private var api: API?

    var body: some View {
        Group {
            if let api {
                Workspace(api: api) {
                    self.api = nil
                    Task { await api.logout() }
                }
            } else {
                LoginView { api = $0 }
            }
        }
        .tint(.primaryBrand)
        #if os(macOS)
        .frame(minWidth: 780, minHeight: 540)
        #endif
    }
}

private struct LoginView: View {
    let onLogin: (API) -> Void
    @AppStorage("server") private var server = ""
    @State private var address = ""
    @State private var email = ""
    @State private var password = ""
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        ZStack {
            Color.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label("Dinheiro", systemImage: "chart.line.uptrend.xyaxis")
                        .font(.largeTitle.bold())
                    Text("Entre com sua conta do Dinheiro.").foregroundStyle(Color.muted)
                    TextField("https://servidor/api", text: $address)
                        .accessibilityLabel("Endereço da API")
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                    TextField("E-mail", text: $email)
                        .textContentType(.username)
                        #if os(iOS)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        #endif
                    SecureField("Senha", text: $password)
                        .textContentType(.password)
                        .onSubmit(signIn)
                    if let message { Text(message).foregroundStyle(Color.danger) }
                    Button(action: signIn) {
                        Text(busy ? "Entrando…" : "Entrar").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(address.isEmpty || email.isEmpty || password.isEmpty)
                }
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .disabled(busy)
                .padding(28)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 20))
                .frame(maxWidth: 440)
                .padding()
                .padding(.top, 52)
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear { address = server }
    }

    private func signIn() {
        guard !busy, !email.isEmpty, !password.isEmpty else { return }
        busy = true
        message = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                let client = try API(address: address)
                try await client.login(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
                server = address
                password = ""
                onLogin(client)
            } catch {
                message = (error as? APIError ?? .unavailable).localizedDescription
            }
        }
    }
}

private enum SectionName: String, CaseIterable, Identifiable {
    case overview = "Visão geral", accounts = "Contas", entries = "Transações", portfolio = "Investimentos"
    var id: Self { self }
    var icon: String {
        switch self {
        case .overview: return "chart.bar"
        case .accounts: return "building.columns"
        case .entries: return "arrow.left.arrow.right"
        case .portfolio: return "chart.pie"
        }
    }
}

private struct Workspace: View {
    let api: API
    let logout: () -> Void
    @State private var selection: SectionName? = .overview
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var width
    #endif

    var body: some View {
        #if os(iOS)
        if width == .compact {
            TabView(selection: $selection) {
                ForEach(SectionName.allCases) { section in
                    NavigationStack { detail(section) }
                        .tabItem { Label(section.rawValue, systemImage: section.icon) }
                        .tag(Optional(section))
                }
            }
        } else {
            split
        }
        #else
        split
        #endif
    }

    private var split: some View {
        NavigationSplitView {
            List(SectionName.allCases, selection: $selection) { section in
                Label(section.rawValue, systemImage: section.icon).tag(section)
            }
            .navigationTitle("Dinheiro")
        } detail: {
            detail(selection ?? .overview)
        }
    }

    private func detail(_ section: SectionName) -> some View {
        Group {
            switch section {
            case .overview: Overview(api: api)
            case .accounts: AccountList(api: api)
            case .entries: TransactionList(api: api)
            case .portfolio: Investments(api: api)
            }
        }
        .navigationTitle(section.rawValue)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button(action: logout) { Label("Sair", systemImage: "rectangle.portrait.and.arrow.right") }
            }
        }
    }
}
