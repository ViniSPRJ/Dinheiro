import SwiftUI

extension EnvironmentValues {
    @Entry var statementPage: Binding<Int>? = nil
}

/// Extrato paginado. A consulta de cada página é injetada. Mudar de página ou tentar de novo
/// cancela a consulta anterior. Só a resposta da página pedida é exibida.
struct StatementScreen: View {
    /// Recebe o número da página e devolve o extrato e o mapa conta → moeda comprovada.
    typealias Load = @Sendable (Int) async throws -> (StatementDTO, [String: String])

    let load: Load

    @State private var state = StatementPageState()
    @State private var currencies: [String: String] = [:]
    @Environment(\.statementPage) private var navigationPage
    @State private var localPage = 1
    private var requested: Int {
        get { navigationPage?.wrappedValue ?? localPage }
        nonmutating set {
            if let navigationPage { navigationPage.wrappedValue = newValue }
            else { localPage = newValue }
        }
    }
    @State private var attempt = 0
    @State private var phase: Phase = .loading

    private enum Phase: Equatable {
        case loading
        case loaded(Int)
        case failed(Int, String)
    }

    /// Mudança de página ou nova tentativa reinicia a tarefa, e a anterior é cancelada.
    private struct LoadKey: Equatable {
        let page: Int
        let attempt: Int
    }

    init(load: @escaping Load) {
        self.load = load
    }

    private var key: LoadKey { LoadKey(page: requested, attempt: attempt) }

    /// Verdadeiro quando a página pedida já tem resultado (sucesso ou falha).
    private var settled: Bool {
        switch phase {
        case .loading:
            return false
        case .loaded(let page), .failed(let page, _):
            return page == requested
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            pager
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.bg)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(Color.text)
        #if os(macOS)
        .focusedSceneValue(\.refreshDinheiro, settled ? { attempt += 1 } : nil)
        #endif
        .toolbar {
            Button { attempt += 1 } label: {
                Label("Atualizar", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!settled)
            .accessibilityHint("Recarrega a página atual do extrato")
        }
        .task(id: key) {
            await loadPage(key)
        }
    }

    private var pager: some View {
        HStack {
            Button("Anterior") { requested -= 1 }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .disabled(requested <= 1 || !settled)
            Spacer()
            Text("Página \(requested)")
                .font(.subheadline)
                .foregroundStyle(Color.muted)
            Spacer()
            Button("Próxima") { requested += 1 }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .disabled(!settled || state.totalPages <= requested)
        }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .failed(let page, let message) where page == requested:
            LoadStateView(state: .failure(message, { attempt += 1 }))
        case .loaded(let page) where page == requested:
            if state.isEmpty {
                LoadStateView(state: .empty("Nenhuma transação nesta página."))
            } else {
                List(state.entries) { entry in
                    StatementRow(entry: entry, currencies: currencies)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        default:
            LoadStateView(state: .loading)
        }
    }

    /// Executa uma solicitação. Só aplica o resultado se ela ainda for a atual.
    private func loadPage(_ key: LoadKey) async {
        guard !Task.isCancelled, key == self.key else { return }
        let request = state.requesting(key.page)
        phase = .loading
        do {
            let (dto, map) = try await load(key.page)
            try Task.checkCancellation()
            guard self.key == key, state.lastRequestId == request.id else { return }
            guard dto.pagination.page == key.page else {
                phase = .failed(key.page, "A resposta não corresponde à página pedida.")
                return
            }
            let next = state.receive(dto, requestId: request.id, for: key.page)
            state = next
            currencies = map
            phase = .loaded(key.page)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, self.key == key, state.lastRequestId == request.id else { return }
            phase = .failed(key.page, "Não foi possível carregar esta página.")
        }
    }
}

/// Linha do extrato. Tipo e situação são texto, nunca só cor.
private struct StatementRow: View {
    @Environment(\.displayFX) private var fx

    let entry: StatementDTO.Entry
    let currencies: [String: String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.description)
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(amountText)
                        .font(.body.monospacedDigit())
                    if let originalText {
                        Text(originalText)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Color.muted)
                    }
                }
            }
            Text(detailText)
                .font(.footnote)
                .foregroundStyle(Color.muted)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    /// Moeda comprovada: valor na moeda selecionada quando há câmbio, senão na original.
    /// Moeda desconhecida mantém o texto sem conversão.
    private var amountText: String {
        if let code = entry.currency(in: currencies) {
            return fx.formatted(entry.amount.value, from: code)
        }
        let number = entry.amount.value.formatted(
            .number.locale(Locale(identifier: "pt_BR")).precision(.fractionLength(2))
        )
        return "\(number) · Moeda não informada"
    }

    /// Valor original, mostrado só quando o valor principal foi convertido para outra moeda.
    private var originalText: String? {
        guard let code = entry.currency(in: currencies), code != fx.code,
              fx.convert(entry.amount.value, from: code) != nil else {
            return nil
        }
        return entry.amount.formatted(code)
    }

    private var detailText: String {
        let day = CivilDate.display(entry.date) ?? "Data não informada"
        return "\(day) · \(typeLabel) · \(statusLabel)"
    }

    private var typeLabel: String {
        switch entry.type {
        case "EXPENSE": return "Despesa"
        case "INCOME": return "Receita"
        case "TRANSFER": return "Transferência"
        default: return "Tipo não reconhecido"
        }
    }

    private var statusLabel: String {
        switch entry.status {
        case "PENDING": return "Pendente"
        case "CONFIRMED": return "Confirmada"
        case "RECONCILED": return "Conciliada"
        default: return "Situação não reconhecida"
        }
    }
}

