import SwiftUI
import Charts


struct CashFlowChartView: View {
    var data: [FlowPoint]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Fluxo de Caixa").font(.caption).bold().foregroundColor(.muted).textCase(.uppercase)
            Chart {
                ForEach(data) { point in
                    BarMark(x: .value("Mês", String(point.month.suffix(2)) + "/" + String(point.month.prefix(4).suffix(2))), y: .value("Renda", point.income))
                        .foregroundStyle(Color.success)
                        .position(by: .value("Tipo", "Receitas"))
                    BarMark(x: .value("Mês", String(point.month.suffix(2)) + "/" + String(point.month.prefix(4).suffix(2))), y: .value("Gastos", point.expenses))
                        .foregroundStyle(Color.danger)
                        .position(by: .value("Tipo", "Despesas"))
                }
            }
            .frame(height: 200)
            HStack {
                Label("Receitas", systemImage: "square.fill").foregroundStyle(Color.success)
                Label("Despesas", systemImage: "square.fill").foregroundStyle(Color.danger)
            }.font(.caption)
        }
        .padding(16)
        .background(Color.surface)
        .cornerRadius(12)
    }
}
