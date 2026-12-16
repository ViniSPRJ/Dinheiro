#if os(macOS)
import SwiftUI

struct DocumentReview: View {
    let preview: LocalStatement.Document
    var repository: FinanceRepository? = nil
    var onImported: @MainActor () -> Void = {}
    @State private var matching = false
    private enum Kind: String, CaseIterable { case unknown = "A identificar", receipt = "Recibo", statement = "Extrato" }
    @State private var kind = Kind.unknown
    @State private var zoom = false

    @State private var index = 0
    @State private var review: SantanderReview?
    private struct Selection: Identifiable { let id: Int }
    @State private var editing: Selection?
    @State private var showRows = true
    @State private var reconciling = false

    var body: some View {
        if preview.pages.indices.contains(index) {
            let multipage = preview.pages.count > 1
            let statement = multipage || kind == .statement ? preview.statement : nil
            VStack(alignment: .leading, spacing: 10) {
                if multipage {
                    pager
                } else {
                    Picker("Tipo de documento", selection: $kind) {
                        ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                }
                if let statement { summary(statement) }
                HStack(alignment: .top, spacing: 14) {
                    original(preview.pages[index])
                    Divider()
                    reading(preview.pages[index], statement: statement)
                        .frame(maxWidth: .infinity)
                }
                .id(index)
                .padding(12)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))

                if !multipage && kind == .receipt {
                    receipt
                } else if !multipage && kind == .unknown {
                    Text("Confira o texto com a imagem e indique se é recibo ou extrato.")
                } else if statement == nil {
                    Text("Não foi possível conferir todas as linhas e saldos. Revise cada página manualmente. Os totais ficam indisponíveis.")
                        .foregroundStyle(Color.warning)
                }
            }
            .onAppear {
                if review == nil { review = preview.statement.map(SantanderReview.init(statement:)) }
            }
            .sheet(item: $editing) { selection in
                if let statement, let current = review, current.rows.indices.contains(selection.id) {
                    PDFRowEditor(original: statement.rows[selection.id], current: current.rows[selection.id]) { day, text in
                        var updated = current
                        try updated.correct(index: selection.id, date: day, description: text)
                        review = updated
                    }
                }
            }
            .onChange(of: index) { _, _ in zoom = false }
        } else {
            Text("Página indisponível. Abra o arquivo novamente.")
        }
    }

    private var pager: some View {
        HStack {
            Button("Anterior", systemImage: "chevron.left") { index -= 1 }
                .disabled(index == 0)
            Spacer()
            Text("Página \(index + 1) de \(preview.pages.count)")
                .font(.headline).monospacedDigit()
            Spacer()
            Button("Próxima", systemImage: "chevron.right") { index += 1 }
                .disabled(index + 1 >= preview.pages.count)
        }
    }

    private func original(_ page: LocalStatement.Page) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Original").font(.headline)
                Spacer()
                Button(zoom ? "Ajustar" : "Ampliar") { zoom.toggle() }.controlSize(.small)
            }
            if let image = NSImage(data: page.png) {
                GeometryReader { bounds in
                    ScrollView([.horizontal, .vertical]) {
                        Image(nsImage: image).resizable().scaledToFit()
                            .frame(width: bounds.size.width * (zoom ? 2.5 : 1),
                                   height: bounds.size.height * (zoom ? 2.5 : 1))
                            .accessibilityLabel("Página original \(index + 1)")
                    }
                    .id(zoom)
                }
            } else {
                Text("Imagem indisponível.")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func reading(_ page: LocalStatement.Page, statement: SantanderStatement?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let statement {
                let all = review?.rows ?? statement.rows
                let rows = all.indices.filter { all[$0].page == index + 1 }
                Picker("Conteúdo da página", selection: $showRows) {
                    Text("Lançamentos (\(rows.count))").tag(true)
                    Text(page.ocr ? "Texto OCR" : "Texto").tag(false)
                }
                .labelsHidden().pickerStyle(.segmented)
                if showRows {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            if rows.isEmpty { Text("Nenhum lançamento nesta página.") }
                            ForEach(rows.indices, id: \.self) { position in
                                let offset = rows[position]
                                let row = all[offset]
                                if position > 0 { Divider() }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(CivilDate.display(row.date) ?? row.date)
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text(row.description).fixedSize(horizontal: false, vertical: true)
                                    Text(Money(row.amount).formatted("BRL"))
                                        .fontWeight(.semibold).monospacedDigit()
                                    Text("Saldo \(Money(row.balance).formatted("BRL"))")
                                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                }
                                .accessibilityElement(children: .combine)
                                HStack {
                                    Button("Revisar…") { editing = Selection(id: offset) }
                                        .controlSize(.small)
                                        .accessibilityLabel("Revisar lançamento \(offset + 1)")
                                    if review?.changed.contains(offset) == true {
                                        Text("Editado").font(.caption)
                                    }
                                    if review?.possibleDuplicates.contains(offset) == true {
                                        Text("Mesma data e valor em outra linha")
                                            .font(.caption).foregroundStyle(Color.warning)
                                    }
                                }
                            }
                        }
                        .textSelection(.enabled)
                    }
                } else {
                    extractedText(page)
                }
            } else {
                Text(page.ocr ? "Texto reconhecido · OCR" : "Texto do PDF").font(.headline)
                extractedText(page)
            }
        }
    }

    private func extractedText(_ page: LocalStatement.Page) -> some View {
        ScrollView {
            Text(page.text).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func summary(_ statement: SantanderStatement) -> some View {
        let incoming = statement.rows.filter { $0.amount > 0 }.count
        let outgoing = statement.rows.filter { $0.amount < 0 }.count
        return VStack(alignment: .leading, spacing: 8) {
            Text("Extrato · \(CivilDate.display(statement.start) ?? statement.start) a \(CivilDate.display(statement.end) ?? statement.end) · \(statement.rows.count) lançamentos")
                .font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 156), alignment: .leading)], alignment: .leading, spacing: 6) {
                metric("Saldo inicial", statement.opening)
                metric("Entradas (\(incoming))", statement.credits)
                metric("Saídas (\(outgoing))", statement.debits)
                metric("Saldo final", statement.closing)
            }
            if let review, !review.changed.isEmpty || !review.possibleDuplicates.isEmpty {
                HStack {
                    Text("Linhas editadas: \(review.changed.count) · Coincidências de data e valor: \(review.possibleDuplicates.count)")
                    if !review.changed.isEmpty {
                        Button("Desfazer todas as edições") { self.review?.restoreAll() }.controlSize(.small)
                    }
                }.font(.callout)
            }
            Label("PDF mantido neste dispositivo. Só linhas normalizadas escolhidas, com IDs informados, saem após consentimento explícito em perfil de teste; o arquivo não é enviado.", systemImage: "checkmark.circle")
                .font(.callout)
            if repository != nil, review != nil {
                Button("Conferir com histórico de teste…") { reconciling = true }
                    .controlSize(.small)
                    .sheet(isPresented: $reconciling) {
                        if let repository, let review {
                            PDFReconciliationPanel(review: review, repository: repository, onImported: onImported)
                        }
                    }
            }
        }
    }

    private func metric(_ title: String, _ amount: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(Money(amount).formatted("BRL")).monospacedDigit().fontWeight(.semibold)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var receipt: some View {
        if !ReceiptHint.isExample(preview.text) {
            Text("Confira o valor no original. A sugestão exige a linha “Recibo fictício” no exemplo.")
        } else if let total = ReceiptHint.total(preview.text) {
            Text("Total sugerido · \(total)   —   Confira o valor e a moeda no original.").bold()
        } else {
            Text("Total pendente. Confira se há um único total com moeda explícita.")
        }
        if preview.isReceiptFixture, NSImage(data: preview.png) != nil {
            Button("Conferir com histórico de exemplo…") { matching = true }
                .sheet(isPresented: $matching) {
                    ReceiptReviewPanel(preview: preview, repository: repository)
                }
        }
    }
}
#endif
