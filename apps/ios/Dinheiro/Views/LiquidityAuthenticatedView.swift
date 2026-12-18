#if os(macOS)
import SwiftUI

/// Liquidez sobre o perfil sintético de teste. Somente leitura: consulta `load`
/// (GET) e mantém tudo em `@State` descartável. Nada é gravado ou enviado.
struct LiquidityAuthenticatedView: View {
    let load: @Sendable () async throws -> LiquiditySnapshot
    let accent: Color

    @State private var review: LiquidityReview?
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var loadTask: Task<Void, Never>?
    @State private var displayCurrency = "BRL"
    @State private var details = false
    @State private var classifying = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let review {
                loaded(review)
            } else if loading {
                HStack(spacing: 12) {
                    ProgressView("Consultando liquidez de teste…")
                    Button("Cancelar consulta") { cancelLoad() }
                        .accessibilityIdentifier("liquidity-auth-cancel")
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Label(errorMessage ?? "Não foi possível consultar a liquidez de teste.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.warning)
                    Button("Tentar novamente") { startLoad() }
                        .accessibilityIdentifier("liquidity-auth-retry")
                }
            }
            Text("Somente leitura no perfil sintético de teste. Reclassificações ficam apenas em memória e são descartadas ao fechar.")
                .font(.callout).foregroundStyle(Color.muted)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { if review == nil && loadTask == nil { startLoad() } }
        .onDisappear {
            loadTask?.cancel(); loadTask = nil
            review = nil
            errorMessage = nil
            loading = true
            displayCurrency = "BRL"
            details = false
            classifying = false
        }
    }

    // MARK: - Carregamento

    private func startLoad() {
        loadTask?.cancel()
        review = nil
        errorMessage = nil
        loading = true
        classifying = false
        details = false
        let load = load
        loadTask = Task {
            do {
                let snapshot = try await load()
                try Task.checkCancellation()
                let next = try LiquidityReview(snapshot: snapshot)
                review = next
                displayCurrency = next.snapshot.currency
                loading = false
                loadTask = nil
            } catch {
                if Task.isCancelled { return }
                errorMessage = Self.message(for: error)
                loading = false
                loadTask = nil
            }
        }
    }

    private func cancelLoad() {
        loadTask?.cancel(); loadTask = nil
        review = nil
        errorMessage = "Consulta cancelada."
        loading = false
    }

