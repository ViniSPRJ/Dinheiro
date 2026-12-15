#if os(macOS)
import SwiftUI

struct WeeklyChangeAuditView: View {
    let history: WeeklyHistory
    let currency: String

    @State private var reference = WeeklyChangeAudit.Reference()
    @State private var confirmed = false
    @State private var report: WeeklyChangeAudit?
    @State private var failure: String?

    var body: some View {
        DisclosureGroup("Conferir parcelas da variação") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Use uma planilha fictícia independente. Informe datas em AAAA-MM-DD e valores como 35,00 ou -2,50, sem milhar. Nada será salvo.")
                    .font(.callout).foregroundStyle(.secondary)
                if history.flows != nil {
                    Text("Informe aportes e gastos sem sinal. O cálculo subtrai os gastos. Use o ajuste da decomposição detalhada.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if history.hasExchange {
                    Text("Separe o efeito das conversões à PTAX final do câmbio sobre o saldo inicial. Informe perdas com sinal negativo e mantenha as tarifas nos gastos.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                    GridRow {
                        TextField("De", text: $reference.start)
                        TextField("Até", text: $reference.end)
                    }
                    if history.flows != nil {
                        GridRow {
                            TextField("Aportes", text: $reference.inflow)
                            TextField("Rendimento", text: $reference.earnings)
                        }
                        GridRow {
                            TextField("Gastos", text: $reference.spending)
                            TextField("Câmbio sobre o saldo inicial", text: $reference.fx)
                        }
                        if history.hasExchange {
                            GridRow {
                                TextField("Efeito das conversões", text: $reference.exchange)
                                    .gridCellColumns(2)
                            }
                        }
                    } else {
                        GridRow {
                            TextField("Movimento de saldo", text: $reference.balance)
                            TextField("Câmbio", text: $reference.fx)
                        }
                    }
                    GridRow {
                        TextField("Ajuste de centavos", text: $reference.adjustment)
                        TextField("Variação total", text: $reference.change)
                    }
                }
                .textFieldStyle(.roundedBorder)
                Picker("Moeda da planilha", selection: $reference.currency) {
                    Text("Selecione").tag("")
                    Text("BRL").tag("BRL")
                    Text("USD").tag("USD")
                }.fixedSize()
                Toggle("Conferi o período, a moeda e a origem independente dos valores.", isOn: $confirmed)
                HStack {
                    Button("Comparar parcelas") { compare() }.disabled(!confirmed)
                    Button("Limpar") { clear() }
                }
                if let failure { Text(failure).foregroundStyle(.orange) }
                if let report {
                    Label(report.matches ? "As parcelas e o total conferem." : "Conferência bloqueada por divergência.",
                          systemImage: report.matches ? "checkmark.circle" : "exclamationmark.triangle")
                    Text("Diferenças em \(currency) · sistema menos planilha").font(.caption)
                    ForEach(report.rows) { row in
                        LabeledContent(row.id, value: Money(row.delta).formatted(currency))
                            .monospacedDigit()
                            .foregroundStyle(row.delta == 0 ? Color.primary : Color.orange)
                    }
                    Text("A conferência se limita à variação. Não valida o patrimônio.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 8)
        }
        .privacySensitive()
        .onChange(of: reference) { invalidate() }
        .onChange(of: confirmed) { if !confirmed { invalidate() } }
        .onDisappear { clear() }
    }

    private func compare() {
        report = nil
        failure = nil
        do {
            report = try WeeklyChangeAudit(history: history, currency: currency, reference: reference, confirmed: confirmed)
        } catch {
            failure = error.localizedDescription
        }
    }

    private func invalidate() {
        report = nil
        failure = nil
        confirmed = false
    }

    private func clear() {
        reference = .init()
        invalidate()
    }
}
#endif
