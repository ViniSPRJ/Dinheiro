#if os(macOS)
import SwiftUI

struct DocumentReview: View {
    let preview: LocalStatement.Document
    var repository: FinanceRepository? = nil
    @State private var matching = false
    private enum Kind: String, CaseIterable { case unknown = "A identificar", receipt = "Recibo", statement = "Extrato" }
    @State private var kind = Kind.unknown
    @State private var zoom = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Tipo de documento", selection: $kind) {
                ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Original · página 1").font(.headline)
                        Spacer()
                        Button(zoom ? "Ajustar" : "Ampliar") { zoom.toggle() }.controlSize(.small)
                    }
                    if let image = NSImage(data: preview.png) {
                        GeometryReader { bounds in
                            ScrollView([.horizontal, .vertical]) {
                                Image(nsImage: image).resizable().scaledToFit()
                                    .frame(width: bounds.size.width * (zoom ? 2.5 : 1),
                                           height: bounds.size.height * (zoom ? 2.5 : 1))
                                    .accessibilityLabel("Imagem do documento selecionado")
                            }
                        }
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text(preview.ocr ? "Texto reconhecido · OCR" : "Texto do PDF").font(.headline)
                    ScrollView {
                        Text(preview.text).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.frame(maxWidth: .infinity)
            }
            .padding(12)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
            switch kind {
            case .unknown:
                Text("Confira o texto com a imagem e indique se é recibo ou extrato.")
            case .receipt:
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
            case .statement:
                Text("Confira as linhas do extrato. Para calcular os totais, abra um CSV, OFX ou XLSX compatível.")
            }
        }
    }
}
#endif
