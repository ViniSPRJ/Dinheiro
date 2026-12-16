#if os(macOS)
import SwiftUI

/// Folha separada para conferir o extrato revisado com o histórico de teste.
/// A comparação usa `PDFReconciliation` do Core e consulta o histórico de novo antes de calcular.
/// Não grava, não confirma e não exclui. Fechar, trocar de conta ou qualquer falha descarta a consulta.
struct PDFReconciliationPanel: View {
    let review: SantanderReview
    let repository: FinanceRepository

    private struct Comparison {
        let version: String
        let accountID: String
        let lines: [PDFReconciliation.Line]
    }

    /// Identidade da conta confirmada. A consulta seguinte precisa devolver a mesma.
    private struct AccountPin: Equatable {
        let id, name, kind, currency: String

        init(_ account: WealthLedger.Account) {
            id = account.id
            name = account.name
            kind = account.kind
            currency = account.currency
        }
    }

    @State private var ledger: WealthLedger?
    @State private var accountID = ""
    @State private var originConfirmed = false
    @State private var comparison: Comparison?
    @State private var loading = false
    @State private var message: String?
    @State private var generation = 0
    @State private var session = UUID()
    @State private var operation: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss

    private var accounts: [WealthLedger.Account] {
        ledger?.accounts.filter { $0.kind == "CHECKING" && $0.currency == "BRL" } ?? []
    }

    private var selectedAccount: WealthLedger.Account? {
        accounts.first { $0.id == accountID }
    }

    /// O resultado só aparece enquanto versão e conta forem as da consulta atual.
    private var visible: Comparison? {
        guard let ledger, let comparison, comparison.version == ledger.version,
              comparison.accountID == accountID else { return nil }
        return comparison
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Conferir com histórico de teste")
                    .font(.title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
                Text("Somente perfil de teste. O PDF e as linhas não são enviados. A consulta traz apenas o histórico de teste. Nada é gravado, confirmado ou excluído.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(ledger == nil ? "Consultar histórico de teste" : "Reconsultar") { consult() }
                        .disabled(loading)
                    if loading { ProgressView().controlSize(.small) }
                    Spacer()
                }
                if let ledger {
                    ledgerSection(ledger)
                        .disabled(loading)
                }
                if let visible {
                    resultList(visible)
                        .disabled(loading)
                } else if let message {
                    Text(message)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Os estados indicam correspondências no histórico consultado. Não confirmam nem excluem lançamentos e não provam duplicidade nem ausência definitiva.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 680, minHeight: 520)
        .onChange(of: accountID) { _, _ in
            comparison = nil
            originConfirmed = false
        }
        .onChange(of: originConfirmed) { _, confirmed in
            if !confirmed { comparison = nil }
        }
        .onDisappear { discard() }
    }

    @ViewBuilder private func ledgerSection(_ ledger: WealthLedger) -> some View {
        if ledger.coverageReady != true {
            Label("Histórico incompleto. Resolva as pendências antes de comparar.", systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.warning)
                .fixedSize(horizontal: false, vertical: true)
        } else if accounts.isEmpty {
            Text("Nenhuma conta corrente em BRL no histórico de teste.")
                .fixedSize(horizontal: false, vertical: true)
        } else {
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Conta corrente em BRL", selection: $accountID) {
                        Text("Escolha").tag("")
                        ForEach(accounts) { Text($0.name).tag($0.id) }
                    }
                    Toggle("Confirmo que este PDF é da mesma origem e conta", isOn: $originConfirmed)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Comparar consulta o histórico de novo antes de calcular.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Comparar linhas") { compare() }
                        .disabled(loading || accountID.isEmpty || !originConfirmed)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func resultList(_ comparison: Comparison) -> some View {
        let counts = Dictionary(grouping: comparison.lines, by: { $0.status }).mapValues { $0.count }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Linhas revisadas: \(comparison.lines.count)")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Text("Candidatos únicos: \(counts[.candidate, default: 0]) · Ambíguas: \(counts[.ambiguous, default: 0]) · Sem correspondência: \(counts[.noMatch, default: 0]) · Descrição diferente: \(counts[.differentDescription, default: 0])")
                .font(.callout)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(comparison.lines, id: \.index) { line in
                    lineRow(line)
                    Divider()
                }
            }
        }
    }