#if DEBUG
private actor StatementPreview {
    private var failed = false
    func load(_ page: Int) throws -> (StatementDTO, [String: String]) {
        if page == 2 && !failed {
            failed = true
            throw URLError(.notConnectedToInternet)
        }
        return try StatementSamples.page(page, entries: page == 1 ? StatementSamples.threeEntries : "",
                                         totalPages: 2, total: 21)
    }
}

/// Dados sintéticos para prévias. Nenhuma chamada de rede.
private enum StatementSamples {
    static let currencies = ["a1": "BRL", "a2": "BRL"]

    static let threeEntries = """
    {"id":"t1","description":"Mercado sintético","date":"2026-01-02T00:00:00.000Z","type":"EXPENSE","status":"CONFIRMED","accountId":"a1","transferFromId":null,"transferToId":null,"amount":"123.45"},
    {"id":"t2","description":"Transferência sintética","date":"2026-01-01T00:00:00.000Z","type":"TRANSFER","status":"RECONCILED","accountId":null,"transferFromId":"a1","transferToId":"a2","amount":"500.00"},
    {"id":"t3","description":"Receita sintética","date":"2025-12-30T00:00:00.000Z","type":"INCOME","status":"PENDING","accountId":"a9","transferFromId":null,"transferToId":null,"amount":"1000.00"}
    """

    static func page(_ page: Int, entries: String, totalPages: Int, total: Int) throws -> (StatementDTO, [String: String]) {
        let json = #"{"transactions":[\#(entries)],"pagination":{"page":\#(page),"limit":20,"total":\#(total),"totalPages":\#(totalPages)}}"#
        let dto = try JSONDecoder().decode(StatementDTO.self, from: Data(json.utf8))
        return (dto, currencies)
    }
}

struct StatementScreen_Previews: PreviewProvider {
    static var previews: some View {
        let example = StatementPreview()
        Group {
            StatementScreen(load: { page in
                try StatementSamples.page(page, entries: StatementSamples.threeEntries, totalPages: 2, total: 21)
            })
            StatementScreen(load: { page in
                try StatementSamples.page(page, entries: "", totalPages: 1, total: 0)
            })
            StatementScreen(load: { page in
                try await example.load(page)
            })
        }
        .previewLayout(.fixed(width: 640, height: 420))
    }
}
#endif
