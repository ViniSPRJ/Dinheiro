import SwiftUI

struct FinanceViews: View {
    let section: AppSection
    let repository: FinanceRepository
    @State private var revision = 0

    var body: some View {
        screen
            .id(revision)
            .toolbar {
                if section != .accounts {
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
            // As rotas de análise não informam a moeda dos agregados.
            OverviewScreen(dashboard: repository.dashboard, flow: repository.cashFlow, currency: nil)
        case .accounts:
            AccountsScreen(load: repository.accounts)
        case .entries:
            StatementScreen(load: repository.statement)
        case .portfolio:
            PortfolioScreen(load: repository.portfolio, review: repository.dailyReview)
        }
    }
}