    static func message(for error: Error) -> String {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return "Consulta cancelada." }
        switch error as? APIError {
        case .expired: return "Sessão expirada ou bloqueada. Entre novamente."
        case .forbidden: return "Acesso de teste da Liquidez não habilitado para esta sessão."
        case .invalidResponse: return "Os dados de liquidez não passaram na conferência de integridade."
        default: return "Não foi possível consultar a liquidez de teste."
        }
    }

    // MARK: - Formatação

    private func number(_ amount: Decimal) -> String {
        amount.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "pt_BR")))
    }

    private func date(_ iso: String) -> String { CivilDate.display(iso) ?? iso }

    /// Valor em centavos na moeda efetivamente exibida, ou `nil` se a conversão não existir.
    private func money(_ cents: Int64, _ review: LiquidityReview, in currency: String) -> String {
        let amount = Decimal(cents) / 100
        return money(amount, review, in: currency)
    }

    private func money(_ amount: Decimal, _ review: LiquidityReview, in currency: String) -> String {
        if let converted = review.convert(amount, to: currency) {
            return Money(converted).formatted(currency)
        }
        return Money(amount).formatted(review.snapshot.currency)
    }

    // MARK: - Conteúdo carregado

    @ViewBuilder private func loaded(_ review: LiquidityReview) -> some View {
        let origin = review.snapshot.currency
        let blocked = displayCurrency != origin && review.convert(1, to: displayCurrency) == nil
        let shown = blocked ? origin : displayCurrency
        let evaluation = Swift.Result { try review.evaluate() }
        let evaluated = try? evaluation.get()

        header(review)
        if blocked {
            Label("Câmbio PTAX ausente ou fora da data-base. Conversão para \(displayCurrency) bloqueada; exibindo cálculo independente em \(origin).",
                  systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.warning)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("liquidity-auth-fx-blocked")
        }
        VStack(alignment: .leading, spacing: 16) {
            switch evaluation {
            case .success(let result):
                if let coverage = result.coverage {
                    diagnosis(review, result, coverage, currency: shown)
                } else {
                    suspended(reasons: result.blockingReasons)
                }
            case .failure(let error):
                let reason = (error as? LiquidityReview.Problem) == .overflow
                    ? "Os valores excedem o limite seguro de cálculo (overflow)."
                    : "Não foi possível calcular a liquidez com estes dados."
                suspended(reasons: [reason])
            }
            Divider()
            Stepper("Meta de \(review.goalMonths) \(review.goalMonths == 1 ? "mês" : "meses")",
                    value: Binding(get: { review.goalMonths },
                                   set: { self.review?.goalMonths = $0 }),
                    in: 1...24)
                .fixedSize()
                .accessibilityIdentifier("liquidity-auth-goal")
            if let evaluated {
                Divider()
                DisclosureGroup("Como calculamos", isExpanded: $details) {
                    evidence(review, evaluated, displayCurrency: shown).padding(.top, 8)
                }
            }
            Divider()
            DisclosureGroup("Revisar classificação das despesas", isExpanded: $classifying) {
                classification(review).padding(.top, 8)
            }
        }
        .padding(24)
        .background(.background, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(.primary.opacity(0.10)))
        .shadow(color: .black.opacity(0.06), radius: 12, y: 5)
    }

    private func header(_ review: LiquidityReview) -> some View {
        let snapshot = review.snapshot
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Liquidez").font(.system(size: 32, weight: .medium, design: .serif))
                Text("Base \(date(snapshot.asOf)) · Versão \(snapshot.version.prefix(8)) · Moeda de origem \(snapshot.currency)")
                    .font(.callout).foregroundStyle(Color.muted)
            }
            Spacer()
            Picker("Moeda de exibição", selection: $displayCurrency) {
                Text("BRL").tag("BRL")
                Text("USD").tag("USD")
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 116)
            .accessibilityLabel("Moeda de exibição")
            .accessibilityIdentifier("liquidity-auth-currency")
            Button("Recarregar") { startLoad() }
                .accessibilityIdentifier("liquidity-auth-reload")
        }
    }

    private func diagnosis(_ review: LiquidityReview, _ result: LiquidityReview.Result,
                           _ coverage: ReserveCoverage, currency: String) -> some View {
        let months = number(coverage.months)
        let percent = number(coverage.progress * 100) + "%"
        let goal = "\(review.goalMonths) \(review.goalMonths == 1 ? "mês" : "meses")"
        let conclusion = coverage.gap > 0
            ? "Faltam \(money(coverage.gap, review, in: currency)) para atingir a meta."
            : "Você já atingiu a meta."
        let sentence = "Sua reserva de \(money(result.availableCents, review, in: currency)) cobre \(months) meses de despesas essenciais. Meta de \(goal). \(conclusion)"
        return VStack(alignment: .leading, spacing: 18) {
            Text(sentence)
                .font(.system(size: 16)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 12) {
                HStack {
                    Text("Reserva imediata").font(.headline)
                    Spacer()
                    Text(percent).foregroundStyle(accent).bold()
                }
                GeometryReader { geo in
                    let width = geo.size.width * CGFloat(NSDecimalNumber(decimal: coverage.progress).doubleValue)
                    ZStack(alignment: .leading) {
                        Capsule().fill(accent.opacity(0.15))
                        Capsule().fill(accent).frame(width: width)
                    }
                }.frame(height: 8).accessibilityHidden(true)
                HStack {
                    Text("Atual · \(months) meses")
                    Spacer()
                    Text("Meta · \(goal)")
                }.foregroundStyle(.secondary)
            }
            .padding(16)
            .background(accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Reserva imediata: \(percent) da meta, \(months) meses cobertos de \(goal)")
            LabeledContent("Reserva para atingir a meta", value: money(coverage.target, review, in: currency))
            if let monthly = result.monthlyBudgetCents {
                LabeledContent("Orçamento mensal essencial", value: money(monthly, review, in: currency))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("liquidity-auth-diagnosis")
    }

    private func suspended(reasons: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Diagnóstico suspenso", systemImage: "calendar.badge.exclamationmark").font(.headline)
            let list = reasons.isEmpty ? ["Não foi possível calcular a liquidez com estes dados."] : reasons
            ForEach(Array(list.enumerated()), id: \.offset) { _, reason in
                Text("• \(reason)").fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("liquidity-auth-suspended")
    }

    // MARK: - Evidências

    private func evidence(_ review: LiquidityReview, _ result: LiquidityReview.Result,
                          displayCurrency: String) -> some View {
        let snapshot = review.snapshot
        let origin = snapshot.currency
        let committedByAccount = Dictionary(grouping: snapshot.commitments, by: \.accountId)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Contas líquidas (valores na moeda de origem \(origin))").font(.headline)
            ForEach(snapshot.liquidAccounts) { account in
                Text("\(account.name) · \(Self.kindLabel(account.kind)) · \(Money(account.balance.value).formatted(origin))")
                ForEach(committedByAccount[account.id] ?? []) { item in
                    Text("   − \(item.name): \(Money(item.amount.value).formatted(origin))")
                        .foregroundStyle(.secondary)
                }
            }
            Text("\(Money(Decimal(result.liquidCents) / 100).formatted(origin)) − \(Money(Decimal(result.committedCents) / 100).formatted(origin)) = \(Money(Decimal(result.availableCents) / 100).formatted(origin))")
                .bold()
            Text("líquido − comprometido = disponível (moeda de origem)").foregroundStyle(.secondary)
            Divider()
            Text("Despesas por mês (moeda de origem)").font(.headline)
            ForEach(result.monthSummaries) { month in
                Text("\(month.month) · \(month.complete ? "completo" : "pendente") · essencial \(Money(Decimal(month.essentialCents) / 100).formatted(origin)) · não essencial \(Money(Decimal(month.nonEssentialCents) / 100).formatted(origin)) · transferência interna \(Money(Decimal(month.internalTransferCents) / 100).formatted(origin))")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let monthly = result.monthlyBudgetCents {
                Text("Média mensal essencial (arredondada para cima ao centavo): \(Money(Decimal(monthly) / 100).formatted(origin))").bold()
            }
            Text("Transferências internas e gastos não essenciais ficam fora da média.")
            Divider()
            Text("Data-base \(date(snapshot.asOf)) · origem em \(origin)")
            if let ptax = snapshot.ptax {
                Text("PTAX \(date(ptax.date)) · versão \(ptax.version) · taxa \(ptax.rate.value.formatted(.number.precision(.fractionLength(2...8)).locale(Locale(identifier: "pt_BR"))))")
                if displayCurrency != origin, ptax.date == snapshot.asOf {
                    let convertedAvailable = money(result.availableCents, review, in: displayCurrency)
                    if let monthly = result.monthlyBudgetCents {
                        Text("Exibição convertida em \(displayCurrency) pela PTAX: disponível \(convertedAvailable) · orçamento mensal \(money(monthly, review, in: displayCurrency)).")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Exibição convertida em \(displayCurrency) pela PTAX: disponível \(convertedAvailable).")
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("Câmbio PTAX ausente")
            }
        }.font(.callout).frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func kindLabel(_ kind: String) -> String {
        switch kind {
        case "CHECKING": return "Conta corrente"
        case "SAVINGS": return "Poupança"
        case "CASH": return "Dinheiro"
        default: return kind
        }
    }

    // MARK: - Classificação

    private func classification(_ review: LiquidityReview) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(review.snapshot.months) { bucket in
                Text("\(bucket.month)\(bucket.complete ? "" : " · pendente")").font(.headline)
                ForEach(bucket.entries) { entry in
                    HStack {
                        Text("\(entry.description) · \(date(entry.date)) · \(Money(entry.amount.value).formatted(entry.currency))")
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Picker(entry.description, selection: Binding(
                            get: { review.effectiveKind(for: entry) },
                            set: { kind in try? self.review?.reclassify(entryID: entry.id, to: kind) }
                        )) {
                            ForEach(LiquiditySnapshot.EntryKind.allCases, id: \.self) { kind in
                                Text(kind.label).tag(kind)
                            }
                        }
                        .labelsHidden().pickerStyle(.menu).fixedSize()
                        .accessibilityLabel("Classificação de \(entry.description)")
                        .accessibilityIdentifier("liquidity-auth-kind-\(entry.id)")
                    }
                }
            }
            if review.hasOverrides {
                Button("Restaurar classificações") { self.review?.resetClassifications() }
                    .accessibilityIdentifier("liquidity-auth-reset-class")
            }
        }
        .font(.callout).frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
