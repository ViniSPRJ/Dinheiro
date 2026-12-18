#if os(macOS)
import SwiftUI

/// A simulação pertence só a esta página. Voltar descarta as divergências.
struct IRPFWealthView: View {
    let preview: IRPFPreview
    @State private var simulateMismatch = false

    var body: some View {
        if let wealth = try? IRPFWealth(preview: preview, simulateMismatch: simulateMismatch) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Patrimônio em \(CivilDate.display(IRPFWealth.asOf) ?? IRPFWealth.asOf)").font(.title3.bold())
                        Text("A carteira já inclui o fundo. Somamos os bens novos e descontamos as dívidas.")
                            .foregroundStyle(Color.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(wealth.totalCents == nil ? "Subtotal conhecido" : "Patrimônio líquido")
                            .foregroundStyle(Color.muted)
                        Text(amount(wealth.totalCents ?? wealth.subtotalCents))
                            .font(.title.bold()).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("irpf-wealth-total")
                }
                VStack(spacing: 10) {
                    HStack {
                        Text("Item e fonte")
                        Spacer()
                        column("Observado")
                        column("Referência")
                        column("Diferença")
                    }
                    .font(.callout).foregroundStyle(Color.muted)
                    ForEach(wealth.rows) { row in
                        Divider()
                        source(row)
                    }
                }
                .padding(14)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
                Text("Referência fictícia em BRL para a mesma data. Cada diferença é o valor observado menos a referência.")
                    .foregroundStyle(Color.muted).font(.callout)
                if !preview.debtsCovered {
                    Label("Volte à revisão e confirme a cobertura das dívidas.", systemImage: "exclamationmark.circle")
                        .foregroundStyle(Color.warning)
                }
                if wealth.totalCents != nil {
                    Label("Todas as fontes conferem com a referência.", systemImage: "checkmark.circle")
                        .foregroundStyle(Color.success)
                } else if simulateMismatch {
                    Label("As diferenças se anulam no saldo, mas impedem a conciliação.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.warning)
                }
                Divider()
                Toggle("Simular R$ 10 a mais na carteira e no saldo devedor", isOn: $simulateMismatch)
                    .accessibilityIdentifier("irpf-mismatch")
                    .disabled(!simulateMismatch && wealth.totalCents == nil)
                Text(simulateMismatch ? "Voltar à revisão descarta a simulação." :
                        wealth.totalCents == nil ? "Resolva as pendências na revisão para liberar a simulação." :
                        "O teste altera somente os valores observados nesta tela.")
                    .font(.callout).foregroundStyle(Color.muted)
            }
        } else {
            Label("Não foi possível conferir os valores. Volte à revisão.", systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.warning)
        }
    }

    private func source(_ row: IRPFWealth.Row) -> some View {
        let observed = row.cents.map(amount)
        let reference = amount(row.referenceCents)
        let difference = row.deltaCents.map { ($0 > 0 ? "+" : "") + amount($0) }
        let labels: [String?] = [
            row.name, row.source,
            "Observado " + (observed ?? "indisponível"),
            "Referência " + reference,
            "Diferença " + (difference ?? "indisponível"),
            row.issue
        ]
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(row.name).bold()
                Spacer()
                column(observed ?? "—")
                column(reference)
                column(difference ?? "—")
                    .foregroundStyle((row.deltaCents ?? 0) == 0 ? Color.text : Color.warning)
            }
            Text(row.source).font(.callout).foregroundStyle(Color.muted)
            if let issue = row.issue {
                Label(issue, systemImage: "exclamationmark.circle").foregroundStyle(Color.warning)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(labels.compactMap { $0 }.joined(separator: ", "))
    }

    private func column(_ text: String) -> some View {
        Text(text).monospacedDigit().frame(width: 116, alignment: .trailing)
    }

    private func amount(_ cents: Int64) -> String {
        Money(Decimal(cents) / 100).formatted("BRL")
    }
}
#endif
