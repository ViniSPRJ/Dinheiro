#if os(macOS)
import SwiftUI

/// Mapeia um extrato bancário sintético (texto delimitado por ponto e vírgula, sem aspas,
/// de 3 a 12 colunas, cabeçalho na primeira linha) para o CSV padrão de `StatementCSV`.
/// Tudo acontece em memória: o painel não grava, não envia e não cria lançamentos.
/// A conversão é delegada a `BankMapping.convert(_:)`; o texto gerado vai para `onApply`.
struct BankMappingPanel: View {
    let source: String
    let onApply: (String) -> Void
    let onCancel: () -> Void

    @State private var parsed = Parsed()
    @State private var loaded = false
    @State private var suggestion = BankMapping()
    @State private var mapping = BankMapping()
    @State private var convertError: String?

    /// Azul violeta: preenchimento de controles (contraste 5,3:1 com texto branco).
    private let violet = Color(hex: 0x5B5BD6)
    /// Azul violeta claro para texto pequeno sobre o fundo escuro (contraste acima de 7:1).
    private let violetText = Color(hex: 0xA5ABFF)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 28)
                .padding(.top, 24)
                .padding(.bottom, 16)
            Divider().overlay(Color.muted.opacity(0.25))
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .top, spacing: 28) {
                        columnsSection
                            .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 22) {
                            interpretationSection
                            accountSection
                        }
                        .frame(width: 236, alignment: .leading)
                    }
                    sampleSection
                    issuesSection
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 20)
            }
            Divider().overlay(Color.muted.opacity(0.25))
            footer
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
        }
        .frame(width: 680, height: 560)
        .background(Color.bg)
        .foregroundStyle(Color.text)
        .tint(violet)
        .environment(\.colorScheme, .dark)
        .onAppear(perform: load)
        .onChange(of: source) { _, _ in load() }
        .onChange(of: mapping) { _, _ in convertError = nil }
    }

    // MARK: - Cabeçalho editorial

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("IMPORTAÇÃO LOCAL · DADOS FICTÍCIOS")
                .font(.caption2.weight(.semibold))
                .tracking(1.4)
                .foregroundStyle(violetText)
            Text("Mapear extrato do banco")
                .font(.system(size: 26, weight: .semibold, design: .serif))
                .accessibilityAddTraits(.isHeader)
            Text("Indique onde estão a data, a descrição e o valor. A conversão é local. Nada é gravado ou enviado.")
                .font(.callout)
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func sectionTitle(_ title: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(.title3, design: .serif).weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Colunas

    private var columnsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionTitle("Colunas", detail: suggestionNote)
                Spacer(minLength: 8)
                Button("Restaurar sugestão") { restoreSuggestion() }
                    .buttonStyle(.link)
                    .font(.caption)
                    .foregroundStyle(violetText)
                    .disabled(!loaded || !parsed.headersUsable || matchesSuggestion)
                    .help("Volta às colunas e ao formato sugeridos pelo cabeçalho. A conta escolhida é mantida.")
            }
            ForEach(Role.allCases, id: \.self) { role in
                columnPicker(role)
            }
        }
    }

    private var suggestionNote: String {
        guard loaded, parsed.headersUsable else { return "Disponível quando o cabeçalho for válido." }
        let recognized = Role.allCases.contains { suggestion[keyPath: $0.keyPath] >= 0 }
        if !recognized { return "Nenhuma coluna reconhecida pelo nome. Escolha cada uma." }
        return matchesSuggestion
            ? "Sugestão feita pelos nomes do cabeçalho. Confira com a amostra."
            : "Mapeamento ajustado por você."
    }

    static func hasUnsupportedColumns(_ source: String) -> Bool {
        !Parsed(source).unsupported.isEmpty
    }

    private func columnPicker(_ role: Role) -> some View {
        let optional = role.isOptional && suggestion.id < 0
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(role.title)
                    .font(.callout.weight(.medium))
                Text(optional ? "Opcional" : "Obrigatória")
                    .font(.caption2)
                    .foregroundStyle(Color.muted)
            }
            .frame(width: 92, alignment: .leading)
            .accessibilityHidden(true)

            Picker(selection: Binding(
                get: { mapping[keyPath: role.keyPath] },
                set: { mapping[keyPath: role.keyPath] = $0 }
            )) {
                Text(optional ? "Sem identificador" : "Escolher coluna…").tag(-1)
                Divider()
                ForEach(parsed.headers.indices, id: \.self) { index in
                    Text(optionLabel(index)).tag(index)
                }
            } label: {
                Text("Coluna de \(role.noun)")
            }
            .labelsHidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .disabled(!parsed.headersUsable)
            .accessibilityHint(optional
                ? "Opcional. Ajuda a reconhecer linhas repetidas."
                : "Obrigatória.")
        }
    }

    private func optionLabel(_ index: Int) -> String {
        let base = "\(index + 1) · \(parsed.name(index))"
        guard let example = parsed.values(index).first else { return base }
        return base + " — ex.: " + Self.clipped(example, to: 22)
    }

    // MARK: - Interpretação e conta

    private var interpretationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Interpretação")
            labeled("Valores", caption: mapping.decimalComma
                    ? "Ponto separa milhar e vírgula separa centavos."
                    : "Vírgula separa milhar e ponto separa centavos.") {
                Picker("Formato dos valores", selection: $mapping.decimalComma) {
                    Text("1.234,56")
                        .accessibilityLabel("Vírgula decimal, como 1.234,56")
                        .tag(true)
                    Text("1,234.56")
                        .accessibilityLabel("Ponto decimal, como 1,234.56")
                        .tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            labeled("Datas", caption: mapping.dayFirst
                    ? "Dia, mês e ano separados por barras."
                    : "Ano, mês e dia separados por hífens.") {
                Picker("Formato das datas", selection: $mapping.dayFirst) {
                    Text("DD/MM/AAAA")
                        .accessibilityLabel("Dia, mês e ano, como 31/12/2026")
                        .tag(true)
                    Text("AAAA-MM-DD")
                        .accessibilityLabel("Ano, mês e dia, como 2026-12-31")
                        .tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Conta", detail: "Confirme a conta e a moeda.")
            Picker("Conta de destino", selection: $mapping.account) {
                Text("Escolher").tag("")
                Text("A · BRL")
                    .accessibilityLabel("Conta A, em reais")
                    .tag("A")
                Text("C · USD")
                    .accessibilityLabel("Conta C, em dólares")
                    .tag("C")
            }
            .pickerStyle(.radioGroup)
            .horizontalRadioGroupLayout()
            .labelsHidden()
            .accessibilityHint("Obrigatória. Todas as linhas irão para esta conta sintética.")
        }
    }

    private func labeled<Content: View>(_ title: String, caption: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.callout.weight(.medium))
                .accessibilityHidden(true)
            content()
            Text(caption)
                .font(.caption2)
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Amostra

    private var sampleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Amostra", detail: sampleDetail)
            if loaded, parsed.headersUsable {
                sampleTable
            } else {
                Text("A amostra aparece quando o cabeçalho tiver de 3 a 12 colunas.")
                    .font(.callout)
                    .foregroundStyle(Color.muted)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private var sampleDetail: String {
        guard loaded, parsed.headersUsable else { return "Primeiras linhas do texto de origem." }
        let shown = min(parsed.rows.count, Parsed.sampleSize)
        return "\(Self.count(shown, "linha", "linhas")) de \(parsed.dataCount) · colunas em violeta serão usadas. As demais serão ignoradas."
    }

    private var sampleTable: some View {
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(parsed.headers.indices, id: \.self) { index in
                        headerCell(index)
                    }
                }
                ForEach(Array(parsed.rows.prefix(Parsed.sampleSize).enumerated()), id: \.offset) { offset, cells in
                    Divider().overlay(Color.muted.opacity(0.2))
                    HStack(spacing: 0) {
                        ForEach(parsed.headers.indices, id: \.self) { index in
                            valueCell(index < cells.count ? cells[index] : "", column: index)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(rowLabel(line: offset + 2, cells: cells))
                }
            }
        }
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.muted.opacity(0.2)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Amostra do extrato")
    }

    private func headerCell(_ index: Int) -> some View {
        let roles = roles(for: index)
        let blocked = parsed.blocked(index)
        let badge = blocked.map { "NÃO SUPORTADA · " + $0.badge.uppercased() }
            ?? (roles.isEmpty ? "IGNORADA" : roles.map { $0.title.uppercased() }.joined(separator: " + "))
        let badgeColor: Color = blocked != nil ? .danger : (roles.isEmpty ? .muted : violetText)
        return VStack(alignment: .leading, spacing: 3) {
            Text(badge)
                .font(.caption2.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(badgeColor)
                .lineLimit(1)
            Text(parsed.name(index))
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(width: Self.cellWidth, alignment: .leading)
        .background(cellTint(index))
        .help(parsed.name(index))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(columnLabel(index))
    }

    private func valueCell(_ value: String, column: Int) -> some View {
        let used = !roles(for: column).isEmpty
        return Text(value.isEmpty ? "—" : value)
            .font(.system(.callout, design: .monospaced))
            .foregroundStyle(used ? Color.text : Color.muted)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(width: Self.cellWidth, alignment: .leading)
            .background(cellTint(column))
            .help(value)
    }

    private func cellTint(_ column: Int) -> Color {
        if parsed.blocked(column) != nil { return Color.danger.opacity(0.12) }
        return roles(for: column).isEmpty ? .clear : violet.opacity(0.18)
    }

    private func columnLabel(_ index: Int) -> String {
        var text = "Coluna \(index + 1), \(parsed.name(index))"
        if let blocked = parsed.blocked(index) {
            text += ", não suportada: \(blocked.badge.lowercased())"
        } else {
            let roles = roles(for: index)
            text += roles.isEmpty ? ", ignorada" : ", usada como " + Self.joined(roles.map(\.noun))
        }
        return text
    }

    private func rowLabel(line: Int, cells: [String]) -> String {
        let parts = parsed.headers.indices.map { index -> String in
            let value = index < cells.count && !cells[index].isEmpty ? cells[index] : "vazio"
            return "\(parsed.name(index)) \(value)"
        }
        return "Linha \(line): " + parts.joined(separator: ", ")
    }

    // MARK: - Pendências

    private var issuesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Antes de preparar")
            let items = issues
            if loaded, items.isEmpty {
                Label("Tudo certo. A prévia mostra cada linha antes de qualquer lançamento.",
                      systemImage: "checkmark.circle")
                    .font(.callout)
                    .foregroundStyle(Color.success)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(items) { issue in
                        issueRow(issue)
                    }
                }
            }
        }
    }

    private func issueRow(_ issue: Issue) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: issue.severity.symbol)
                .foregroundStyle(issue.severity.color)
                .accessibilityHidden(true)
            Text(issue.text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(issue.severity.spoken + ": " + issue.text)
    }

    // MARK: - Rodapé

    private var footer: some View {
        HStack(spacing: 12) {
            footerStatus
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Cancelar", role: .cancel) { onCancel() }
                .keyboardShortcut(.cancelAction)
            Button("Preparar prévia") { prepare() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!canPrepare)
                .help(canPrepare
                      ? "Converte para o CSV padrão e abre a prévia. Nada é gravado."
                      : "Resolva as pendências para continuar.")
                .accessibilityHint(canPrepare
                    ? "Converte o extrato e abre a prévia local."
                    : "Indisponível. " + (blockers.first?.text ?? ""))
        }
    }

    @ViewBuilder private var footerStatus: some View {
        if let convertError {
            Label(convertError, systemImage: "xmark.octagon")
                .font(.callout)
                .foregroundStyle(Color.danger)
                .lineLimit(3)
                .accessibilityLabel("Erro na conversão: " + convertError)
        } else if !loaded {
            EmptyView()
        } else if blockers.isEmpty {
            Text("Pronto: \(Self.count(parsed.dataCount, "linha será convertida", "linhas serão convertidas")).")
                .font(.callout)
                .foregroundStyle(Color.muted)
        } else {
            Text("\(Self.count(blockers.count, "pendência", "pendências")) antes da prévia.")
                .font(.callout)
                .foregroundStyle(Color.muted)
        }
    }

    // MARK: - Regras

    private var canPrepare: Bool { loaded && blockers.isEmpty }

    private var blockers: [Issue] { issues.filter { $0.severity != .warning } }

    private var issues: [Issue] {
        guard loaded else { return [] }
        if let problem = parsed.problem {
            return [Issue(id: "source", text: problem, severity: .error)]
        }
        var list = [Issue]()

        for column in parsed.unsupported {
            list.append(Issue(id: "blocked-\(column.index)",
                              text: column.kind.message(column: quoted(column.index)),
                              severity: .error))
        }

        let width = parsed.headers.count
        if Role.allCases.contains(where: {
            let value = mapping[keyPath: $0.keyPath]
            return value < -1 || value >= width
        }) {
            list.append(Issue(id: "range", text: "Uma coluna escolhida não existe neste extrato. Escolha de novo.",
                              severity: .error))
        }

        let chosen = Dictionary(grouping: Role.allCases.filter { mapping[keyPath: $0.keyPath] >= 0 },
                                by: { mapping[keyPath: $0.keyPath] })
        for (column, roles) in chosen.sorted(by: { $0.key < $1.key }) where roles.count > 1 {
            list.append(Issue(id: "dup-\(column)",
                              text: "A coluna \(quoted(column)) foi escolhida para \(Self.joined(roles.map(\.noun))). Use uma coluna para cada papel.",
                              severity: .error))
        }

        let missing = Role.allCases.filter { (!$0.isOptional || suggestion.id >= 0) && mapping[keyPath: $0.keyPath] == -1 }
        if !missing.isEmpty {
            list.append(Issue(id: "missing",
                              text: "Escolha a coluna de \(Self.joined(missing.map(\.noun))).",
                              severity: .pending))
        }

        switch mapping.account {
        case "A", "C": break
        case "": list.append(Issue(id: "account", text: "Escolha a conta de destino: A em BRL ou C em USD.",
                                   severity: .pending))
        default: list.append(Issue(id: "account", text: "Conta não suportada. Use A em BRL ou C em USD.",
                                   severity: .error))
        }

        if parsed.irregularCount > 0 {
            let lines = parsed.irregular.map(String.init).joined(separator: ", ")
            let more = parsed.irregularCount > parsed.irregular.count ? "…" : ""
            list.append(Issue(id: "irregular",
                              text: "\(Self.count(parsed.irregularCount, "linha tem", "linhas têm")) número de colunas diferente do cabeçalho (linha \(lines)\(more)). A conversão pode recusá-las.",
                              severity: .warning))
        }
        list.append(contentsOf: formatWarnings)
        return list
    }

    /// Avisos não bloqueantes: a amostra parece contradizer a interpretação escolhida.
    private var formatWarnings: [Issue] {
        var list = [Issue]()
        let dates = parsed.values(mapping.date)
        if let bad = dates.first(where: { !Self.matchesDate($0, dayFirst: mapping.dayFirst) }) {
            list.append(Issue(id: "date-format",
                              text: "A data “\(Self.clipped(bad, to: 24))” não segue \(mapping.dayFirst ? "DD/MM/AAAA" : "AAAA-MM-DD"). Confira o formato das datas.",
                              severity: .warning))
        }
        let amounts = parsed.values(mapping.amount)
        if let bad = amounts.first(where: { !Self.matchesAmount($0, decimalComma: mapping.decimalComma) }) {
            list.append(Issue(id: "amount-format",
                              text: "O valor “\(Self.clipped(bad, to: 24))” não segue \(mapping.decimalComma ? "1.234,56" : "1,234.56"). Confira o formato dos valores.",
                              severity: .warning))
        } else if amounts.count >= 2, !amounts.contains(where: { $0.hasPrefix("-") }) {
            list.append(Issue(id: "amount-sign",
                              text: "Nenhum valor da amostra é negativo. Débitos precisam vir com sinal de menos no próprio valor.",
                              severity: .warning))
        }
        return list
    }

    private func roles(for column: Int) -> [Role] {
        Role.allCases.filter { mapping[keyPath: $0.keyPath] == column }
    }

    private func quoted(_ index: Int) -> String {
        "\(index + 1) “\(parsed.name(index))”"
    }

    private var matchesSuggestion: Bool {
        var current = mapping
        current.account = suggestion.account
        return current == suggestion
    }

    // MARK: - Ações

    private func load() {
        let next = Parsed(source)
        var proposal = next.headersUsable ? BankMapping.suggested(next.headers) : BankMapping()
        proposal.account = "" // A conta é sempre uma escolha explícita.
        parsed = next
        suggestion = proposal
        mapping = proposal
        convertError = nil
        loaded = true
    }

    private func restoreSuggestion() {
        let account = mapping.account
        mapping = suggestion
        mapping.account = account
    }

    private func prepare() {
        guard canPrepare else { return }
        do {
            let csv = try mapping.convert(source)
            guard !csv.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                fail("A conversão não gerou nenhuma linha. Confira as colunas e os formatos escolhidos.")
                return
            }
            onApply(csv)
        } catch {
            fail(Self.message(for: error))
        }
    }

    private func fail(_ message: String) {
        convertError = message
        AccessibilityNotification.Announcement("Erro na conversão: " + message).post()
    }

    /// Nunca mostra a descrição técnica de um erro sem tradução.
    private static func message(for error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription, !description.isEmpty {
            return description
        }
        return "Não foi possível converter o extrato. Confira as colunas, o formato das datas e o separador decimal."
    }

    // MARK: - Utilidades

    private static let cellWidth: CGFloat = 132

    private static func matchesDate(_ value: String, dayFirst: Bool) -> Bool {
        dayFirst
            ? value.wholeMatch(of: /\d{2}\/\d{2}\/\d{4}/) != nil
            : value.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil
    }

    private static func matchesAmount(_ value: String, decimalComma: Bool) -> Bool {
        decimalComma
            ? value.wholeMatch(of: /[-+]?(?:\d{1,3}(?:\.\d{3})+|\d+)(?:,\d{1,2})?/) != nil
            : value.wholeMatch(of: /[-+]?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d{1,2})?/) != nil
    }

    private static func clipped(_ value: String, to length: Int) -> String {
        value.count > length ? String(value.prefix(length - 1)) + "…" : value
    }

    private static func count(_ value: Int, _ singular: String, _ plural: String) -> String {
        "\(value) " + (value == 1 ? singular : plural)
    }

    /// Junta itens em pt-BR independentemente do idioma do sistema: "a, b e c".
    private static func joined(_ items: [String]) -> String {
        guard let last = items.last else { return "" }
        guard items.count > 1 else { return last }
        return items.dropLast().joined(separator: ", ") + " e " + last
    }
}

