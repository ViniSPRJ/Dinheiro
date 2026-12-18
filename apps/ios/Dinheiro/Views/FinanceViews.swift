import SwiftUI

struct FinanceViews: View {
    let section: AppSection
    let repository: FinanceRepository
    @EnvironmentObject private var offline: OfflineBalances
    @State private var entryDemo = false
    #if os(macOS)
    @State private var irpfVisible = false
    @State private var ledgerVisible = false
    @State private var weeklyDemo = false
    @State private var reserveDemo = false
    @State private var csvDemo = false
    @State private var advisorDemo = false
    #endif
    @State private var revision = 0

    var body: some View {
        screen
            .id(revision)
            #if os(macOS)
            .focusedSceneValue(\.refreshDinheiro, section == .accounts || section == .entries ? nil : { revision += 1 })
            #endif
            .sheet(isPresented: $entryDemo) {
                EntryForm()
                    #if os(macOS)
                    .frame(minWidth: 480, minHeight: 500)
                    #endif
            }
            #if os(macOS)
            .sheet(isPresented: $irpfVisible) { IRPFPreviewPanel(loadLedger: { try await repository.irpfTestHistory() }) }
            .sheet(isPresented: $ledgerVisible) { WealthLedgerPanel(repository: repository) }
            .sheet(isPresented: $weeklyDemo) {
                WeeklyPanel(loadReserves: repository.goalReserves,
                            loadHistory: repository.weeklyHistory,
                            isSessionAuthenticated: { MainActor.assumeIsolated { repository.isSessionActive } })
            }
            .sheet(isPresented: $reserveDemo) { ReservePreview(loadAuthenticated: { try await repository.liquidityTestPreview() }) }
            .sheet(isPresented: $csvDemo) { StatementCSVPreview(repository: repository, onImported: { revision += 1 }) }
            .sheet(isPresented: $advisorDemo) { AdvisorPreview() }
            #endif
            .toolbar {
                if section == .entries {
                    Button("Simular lançamento", systemImage: "plus.circle") { entryDemo = true }
                }
                #if os(macOS)
                if section == .entries {
                    Button("Importação", systemImage: "tablecells") { csvDemo = true }
                }
                if section == .portfolio {
                    Button("IRPF de exemplo", systemImage: "doc.text.magnifyingglass") { irpfVisible = true }
                        .help("Conferir declaração fictícia do IRPF 2026")
                        .accessibilityIdentifier("irpf-open")
                }
                if section == .overview || section == .accounts {
                    Button("Conciliação", systemImage: "checklist") { ledgerVisible = true }
                }
                if section == .overview {
                    Button("Painel semanal", systemImage: "calendar") { weeklyDemo = true }
                    Button("Liquidez", systemImage: "drop") { reserveDemo = true }
                    Button("Prévia do copiloto", systemImage: "sparkles") { advisorDemo = true }
                }
                #endif
                if section != .accounts && section != .entries {
                    Button { revision += 1 } label: {
                        Label("Atualizar", systemImage: "arrow.clockwise")
                    }
                    .keyboardShortcut("r", modifiers: .command)
                }
            }
    }

    @ViewBuilder private var screen: some View {
        switch section {
        case .overview:
            OverviewScreen(dashboard: repository.dashboard, flow: repository.cashFlow)
        case .accounts:
            AccountsScreen(load: repository.accounts, offline: offline)
        case .entries:
            StatementScreen(load: repository.statement)
        case .portfolio:
            PortfolioScreen(load: repository.portfolio, review: repository.dailyReview,
                            details: InvestmentDetails(dividends: repository.dividends,
                                                       benchmark: repository.benchmark, tax: repository.tax))
        case .planning:
            PlanningScreen(budgets: repository.budgets, goals: repository.goals, reserves: repository.goalReserves)
        }
    }
}
