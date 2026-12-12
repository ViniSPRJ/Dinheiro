import SwiftUI

/// Lista de contas: leitura via closure injetada, agrupamento por moeda,
/// saldos ativos somente. Sem edição; atualizar recarrega a leitura.
struct AccountsScreen: View {
    let load: @Sendable () async throws -> AccountsDTO

    // Uma tentativa por ciclo de carga; .task(id:) reinicia em "Atualizar".
    @State private var attempt = 0
    @State private var phase: Phase = .loading

    enum Phase {
        case loading
        case loaded(AccountsDTO)
        case empty
        case failure(String)
    }

    private static let emptyMessage = "Nenhuma conta encontrada."

    var body: some View {
        content
            .background(Color.bg)
            .environment(\.colorScheme, .dark)
            .navigationTitle("Contas")
            .task(id: attempt) {
                guard !Task.isCancelled else { return }
                if isFailure || isBlank { phase = .loading }
                do {
                    try Task.checkCancellation()
                    let dto = try await load()
                    try Task.checkCancellation()
                    phase = dto.accounts.isEmpty ? .empty : .loaded(dto)
                } catch is CancellationError {
                    // Ciclo cancelado (troca de tentativa/saída): manter estado.
                } catch {
                    guard !Task.isCancelled else { return }
                    phase = .failure("Não foi possível carregar as contas.")
                }
            }
            .toolbar {
                ToolbarItem {
                    Button {
                        attempt += 1
                    } label: {
                        Label("Atualizar", systemImage: "arrow.clockwise")
                    }
                    .accessibilityHint("Recarrega a lista de contas")
                }
            }
    }

    private var isFailure: Bool {
        if case .failure = phase { return true } else { return false }
    }

    private var isBlank: Bool {
        if case .empty = phase { return true } else { return false }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading:
            LoadStateView(state: .loading)
        case .empty:
            LoadStateView(state: .empty(Self.emptyMessage))
        case .failure(let message):
            LoadStateView(state: .failure(message, retry))
        case .loaded(let dto):
            list(dto)
        }
    }

    private func retry() { attempt += 1 }

    // MARK: - Lista

    private func list(_ dto: AccountsDTO) -> some View {
        let inactive = dto.accounts.filter { !$0.isActive || $0.isArchived }
        let groups = Dictionary(grouping: dto.accounts.filter { $0.isActive && !$0.isArchived }) {
            $0.currency.wholeMatch(of: /[A-Z]{3}/) == nil ? "" : $0.currency
        }
        let totals = dto.activeBalances
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(groups.keys.sorted(), id: \.self) { code in
                    if !code.isEmpty, let total = totals[code] {
                        MetricCard(title: "Saldo ativo · " + code,
                                   value: total.formatted(.currency(code: code).locale(Locale(identifier: "pt_BR"))))
                    } else {
                        Text("Moeda não informada").font(.headline)
                    }
                    ForEach(groups[code] ?? []) { account in row(account) }
                }
                if !inactive.isEmpty {
                    Divider()
                    Text("Contas inativas e arquivadas").font(.headline)
                    ForEach(inactive) { account in row(account) }
                }
            }
            .padding(24)
        }
    }

    private func row(_ account: AccountsDTO.Account) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(account.name).fixedSize(horizontal: false, vertical: true)
                if let institution = account.institution, !institution.isEmpty {
                    Text(institution).font(.caption).foregroundStyle(Color.muted)
                }
            }
            Spacer(minLength: 0)
            if account.currency.wholeMatch(of: /[A-Z]{3}/) != nil {
                Text(account.currentBalance.formatted(account.currency))
                    .monospacedDigit().layoutPriority(1)
                    .foregroundStyle(account.currentBalance.value < 0 ? Color.danger : Color.text)
            } else {
                Text("Moeda não informada")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
private func previewMoney(_ value: String) throws -> Money {
    try JSONDecoder().decode(Money.self, from: Data(value.utf8))
}

private actor PreviewRecovery {
    private var first = true

    func load() throws -> AccountsDTO {
        if first {
            first = false
            throw URLError(.notConnectedToInternet)
        }
        return AccountsDTO(accounts: [
            .init(id: "a", name: "Conta recuperada", institution: nil, currency: "BRL",
                  currentBalance: try previewMoney("100"), isActive: true, isArchived: false)
        ])
    }
}

struct AccountsScreen_Previews: PreviewProvider {
    static var previews: some View {
        let recovery = PreviewRecovery()
        Group {
            AccountsScreen(load: {
                AccountsDTO(accounts: [
                    .init(id: "a1", name: "Conta corrente principal", institution: "Banco Azul", currency: "BRL", currentBalance: try previewMoney("1250.00"), isActive: true, isArchived: false),
                    .init(id: "a2", name: "Reserva de emergência — poupança integrada ao banco digital", institution: "Banco Verde", currency: "BRL", currentBalance: try previewMoney("-340.90"), isActive: true, isArchived: false),
                    .init(id: "a3", name: "Brokerage", institution: "Invest Co", currency: "USD", currentBalance: try previewMoney("780.00"), isActive: true, isArchived: false),
                    .init(id: "a4", name: "Cartão encerrado", institution: "Banco Azul", currency: "BRL", currentBalance: try previewMoney("0"), isActive: false, isArchived: false),
                ])
            })
            AccountsScreen(load: { AccountsDTO(accounts: []) })
            AccountsScreen(load: { try await recovery.load() })
        }
        .background(Color.bg)
    }
}
#endif
