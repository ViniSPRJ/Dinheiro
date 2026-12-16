#if os(macOS)
import Foundation
import ImageIO
import PDFKit

/// Recusas da rasterização. Não carregam dados do documento.
enum DocumentRasterError: Error, Equatable {
    case unsupportedExtension
    case signatureMismatch
    case undecodableDocument
    case encryptedPDF
    case multiplePages
    case extremeDimensions
    case photoTooLarge
    case previewTooLarge
    case undecodableImage
    case renderFailed
    case encodeFailed
}

/// Gera uma miniatura PNG sem metadados por página de PDF ou foto PNG/JPEG.
///
/// Destinada ao subprocesso leitor, que deve chamar esta função somente depois de validar a origem.
/// Não faz rede, não grava arquivos e não cria lançamentos.
enum DocumentRaster {
    /// Maior lado da PNG de saída, em pixels.
    static let maxSide = 1800
    /// Fotos acima deste total de pixels são recusadas.
    static let maxPhotoPixels = 20_000_000
    /// Lado máximo aceito na origem de uma foto, em pixels.
    static let maxPhotoSide = 10_000
    /// Lado máximo de uma página PDF, em pontos (200 polegadas).
    static let maxPDFPoints: CGFloat = 14_400
    /// Razão máxima entre o maior e o menor lado, para foto e PDF.
    static let maxAspectRatio: Double = 10

    private enum Format {
        case pdf
        case png
        case jpeg
    }

    static func png(_ data: Data, extension ext: String) throws -> Data {
        let format = try format(forExtension: ext)
        switch format {
        case .pdf:
            let document = try openPDF(data)
            guard document.pageCount == 1 else { throw DocumentRasterError.multiplePages }
            guard let page = document.page(at: 0) else { throw DocumentRasterError.undecodableDocument }
            return try rasterizePDF(page)
        case .png, .jpeg:
            guard hasSignature(data, format) else { throw DocumentRasterError.signatureMismatch }
            return try rasterizePhoto(data)
        }
    }

    // MARK: - Formato e assinatura

    private static func format(forExtension ext: String) throws -> Format {
        var key = ext.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if key.hasPrefix(".") {
            key.removeFirst()
        }
        switch key {
        case "pdf":
            return .pdf
        case "png":
            return .png
        case "jpg", "jpeg":
            return .jpeg
        default:
            throw DocumentRasterError.unsupportedExtension
        }
    }

    private static func hasSignature(_ data: Data, _ format: Format) -> Bool {
        switch format {
        case .pdf:
            return data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil
        case .png:
            return data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        case .jpeg:
            return data.starts(with: [0xFF, 0xD8, 0xFF])
        }
    }

    // MARK: - PDF

    static func openPDF(_ data: Data) throws -> PDFDocument {
        guard hasSignature(data, .pdf) else { throw DocumentRasterError.signatureMismatch }
        guard let document = PDFDocument(data: data) else {
            throw DocumentRasterError.undecodableDocument
        }
        // Criptografia de qualquer tipo, inclusive só de permissões, é recusada.
        guard !document.isEncrypted, !document.isLocked else {
            throw DocumentRasterError.encryptedPDF
        }
        guard document.pageCount > 0 else { throw DocumentRasterError.undecodableDocument }
        return document
    }

    static func rasterizePDF(_ page: PDFPage) throws -> Data {
        // Rotação de 90 ou 270 graus troca largura e altura exibidas.
        let box = page.bounds(for: .mediaBox)
        let turned = page.rotation % 180 != 0
        let width = turned ? box.height : box.width
        let height = turned ? box.width : box.height
        guard width >= 1, height >= 1,
              width <= maxPDFPoints, height <= maxPDFPoints,
              aspectRatio(Double(width), Double(height)) <= maxAspectRatio
        else {
            throw DocumentRasterError.extremeDimensions
        }

        // Ajusta a página ao maior lado de saída. PDF é vetorial, então a escala pode ampliar a página.
        let fit = CGFloat(maxSide) / max(width, height)
        let pixelWidth = max(1, Int((width * fit).rounded()))
        let pixelHeight = max(1, Int((height * fit).rounded()))

        guard let context = bitmapContext(width: pixelWidth, height: pixelHeight) else {
            throw DocumentRasterError.renderFailed
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.saveGState()
        context.scaleBy(x: CGFloat(pixelWidth) / width, y: CGFloat(pixelHeight) / height)
        page.draw(with: .mediaBox, to: context)
        context.restoreGState()

        guard let image = context.makeImage() else {
            throw DocumentRasterError.renderFailed
        }
        return try encodePNG(image)
    }

    // MARK: - Foto (PNG/JPEG)

    private static func rasterizePhoto(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let rawWidth = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let rawHeight = properties[kCGImagePropertyPixelHeight as String] as? Int,
              rawWidth > 0,
              rawHeight > 0
        else {
            throw DocumentRasterError.undecodableImage
        }

        guard CGImageSourceGetCount(source) == 1 else { throw DocumentRasterError.multiplePages }
        // Orientação EXIF 5 a 8 gira a foto em 90 graus, trocando largura e altura.
        let orientation = (properties[kCGImagePropertyOrientation as String] as? Int) ?? 1
        let turned = (5...8).contains(orientation)
        let width = turned ? rawHeight : rawWidth
        let height = turned ? rawWidth : rawHeight

        // Confere os lados antes de multiplicar, para o produto não estourar.
        guard width <= maxPhotoSide, height <= maxPhotoSide,
              aspectRatio(Double(width), Double(height)) <= maxAspectRatio
        else {
            throw DocumentRasterError.extremeDimensions
        }
        guard width * height <= maxPhotoPixels else {
            throw DocumentRasterError.photoTooLarge
        }

        // Nunca amplia: o alvo é, no máximo, o maior lado original.
        let target = min(maxSide, max(width, height))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: target
        ]
        guard let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw DocumentRasterError.undecodableImage
        }

        // Desenha de novo num contexto RGB limpo: achata transparência sobre branco e descarta perfis e metadados.
        let outWidth = oriented.width
        let outHeight = oriented.height
        guard let context = bitmapContext(width: outWidth, height: outHeight) else {
            throw DocumentRasterError.renderFailed
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: outWidth, height: outHeight))
        context.draw(oriented, in: CGRect(x: 0, y: 0, width: outWidth, height: outHeight))

        guard let image = context.makeImage() else {
            throw DocumentRasterError.renderFailed
        }
        return try encodePNG(image)
    }

    // MARK: - Auxiliares

    private static func aspectRatio(_ a: Double, _ b: Double) -> Double {
        max(a, b) / min(a, b)
    }

    private static func bitmapContext(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
    }

    /// Codifica PNG sem propriedades: nenhum metadado é passado ao ImageIO.
    private static func encodePNG(_ image: CGImage) throws -> Data {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, "public.png" as CFString, 1, nil) else {
            throw DocumentRasterError.encodeFailed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw DocumentRasterError.encodeFailed
        }
        return output as Data
    }
}
#endif
