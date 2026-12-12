import SwiftUI

struct BenchmarkTile: View {
    let benchmark: BenchmarkDTO

    var body: some View {
        switch benchmark {
        case .unavailable:
            Text("Histórico insuficiente para comparar a carteira.")
        case .available(let days, let portfolio, let indices):
            Text("Janela consultada · \(days) dias").font(.subheadline)
            LabeledContent("Carteira", value: percent(portfolio.cumulativeReturnPercent))
            if indices.isEmpty {
                Text("Nenhum índice disponível.")
            }
            ForEach(indices.indices, id: \.self) { i in
                let index = indices[i]
                LabeledContent(index.name, value: index.observedPercent.map(percent) ?? "Sem observações")
            }
            Text("A API não confirma a moeda base nem as datas efetivas de cada série. A diferença em pontos percentuais está indisponível.")
                .font(.footnote).foregroundStyle(Color.muted)
        }
    }

    private func percent(_ value: Decimal) -> String {
        value.formatted(.number.locale(Locale(identifier: "pt_BR")).precision(.fractionLength(2))) + "%"
    }
}
