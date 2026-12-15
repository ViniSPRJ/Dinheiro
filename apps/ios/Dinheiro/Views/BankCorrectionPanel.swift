#if os(macOS)
import SwiftUI

struct BankCorrectionPanel: View {
    @State var draft: BankCorrection
    let apply: (BankCorrection) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Corrigir linha \(draft.id)").font(.title2.bold())
            Text("A conta e o identificador de origem serão preservados. Confira a moeda no extrato. Corrigir a moeda não converte o valor.")
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(draft.original).font(.body.monospaced()).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 65)
            Form {
                TextField("Data", text: $draft.date, prompt: Text("AAAA-MM-DD"))
                TextField("Descrição", text: $draft.description)
                TextField("Moeda", text: $draft.currency, prompt: Text("BRL ou USD"))
                TextField("Valor com sinal", text: $draft.amount, prompt: Text("-12,50"))
            }
            if let message { Text(message).foregroundStyle(.orange) }
            Text("A correção só altera a prévia local. Confira o histórico novamente antes de importar.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Aplicar e rever") {
                    do { try apply(draft); dismiss() }
                    catch { message = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 520)
    }
}
#endif
