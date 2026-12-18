#if os(macOS)
import SwiftUI

/// Painel sintético, 100% em memória: sem rede, sem gravação, sem dados reais.
struct ScopeValidityPanel: View {
    @Environment(\.dismiss) private var dismiss
    @State private var example = ScopeValidityExample()

    private var comparison: ClosingScopeComparison? { try? example.build() }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    controls
                    if let comparison {
                        statusCard(comparison)
                        if !comparison.beforeDiscrepancies.isEmpty || !comparison.afterDiscrepancies.isEmpty {
                            discrepancies(comparison)
                        }
                        HStack(alignment: .top, spacing: 16) {
                            closingSummary("Fechamento inicial", comparison.before,
                                           reconciled: comparison.beforeDiscrepancies.isEmpty)
                            closingSummary("Fechamento final", comparison.after,
                                           reconciled: comparison.afterDiscrepancies.isEmpty)
                        }
                        sources(comparison.after)
                    } else {
                        Label("Exemplo sintético inválido. Restaure o exemplo.", systemImage: "xmark.octagon")
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("scope-status")
                    }
                }
                .monospacedDigit()
                .padding(.trailing, 12)
            }
            Divider()
            footer
        }
        .padding(22)
        .frame(minWidth: 740, idealWidth: 800, minHeight: 540, idealHeight: 680)
        .onDisappear { example = ScopeValidityExample() }
    }

    // MARK: Cabeçalho e controles

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Validade por classe e perímetro").font(.title2.bold())
            Text("Os prazos abaixo valem apenas para o exemplo sintético. A política real de validade ainda precisa ser definida antes do piloto.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ensaio sintético").font(.headline)
            Picker("Fechamento final", selection: $example.closingDayOffset) {
                Text("17/12 (D+0)").tag(0)
                Text("18/12 (D+1)").tag(1)
                Text("19/12 (D+2)").tag(2)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("scope-day-offset")
            Toggle("Remover critério da classe Bem físico", isOn: $example.dropPhysicalAssetPolicy)
                .accessibilityIdentifier("scope-drop-policy")
            Toggle("Incluir referência fiscal histórica", isOn: $example.includeTaxReferenceSource)
                .accessibilityIdentifier("scope-tax-ref")
            Toggle("Incluir conta antiga no fechamento final (mudança de perímetro)", isOn: $example.includeOldAccountInAfter)
                .accessibilityIdentifier("scope-old-account")
            Toggle("Simular +R$ 10 no caixa e +R$ 10 na dívida", isOn: $example.simulateOffsettingMismatch)
                .accessibilityIdentifier("scope-mismatch")
        }
    }

    // MARK: Status

    private func statusCard(_ c: ClosingScopeComparison) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch c.status {
            case .comparable:
                Label("Fechamentos comparáveis", systemImage: "checkmark.circle").font(.headline)
                    .foregroundStyle(.green)
                Text("Variação econômica, separada por moeda:").font(.callout)
                ForEach(["BRL", "USD"], id: \.self) { currency in
                    if let value = c.economicDeltaByCurrency?[currency] {
                        LabeledContent(currency, value: money(value, currency))
                    }
                }
            case .blockedByCoverage:
                Label("Comparação bloqueada por cobertura/validade", systemImage: "exclamationmark.circle")
                    .font(.headline).foregroundStyle(.orange)
                reasonList("Fechamento inicial", c.before.blockingReasons)
                reasonList("Fechamento final", c.after.blockingReasons)
                if !c.perimeterChanges.isEmpty {
                    Divider()
                    Text("Mudança de perímetro também detectada:").font(.subheadline.bold())
                    ForEach(c.perimeterChanges) { change in
                        Text("• \(change.name): \(change.detail)").font(.callout)
                    }
                }
            case .blockedByPerimeterChange:
                Label("Comparação bloqueada por mudança de perímetro", systemImage: "exclamationmark.triangle")
                    .font(.headline).foregroundStyle(.orange)
                ForEach(c.perimeterChanges) { change in
                    Text("• \(change.name): \(change.detail)").font(.callout)
                }
                if let common = c.commonBase { commonBase(common) }
            case .blockedByReconciliation:
                Label("Comparação bloqueada por divergência com a referência", systemImage: "exclamationmark.triangle")
                    .font(.headline).foregroundStyle(.orange)
                Text("Diferenças que se anulam no líquido ainda impedem a conciliação: cada fonte é conferida individualmente.")
                    .font(.callout)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("scope-status")
    }

    @ViewBuilder
    private func reasonList(_ title: String, _ reasons: [String]) -> some View {
        if !reasons.isEmpty {
            Text(title).font(.subheadline.bold())
            ForEach(reasons, id: \.self) { Text("• \($0)").font(.callout) }
        }
    }

    private func commonBase(_ common: ClosingScopeComparison.CommonBasePreview) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            Text("Base comum consultiva (não substitui os fechamentos oficiais)").font(.subheadline.bold())
            Text("\(common.includedSourceIDs.count) fonte(s) comum(ns) · \(common.excludedChanges.count) fonte(s) excluída(s)")
                .font(.callout)
            if let delta = common.deltaByCurrency {
                ForEach(["BRL", "USD"], id: \.self) { currency in
                    if let value = delta[currency] {
                        LabeledContent("Variação na base comum · \(currency)", value: money(value, currency))
                    }
                }
            } else {
                Text("Variação da base comum indisponível: há fonte comum sem validade ou passivos sem confirmação.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func discrepancies(_ c: ClosingScopeComparison) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Divergências com a referência independente", systemImage: "exclamationmark.triangle")
                .font(.headline).foregroundStyle(.orange)
            Text("Diferenças que se anulam no líquido ainda impedem a conciliação.").font(.callout)
            discrepancyRows("Fechamento inicial", c.beforeDiscrepancies)
            discrepancyRows("Fechamento final", c.afterDiscrepancies)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityIdentifier("scope-discrepancies")
    }

    @ViewBuilder
    private func discrepancyRows(_ title: String, _ rows: [ScopedClosing.SourceDiscrepancy]) -> some View {
        if !rows.isEmpty {
            Text(title).font(.subheadline.bold())
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name).font(.callout.bold())
                    Text("Observado \(optionalMoney(row.observedCents, row.currency)) · Referência \(optionalMoney(row.referenceCents, row.referenceCurrency ?? row.currency)) · Delta \(optionalMoney(row.deltaCents, row.currency, signed: true))")
                        .font(.callout)
                    Text(row.reason).font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: Resumo e fontes

    private func closingSummary(_ title: String, _ closing: ScopedClosing, reconciled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(CivilDate.display(closing.date) ?? closing.date).foregroundStyle(.secondary)
            Text("\(closing.validCount)/\(closing.declaredCount) fontes válidas").font(.callout.bold())
            if let total = closing.completeTotalByCurrency, reconciled {
                Text("Total completo").font(.caption).foregroundStyle(.secondary)
                currencyRows(total)
            } else {
                Text(reconciled ? "Subtotal conhecido" : "Subtotal (não conciliado)")
                    .font(.caption).foregroundStyle(.secondary)
                currencyRows(closing.knownSubtotalByCurrency)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }

    private func currencyRows(_ values: [String: Int64]) -> some View {
        ForEach(["BRL", "USD"], id: \.self) { currency in
            LabeledContent(currency, value: values[currency].map { money($0, currency) } ?? "Indisponível")
        }
    }

    private func sources(_ closing: ScopedClosing) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Fontes do fechamento final").font(.headline)
            ForEach(closing.evaluated) { row in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(row.source.name).bold()
                        Spacer()
                        Text(row.signedCents.map { money($0, row.source.currency) } ?? "—")
                    }
                    Text("\(row.source.sourceClass.label) · Data \(CivilDate.display(row.source.asOf) ?? row.source.asOf) · \(policyText(row.source.sourceClass))")
                        .font(.caption).foregroundStyle(.secondary)
                    stateText(row.state)
                }
                .accessibilityElement(children: .combine)
                Divider()
            }
        }
    }

    @ViewBuilder
    private func stateText(_ state: SourceValidityPolicy.State) -> some View {
        switch state {
        case .valid(_, let expires):
            Text("Válida até \(CivilDate.display(expires) ?? expires)").font(.caption).foregroundStyle(.green)
        default:
            Label(state.issueDescription ?? "Pendente", systemImage: "exclamationmark.triangle")
                .font(.caption).foregroundStyle(.orange)
        }
    }

    private func policyText(_ sourceClass: SourceClass) -> String {
        var rules = example.policy.rules
        if example.dropPhysicalAssetPolicy { rules[.physicalAsset] = nil }
        guard let days = SourceValidityPolicy(rules: rules).maxAgeDays(for: sourceClass) else { return "Sem critério" }
        return days == 1 ? "Prazo de 1 dia" : "Prazo de \(days) dias"
    }

    // MARK: Rodapé

    private var footer: some View {
        HStack {
            Text("Exemplo sintético em memória. Fechar descarta as escolhas. Nada é gravado ou enviado.")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("Restaurar exemplo") { example = ScopeValidityExample() }
                .accessibilityIdentifier("scope-reset")
            Button("Fechar") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("scope-close")
        }
    }

    // MARK: Formatação

    private func money(_ cents: Int64, _ currency: String) -> String {
        Money(Decimal(cents) / 100).formatted(currency)
    }

    private func optionalMoney(_ cents: Int64?, _ currency: String, signed: Bool = false) -> String {
        guard let cents else { return "—" }
        let text = money(cents, currency)
        return signed && cents > 0 ? "+\(text)" : text
    }
}
#endif
