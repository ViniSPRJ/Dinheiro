import SwiftUI

/// Lista de contas: leitura via closure injetada, saldos ativos somente. Sem edição; atualizar recarrega a leitura.
/// Com câmbio para todas as contas ativas, mostra um único total consolidado na moeda selecionada e converte cada linha,
/// mantendo o valor original como secundário. Sem câmbio, mantém agrupamento e totais na moeda original.
struct AccountsScreen: View {
    let load: @Sendable () async throws -> AccountsDTO
    @ObservedObject var offline: OfflineBalances
    @State private var saved: (Date, [String: Decimal])?

    init(load: @escaping @Sendable () async throws -> AccountsDTO, offline: OfflineBalances = OfflineBalances()) {
        self.load = load
        self.offline = offline
    }

    @Environment(\.displayFX) private var fx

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
        VStack(spacing: 8) {
            Toggle("Manter saldos offline nesta sessão (até 24 h)", isOn: Binding(
                get: { offline.enabled },
                set: { enabled in
                    if enabled { offline.enable(); attempt += 1 }
                    else { saved = nil; offline.disable() }
                }
            ))
            .toggleStyle(.switch)
            .padding(.horizontal)
            if let warning = offline.warning { Text(warning).foregroundStyle(Color.warning) }
            if let (date, balances) = saved, offline.enabled {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    if (0..<CachePolicy.maxSnapshotAge).contains(context.date.timeIntervalSince(date)) {
                        VStack(alignment: .leading) {
                            Text("Offline · Saldos ativos em " + date.formatted()).font(.headline)
                            if balances.isEmpty { Text("Nenhum saldo ativo.") }
                            ForEach(balances.keys.sorted(), id: \.self) { code in
                                if let balance = balances[code] {
                                    Text(Money(balance).formatted(code)).monospacedDigit()
                                }
                            }
                        }
                        .padding().background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            content
        }
            .background(Color.bg)
            .environment(\.colorScheme, .dark)
            .navigationTitle("Contas")
            .task(id: attempt) {
                guard !Task.isCancelled else { return }
                saved = nil
                if isFailure || isBlank { phase = .loading }
                do {
                    try Task.checkCancellation()
                    let dto = try await load()
                    try Task.checkCancellation()
                    offline.save(dto.activeBalances)
                    phase = dto.accounts.isEmpty ? .empty : .loaded(dto)
                } catch is CancellationError {
                    // Ciclo cancelado (troca de tentativa/saída): manter estado.
                } catch {
                    guard !Task.isCancelled else { return }
                    if error as? APIError == .offline { saved = offline.read() }
                    if error as? APIError == .forbidden { offline.disable() }
                    phase = .failure("Não foi possível carregar as contas.")
                }
            }
            #if os(macOS)
            .focusedSceneValue(\.refreshDinheiro, retry)
            #endif
            .toolbar {
                ToolbarItem {
                    Button {
                        attempt += 1
                    } label: {
                        Label("Atualizar", systemImage: "arrow.clockwise")
                    }
                    .accessibilityHint("Recarrega a lista de contas")
                    // Cmd+R atualiza Contas. FinanceViews oculta o botão global nesta seção.
                    .keyboardShortcut("r", modifiers: .command)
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
        let active = dto.accounts.filter(isActiveAccount)
        let inactive = dto.accounts.filter { !isActiveAccount($0) }
        let consolidated = consolidatedTotal(of: active)
        let groups = Dictionary(grouping: active) {
            isCurrencyCode($0.currency) ? $0.currency : ""
        }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let consolidated {
                    // Um único total, na moeda selecionada. Sem totais por moeda para não duplicar.
                    MetricCard(title: "Saldo ativo consolidado · " + fx.code,
                               value: consolidated.formatted(.currency(code: fx.code).locale(Locale(identifier: "pt_BR"))))
                    ForEach(active) { account in
                        AccountRow(account: account, consolidated: true)
                    }
                } else {
                    if !active.isEmpty {
                        Text("Sem câmbio para todas as contas ativas: totais na moeda original.")
                            .font(.footnote)
                            .foregroundStyle(Color.muted)
                    }
                    ForEach(groups.keys.sorted(), id: \.self) { code in
                        if !code.isEmpty, let total = dto.activeBalances[code] {
                            MetricCard(title: "Saldo ativo · " + code,
                                       value: total.formatted(.currency(code: code).locale(Locale(identifier: "pt_BR"))))
                        } else {
                            Text("Moeda não informada").font(.headline)
                        }
                        ForEach(groups[code] ?? []) { account in
                            AccountRow(account: account, consolidated: false)
                        }
                    }
                }
                if !inactive.isEmpty {
                    Divider()
                    Text("Contas inativas e arquivadas").font(.headline)
                    ForEach(inactive) { account in
                        AccountRow(account: account, consolidated: consolidated != nil)
                    }
                }
            }
            // Recria as linhas ao alternar entre grupos originais e saldo convertido.
            .id(consolidated != nil)
            .padding(24)
        }
    }

    /// Soma dos saldos ativos na moeda selecionada. Nil se não houver conta ativa
    /// ou se alguma conta não tiver moeda válida ou câmbio: nesse caso não há total consolidado.
    private func consolidatedTotal(of active: [AccountsDTO.Account]) -> Decimal? {
        guard !active.isEmpty else { return nil }
        var total: Decimal = 0
        for account in active {
            guard let value = amountIn(account.currency, amount: account.currentBalance.value, fx: fx) else {
                return nil
            }
            total += value
        }
        return total
    }
}

private func isActiveAccount(_ account: AccountsDTO.Account) -> Bool {
    account.isActive && !account.isArchived
}

private func isCurrencyCode(_ code: String) -> Bool {
    code.wholeMatch(of: /[A-Z]{3}/) != nil
}

/// Valor na moeda selecionada. Nil se a moeda não for válida ou não houver câmbio.
private func amountIn(_ code: String, amount: Decimal, fx: DisplayFX) -> Decimal? {
    guard isCurrencyCode(code) else { return nil }
    if code == fx.code { return amount }
    return fx.convert(amount, from: code)
}

/// Linha de conta. Com `consolidated`, mostra o valor na moeda selecionada e, se convertido, o original abaixo.
private struct AccountRow: View {
    @Environment(\.displayFX) private var fx

    let account: AccountsDTO.Account
    let consolidated: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(account.name).fixedSize(horizontal: false, vertical: true)
                if let institution = account.institution, !institution.isEmpty {
                    Text(institution).font(.caption).foregroundStyle(Color.muted)
                }
            }
            Spacer(minLength: 0)
            balance
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var balance: some View {
        if isCurrencyCode(account.currency) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(primaryText)
                    .monospacedDigit().layoutPriority(1)
                    .foregroundStyle(account.currentBalance.value < 0 ? Color.danger : Color.text)
                if let original = originalText {
                    Text(original)
                        .font(.caption).monospacedDigit()
                        .foregroundStyle(Color.muted)
                }
            }
        } else {
            Text("Moeda não informada")
        }
    }

    private var primaryText: String {
        guard consolidated else { return account.currentBalance.formatted(account.currency) }
        // Sem câmbio, o próprio DisplayFX devolve o valor na moeda original.
        return fx.formatted(account.currentBalance.value, from: account.currency)
    }

    /// Valor original, mostrado só quando a linha foi convertida para outra moeda.
    private var originalText: String? {
        guard consolidated, account.currency != fx.code,
              amountIn(account.currency, amount: account.currentBalance.value, fx: fx) != nil else {
            return nil
        }
        return account.currentBalance.formatted(account.currency)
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
