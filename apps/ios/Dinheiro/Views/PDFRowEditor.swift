#if os(macOS)
import SwiftUI

struct PDFRowEditor: View {
    let original: SantanderStatement.Row
    let apply: (String, String) throws -> Void
    @State private var date: String
    @State private var description: String
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    init(original: SantanderStatement.Row, current: SantanderStatement.Row,
         apply: @escaping (String, String) throws -> Void) {
        self.original = original
        self.apply = apply
        _date = State(initialValue: current.date)
        _description = State(initialValue: current.description)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Revisar lançamento · página \(original.page)").font(.headline)
            Text("Original · \(CivilDate.display(original.date) ?? original.date) · \(Money(original.amount).formatted("BRL"))")
            ScrollView {
                Text(original.description).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 72)
            Form {
                TextField("Data (AAAA-MM-DD)", text: $date)
                TextField("Descrição", text: $description, axis: .vertical).lineLimit(2...5)
            }
            Text("Valor e saldo fixos. Edições descartadas ao fechar a prévia.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let error { Text(error).foregroundStyle(Color.warning).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button("Restaurar original") { save(original.date, original.description) }
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Aplicar à prévia") { save(date, description) }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 520)
    }

    private func save(_ day: String, _ text: String) {
        do {
            try apply(day, text)
            dismiss()
        } catch SantanderReview.Problem.date {
            self.error = "Use uma data válida no período do extrato e mantenha a ordem entre os lançamentos."
        } catch {
            self.error = "Digite uma descrição de 1 a 200 caracteres em uma única linha."
        }
    }
}
#endif