    private func lineRow(_ line: PDFReconciliation.Line) -> some View {
        let row = review.rows[line.index]
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Página \(row.page)").font(.caption).foregroundStyle(.secondary)
                Text(CivilDate.display(row.date) ?? row.date).monospacedDigit()
                Spacer(minLength: 8)
                Text(Money(row.amount).formatted("BRL")).monospacedDigit().fontWeight(.semibold)
            }
            Text(row.description).fixedSize(horizontal: false, vertical: true)
            Label(title(line.status), systemImage: symbol(line.status))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            if !line.candidates.isEmpty {
                DisclosureGroup("Candidatos (\(line.candidates.count))") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(line.candidates) { candidateRow($0) }
                    }
                    .padding(.top, 4)
                }
                .font(.callout)
            }
        }
    }

    private func candidateRow(_ entry: WealthLedger.Entry) -> some View {
        let day = CivilDay(serverDate: entry.date).flatMap { CivilDate.display($0.iso) } ?? entry.date
        let debit = entry.from == accountID
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(day).monospacedDigit()
                Text(entry.kind).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(Money(impact(of: entry, debit: debit)).formatted("BRL"))
                    .monospacedDigit()
                    .fontWeight(.semibold)
            }
            Text(entry.description)
                .fixedSize(horizontal: false, vertical: true)
            Text(debit
                 ? "Impacto na conta escolhida: débito pelo valor integral"
                 : "Impacto na conta escolhida: crédito líquido de juros")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Impacto assinado na conta escolhida: débito negativo, crédito líquido de juros.
    private func impact(of entry: WealthLedger.Entry, debit: Bool) -> Decimal {
        debit ? -entry.amount.value : entry.amount.value - entry.interest.value
    }

    private func title(_ status: PDFReconciliation.Status) -> String {
        switch status {
        case .noMatch: return "Sem lançamento correspondente no histórico consultado"
        case .candidate: return "Candidato único com a mesma descrição"
        case .ambiguous: return "Ambígua: mais de um candidato ou disputa entre linhas"
        case .differentDescription: return "Data e valor coincidem; descrição diferente"
        }
    }

    private func symbol(_ status: PDFReconciliation.Status) -> String {
        switch status {
        case .noMatch: return "minus.circle"
        case .candidate: return "checkmark.circle"
        case .ambiguous: return "questionmark.circle"
        case .differentDescription: return "exclamationmark.circle"
        }
    }

    /// Cancela o trabalho em curso e limpa todo o estado. Respostas tardias são ignoradas.
    private func discard() {
        operation?.cancel()
        operation = nil
        generation += 1
        session = UUID()
        loading = false
        ledger = nil
        accountID = ""
        originConfirmed = false
        comparison = nil
        message = nil
    }

    private func consult() {
        discard()
        loading = true
        let current = generation
        let token = session
        operation = Task {
            defer { if current == generation { loading = false } }
            do {
                let latest = try await repository.pdfTestHistory()
                try Task.checkCancellation()
                guard current == generation, token == session else { return }
                ledger = latest
            } catch {
                guard current == generation, token == session, !(error is CancellationError) else { return }
                discard()
                message = "Não foi possível consultar o histórico de teste. Nada foi gravado."
            }
        }
    }

    /// Limpa o resultado, consulta o histórico de novo e calcula só sobre o retorno novo.
    /// Se versão, data de referência, cobertura ou conta mudarem, descarta tudo e pede nova consulta.
    private func compare() {
        guard !loading, let previous = ledger, previous.coverageReady == true,
              let account = selectedAccount, originConfirmed else { return }
        let pin = AccountPin(account)
        let version = previous.version
        let asOf = previous.asOf
        comparison = nil
        message = nil
        operation?.cancel()
        generation += 1
        let current = generation
        let token = session
        loading = true
        operation = Task {
            defer { if current == generation { loading = false } }
            do {
                let fresh = try await repository.pdfTestHistory()
                try Task.checkCancellation()
                guard current == generation, token == session else { return }
                guard fresh.coverageReady == true, fresh.version == version, fresh.asOf == asOf,
                      let again = fresh.accounts.first(where: { $0.id == pin.id }),
                      AccountPin(again) == pin else {
                    discard()
                    message = "O histórico de teste mudou ou perdeu cobertura. Consulte novamente."
                    return
                }
                let lines = try PDFReconciliation.compare(review: review, ledger: fresh, accountID: pin.id)
                ledger = fresh
                comparison = Comparison(version: fresh.version, accountID: pin.id, lines: lines)
                message = nil
            } catch {
                guard current == generation, token == session, !(error is CancellationError) else { return }
                discard()
                message = "Não foi possível comparar com o histórico atual. Consulte novamente."
            }
        }
    }
}
#endif