// MARK: - Tipos de apoio

private extension BankMappingPanel {
    enum Role: CaseIterable {
        case date, description, amount, id

        var title: String {
            switch self {
            case .date: "Data"
            case .description: "Descrição"
            case .amount: "Valor"
            case .id: "Identificador"
            }
        }

        var noun: String {
            switch self {
            case .date: "data"
            case .description: "descrição"
            case .amount: "valor"
            case .id: "identificador"
            }
        }

        var isOptional: Bool { self == .id }

        var keyPath: WritableKeyPath<BankMapping, Int> {
            switch self {
            case .date: \.date
            case .description: \.description
            case .amount: \.amount
            case .id: \.id
            }
        }
    }

    struct Issue: Identifiable {
        enum Severity {
            case error, pending, warning

            var symbol: String {
                switch self {
                case .error: "exclamationmark.octagon"
                case .pending: "circle.dashed"
                case .warning: "exclamationmark.triangle"
                }
            }

            var color: Color {
                switch self {
                case .error: .danger
                case .pending: .muted
                case .warning: .warning
                }
            }

            var spoken: String {
                switch self {
                case .error: "Erro"
                case .pending: "Pendente"
                case .warning: "Atenção"
                }
            }
        }

        let id: String
        let text: String
        let severity: Severity
    }

