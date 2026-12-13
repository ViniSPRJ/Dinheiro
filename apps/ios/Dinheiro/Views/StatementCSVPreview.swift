#if os(macOS)
import SwiftUI

/// Demonstração local de prévia CSV com dados fictícios. Não grava, não envia
/// e não concilia nada: o texto e o resultado existem só enquanto a folha está aberta.
struct StatementCSVPreview: View {
    /// Exemplo sintético de docs/apple/registros/importacao.md (cabeçalho + 5 linhas).
    static let sample = """
    origem;conta;data;descricao;moeda;valor
    a1;A;2026-12-10;Reembolso;BRL;20,00
    a2;C;2026-12-10;Livro;USD;-12,50
    a1;A;2026-12-10;Reembolso;BRL;20,00
    a3;A;2026-02-29;Data invalida;BRL;-5,00
    a4;C;2026-12-10;Moeda divergente;BRL;1,00
    """

    private static let prior = """
    origem;conta;data;descricao;moeda;valor
    a1;A;2026-12-10;Reembolso;BRL;20,00
    """
    @State private var comparePrevious = false
    private static let accounts: [String: String] = ["A": "BRL", "C": "USD"]

    @Environment(\.dismiss) private var dismiss
    @State private var text = StatementCSVPreview.sample
    @State private var report: StatementCSV.Report?
    @State private var formatMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            editor
            Toggle("Comparar com reembolso anterior fictício de R$ 20,00 na conta A", isOn: $comparePrevious)
                .onChange(of: comparePrevious) { _, _ in review() }
            actions
            results
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(16)
        .frame(minWidth: 560, idealWidth: 640, minHeight: 540, idealHeight: 600)
        .background(Color.bg)
        .foregroundColor(.text)
        .onAppear { review() }
        .onChange(of: text) { _, value in
            if value == Self.sample { review() } else { clearResult() }
        }
        .onDisappear {
            comparePrevious = false
            text = Self.sample
            clearResult()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Demonstração de importação CSV")
                .font(.headline)
            Text("Use apenas dados fictícios. Esta prévia local não cria lançamentos.")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.warning)
            Text("Mantenha o cabeçalho e separe as colunas por ponto e vírgula. Use AAAA-MM-DD e valores como -12,50 com hífen para débitos. Conta A em BRL e C em USD. Sem aspas.")
                .font(.caption)
                .foregroundColor(.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private var editor: some View {
        TextEditor(text: $text)
            .font(.system(.body, design: .monospaced))
            .scrollContentBackground(.hidden)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 8))
            .frame(minHeight: 120, maxHeight: 180)
            .accessibilityLabel("Texto CSV de demonstração")
            .accessibilityHint("Edite localmente. Use Rever para recalcular.")
    }

    private var actions: some View {
        HStack {
            Button("Restaurar exemplo") {
                comparePrevious = false
                text = Self.sample
                review()
            }
            Spacer()
            Button("Fechar") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            Button("Rever") {
                review()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .buttonStyle(.borderedProminent)
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityHint("Recalcula a prévia com o texto atual. Atalho Command Return.")
        }
    }

    @ViewBuilder private var results: some View {
        if let formatMessage {
            Label(formatMessage, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundColor(.danger)
                .accessibilityAddTraits(.isStaticText)
        } else if let report {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Text(summary(report)).font(.subheadline.bold())
                    totals(report)
                    ForEach(report.rows, id: \.line) { row in
                        rowView(row)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Text("Nenhum resultado. Clique em Rever para ver a prévia. Editar o texto oculta o resultado anterior.")
                .font(.callout)
                .foregroundColor(.muted)
        }
    }

    private func summary(_ report: StatementCSV.Report) -> String {
        let counts = Dictionary(grouping: report.rows, by: { $0.status })
        return [StatementCSV.Status.accepted, .duplicate, .review, .conflict, .rejected]
            .compactMap { status in counts[status].map { status.rawValue + " · " + String($0.count) } }
            .joined(separator: "     ")
    }

    private func totals(_ report: StatementCSV.Report) -> some View {
        HStack(alignment: .top, spacing: 32) {
            amountsColumn(title: "Créditos", amounts: report.credits)
            amountsColumn(title: "Débitos", amounts: report.debits)
        }
    }

    private func amountsColumn(title: String, amounts: [String: Decimal]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundColor(.muted)
            if amounts.isEmpty {
                Text("Nenhum")
                    .font(.body)
            }
            ForEach(amounts.sorted { $0.key < $1.key }, id: \.key) { entry in
                Text(Money(entry.value).formatted(entry.key))
                    .font(.body)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func rowView(_ row: StatementCSV.Row) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Linha \(row.line)")
                    .font(.caption.bold())
                Text(row.status.rawValue)
                    .font(.callout.weight(.semibold))
            }
            Text(row.original)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.muted)
                .textSelection(.enabled)
            if let normalized = row.normalized {
                Text("Normalizada: \(normalized)")
                    .font(.caption)
            }
            if let reason = row.reason {
                Text("Motivo: \(reason)")
                    .font(.caption)
                    .foregroundColor(.warning)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(rowLabel(row))
    }

    private func rowLabel(_ row: StatementCSV.Row) -> String {
        var parts = ["Linha \(row.line)", row.status.rawValue, row.original]
        if let normalized = row.normalized {
            parts.append("normalizada \(normalized)")
        }
        if let reason = row.reason {
            parts.append("motivo \(reason)")
        }
        return parts.joined(separator: ", ")
    }

    private func review() {
        do {
            report = try StatementCSV.preview(text, accounts: Self.accounts, existing: comparePrevious ? Self.prior : nil)
            formatMessage = nil
        } catch StatementCSV.Problem.size {
            report = nil
            formatMessage = "Use 1 a 1.000 linhas de dados, até 2 KiB por linha e 256 KiB no total."
        } catch {
            report = nil
            formatMessage = "Confira o cabeçalho e use ponto e vírgula, sem aspas ou campos de várias linhas."
        }
    }

    private func clearResult() {
        report = nil
        formatMessage = nil
    }
}
#endif
