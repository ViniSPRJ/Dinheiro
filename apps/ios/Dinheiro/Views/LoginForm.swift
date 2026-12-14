import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Formulário de entrada: endereço do servidor, e-mail e senha.
/// Não persiste nada. Endereço, e-mail e senha vivem só no estado da view.
struct LoginForm: View {
    private let signUp: (@MainActor (URL, String, String) async throws -> Void)?
    @State private var registering = false
    @State private var confirmation = ""
    private let signIn: @MainActor (URL, String, String) async throws -> Void

    #if os(macOS)
    private enum Demo: String, Identifiable {
        case reserve, files, advisor
        var id: String { rawValue }
    }
    @State private var demo: Demo?
    #endif
    @State private var server = ""
    @State private var email = ""
    @State private var password = ""
    @State private var message: String?
    /// Tarefa em andamento. Enquanto existir, novos envios são ignorados.
    @State private var task: Task<Void, Never>?
    /// Identificador da tentativa atual. Tarefas antigas só mexem no estado se ainda forem a atual.
    @State private var attempt: UUID?

    init(signUp: (@MainActor (URL, String, String) async throws -> Void)? = nil,
         signIn: @escaping @MainActor (URL, String, String) async throws -> Void) {
        self.signUp = signUp
        self.signIn = signIn
    }

    private var serverURL: URL? { try? ServerAddress.validate(server) }
    private var serverInvalid: Bool { !server.isEmpty && serverURL == nil }
    private var inProgress: Bool { task != nil }
    private var canSubmit: Bool {
        serverURL != nil
            && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !password.isEmpty
            && (!registering || (password == confirmation && password.count >= 8 && password.utf8.count <= 72))
            && !inProgress
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            #if os(macOS)
            HStack(spacing: 12) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                Text("Dinheiro")
                    .font(.largeTitle.bold())
            }
            #else
            Label("Dinheiro", systemImage: "chart.line.uptrend.xyaxis")
                .font(.largeTitle.bold())
            #endif
            #if os(macOS)
            if signUp != nil {
                Picker("Acesso", selection: $registering) {
                    Text("Entrar").tag(false)
                    Text("Criar conta").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(inProgress)
                .onChange(of: registering) { _, _ in
                    password = ""
                    confirmation = ""
                    email = ""
                    message = nil
                }
            }
            #if DEBUG
            Button("Usar servidor local deste Mac") { server = "http://127.0.0.1:39471/api" }
                .controlSize(.regular).disabled(inProgress)
            #endif
            #endif
            Text(registering ? "Use outro e-mail para criar uma conta separada neste servidor." : "Entre com sua conta do Dinheiro.")
                .foregroundStyle(Color.muted)

            VStack(alignment: .leading, spacing: 6) {
                TextField("Servidor", text: $server, prompt: Text(verbatim: "https://servidor/api"))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Endereço da API")
                    .onChange(of: server) { _, _ in
                        email = ""
                        password = ""
                        confirmation = ""
                        message = nil
                    }
                    .disabled(inProgress)
                if serverInvalid {
                    Text(APIError.address.errorDescription ?? "")
                        .font(.footnote)
                        .foregroundStyle(Color.warning)
                }
            }

            TextField("E-mail", text: $email)
                .textFieldStyle(.roundedBorder)
                .textContentType(.username)
                .accessibilityLabel("E-mail")
                .disabled(inProgress)
                .onSubmit(submit)

            SecureField("Senha", text: $password)
                .textFieldStyle(.roundedBorder)
                .textContentType(registering ? .newPassword : .password)
                .accessibilityLabel("Senha")
                .disabled(inProgress)
                .onSubmit(submit)

            if registering {
                SecureField("Confirmar senha", text: $confirmation)
                    .textFieldStyle(.roundedBorder).textContentType(.newPassword)
                    .disabled(inProgress).onSubmit(submit)
                Text(!confirmation.isEmpty && confirmation != password ? "As senhas precisam coincidir." : "Mínimo de 8 caracteres e máximo de 72 bytes.")
                    .font(.footnote).foregroundStyle(Color.muted)
            }

            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Color.danger)
                    .accessibilityLabel("Erro: \(message)")
            }

            Button(action: submit) {
                HStack(spacing: 8) {
                    if inProgress {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(registering ? (inProgress ? "Criando…" : "Criar conta e entrar") : (inProgress ? "Entrando…" : "Entrar"))
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(!canSubmit)
            #if os(macOS)
            Divider()
            Text("Explorar sem conta").font(.headline)
            Text("Use exemplos fictícios neste Mac, sem enviar dados.")
                .font(.callout).foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Liquidez") { demo = .reserve }
                Button("Importação") { demo = .files }
                Button("Copiloto") { demo = .advisor }
            }
            .controlSize(.regular)
            .disabled(inProgress)
            .sheet(item: $demo) { selected in
                switch selected {
                case .reserve: ReservePreview()
                case .files: StatementCSVPreview()
                case .advisor: AdvisorPreview()
                }
            }
            #endif
        }
        .controlSize(.large)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(Color.text)
        .padding(24)
        .frame(maxWidth: 420, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
        .onDisappear {
            cancel()
            #if os(macOS)
            demo = nil
            #endif
        }
    }

    /// Envia uma única vez. Enter repetido ou clique durante o envio são ignorados.
    private func submit() {
        guard canSubmit, let url = serverURL else { return }
        let action = registering ? signUp : signIn
        guard let action else { return }
        let typedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let typedPassword = password
        let id = UUID()
        message = nil
        attempt = id
        task = Task { @MainActor in
            defer { finish(id) }
            do {
                // Tarefa cancelada antes de começar não chama signIn.
                try Task.checkCancellation()
                try await action(url, typedEmail, typedPassword)
            } catch {
                // Cancelamento não é erro para mostrar, e resultado de tentativa antiga é descartado.
                guard !Task.isCancelled, !(error is CancellationError), attempt == id else { return }
                if registering, let failure = error as? APIError,
                   failure == .unavailable || failure == .invalidResponse || failure == .expired {
                    message = "Não foi possível confirmar o cadastro. Tente entrar antes de criar a conta novamente."
                } else {
                    message = Self.message(for: error)
                }
            }
        }
    }

    /// Encerra a tentativa `id`. Se ela já não é a atual, não altera senha nem estado.
    private func finish(_ id: UUID) {
        guard attempt == id else { return }
        // Limpa a senha ao concluir, com sucesso ou não.
        password = ""
        confirmation = ""
        attempt = nil
        task = nil
    }

    /// Cancela o envio em andamento e apaga a senha ao sair da tela.
    private func cancel() {
        task?.cancel()
        task = nil
        attempt = nil
        password = ""
        confirmation = ""
    }

    /// Mensagem sem credenciais. Erros desconhecidos viram texto genérico.
    private static func message(for error: Error) -> String {
        if let apiError = error as? APIError, let text = apiError.errorDescription {
            return text
        }
        return "Não foi possível entrar. Tente novamente."
    }
}

#if DEBUG
struct LoginForm_Previews: PreviewProvider {
    static var previews: some View {
        // Ação sintética: sem rede, espera e conclui.
        LoginForm { _, _, _ in
            try await Task.sleep(for: .seconds(2))
        }
        .padding(24)
        .frame(width: 480, height: 360)
        .background(Color.bg)
        .previewLayout(.sizeThatFits)
    }
}
#endif