    /// Colunas cujo significado o mapeamento não representa. Ignorá-las mudaria o resultado
    /// (contas misturadas, moedas trocadas ou sinais invertidos), então bloqueiam a prévia.
    enum Unsupported {
        case account, currency, indicator

        var badge: String {
            switch self {
            case .account: "Conta"
            case .currency: "Moeda"
            case .indicator: "Débito/crédito"
            }
        }

        func message(column: String) -> String {
            switch self {
            case .account:
                "A coluna \(column) identifica contas e não pode ser ignorada. Use um extrato de uma só conta, sem essa coluna, e escolha a conta ao lado."
            case .currency:
                "A coluna \(column) traz a moeda de cada linha e não pode ser ignorada. Use um extrato de uma só moeda, sem essa coluna, e escolha a conta correspondente."
            case .indicator:
                "A coluna \(column) indica débito ou crédito e não pode ser ignorada. Use um extrato com o sinal no próprio valor, negativo para débitos."
            }
        }
    }

    /// Leitura só para a interface: cabeçalho, amostra e colunas não suportadas.
    /// A conversão de verdade fica com `BankMapping.convert(_:)`.
    struct Parsed {
        static let sampleSize = 5
        private static let inspected = 200
        private static let accountWords: Set<String> = ["conta", "contas", "account", "acct", "agencia", "iban"]
        private static let currencyWords: Set<String> = ["moeda", "moedas", "currency", "divisa", "ccy", "curr"]
        private static let indicatorWords: Set<String> = [
            "debito", "credito", "debit", "credit", "natureza", "sinal", "indicador", "dc", "cd"
        ]
        private static let indicatorValues: Set<String> = [
            "D", "C", "DB", "CR", "DEB", "CRED", "DEBITO", "CREDITO", "DEBIT", "CREDIT", "+", "-", "ENTRADA", "SAIDA"
        ]
        private static let currencyCodes: Set<String> = [
            "BRL", "USD", "EUR", "GBP", "JPY", "CHF", "CAD", "AUD", "ARS", "CNY", "MXN", "CLP"
        ]

        var headers: [String] = []
        /// Até 200 linhas de dados já separadas, para amostra e verificações.
        var rows: [[String]] = []
        var dataCount = 0
        /// Números de linha (base 1, contando o cabeçalho) com colunas a mais ou a menos; no máximo 5.
        var irregular: [Int] = []
        var irregularCount = 0
        var unsupported: [(index: Int, kind: Unsupported)] = []
        var problem: String?

        var headersUsable: Bool { (3...12).contains(headers.count) }

        init() {}

        init(_ text: String) {
            let body = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
            guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                problem = "O texto de origem está vazio. Use um extrato fictício com o cabeçalho na primeira linha."
                return
            }
            guard body.utf8.count <= 256 * 1024 else {
                problem = "O extrato passa de 256 KiB. Use um trecho menor."
                return
            }
            guard !body.contains("\"") else {
                problem = "Remova as aspas. Este mapeamento aceita apenas campos simples separados por ponto e vírgula."
                return
            }
            var lines = body.replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .components(separatedBy: "\n")
            while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
            guard let first = lines.first, !first.trimmingCharacters(in: .whitespaces).isEmpty else {
                problem = "A primeira linha está vazia. Coloque o cabeçalho na primeira linha."
                return
            }
            headers = first.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard headers.count > 1 else {
                problem = "Separe as colunas do cabeçalho com ponto e vírgula (;)."
                return
            }
            guard (3...12).contains(headers.count) else {
                problem = "O cabeçalho tem \(headers.count) colunas. Use de 3 a 12."
                return
            }
            for (offset, line) in lines.dropFirst().enumerated() {
                let cells = line.components(separatedBy: ";")
                if cells.count != headers.count {
                    irregularCount += 1
                    if irregular.count < 5 { irregular.append(offset + 2) }
                }
                if rows.count < Self.inspected {
                    rows.append(cells.map { $0.trimmingCharacters(in: .whitespaces) })
                }
            }
            dataCount = lines.count - 1
            guard dataCount > 0 else {
                problem = "Inclua ao menos uma linha de dados abaixo do cabeçalho."
                return
            }
            let found: [(index: Int, kind: Unsupported)] = headers.indices.compactMap { index in
                Self.classify(header: headers[index], values: values(index)).map { (index: index, kind: $0) }
            }
            unsupported = found
        }

        func name(_ index: Int) -> String {
            guard headers.indices.contains(index), !headers[index].isEmpty else { return "Coluna \(index + 1)" }
            return headers[index]
        }

        /// Valores não vazios de uma coluna nas linhas inspecionadas.
        func values(_ index: Int) -> [String] {
            guard headers.indices.contains(index) else { return [] }
            return rows.compactMap { index < $0.count && !$0[index].isEmpty ? $0[index] : nil }
        }

        func blocked(_ index: Int) -> Unsupported? {
            unsupported.first { $0.index == index }?.kind
        }

        private static func classify(header: String, values: [String]) -> Unsupported? {
            let folded = header.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                        locale: Locale(identifier: "pt_BR")).lowercased()
            let compact = folded.filter { !$0.isWhitespace }
            if ["d/c", "c/d", "d-c", "c-d"].contains(compact) { return .indicator }
            let words = Set(folded.split { !$0.isLetter && !$0.isNumber }.map(String.init))
            if !words.isDisjoint(with: accountWords) { return .account }
            if !words.isDisjoint(with: currencyWords) { return .currency }
            if !words.isDisjoint(with: indicatorWords) { return .indicator }

            // Um ID pode coincidir com uma sigla de conta, moeda ou indicador.
            let known = BankMapping.suggested([header])
            if [known.id, known.date, known.amount, known.description].contains(0) { return nil }
            let normalized = values.map {
                $0.folding(options: [.diacriticInsensitive, .caseInsensitive],
                           locale: Locale(identifier: "pt_BR")).uppercased()
            }
            guard !normalized.isEmpty else { return nil }
            let distinct = Set(normalized)
            if distinct.isSubset(of: ["A", "C"]), distinct.contains("A") { return .account }
            if distinct.isSubset(of: indicatorValues) { return .indicator }
            if distinct.isSubset(of: currencyCodes) { return .currency }
            return nil
        }
    }
}
#endif
