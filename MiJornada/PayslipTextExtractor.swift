import Foundation
import PDFKit
import Vision
import ImageIO
import CoreGraphics

/// Saca el texto de una nómina (PDF o imagen) sin salir del dispositivo.
enum PayslipTextExtractor {
    enum ExtractError: LocalizedError {
        case unreadable
        case noText

        var errorDescription: String? {
            switch self {
            case .unreadable: return L("No se pudo abrir el archivo.")
            case .noText: return L("No se encontró texto en el documento. Prueba con una foto más nítida o introduce los datos a mano.")
            }
        }
    }

    /// PDF con texto: se lee directamente. PDF escaneado: reconocimiento de texto en el dispositivo.
    static func text(fromFile url: URL) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let type = url.pathExtension.lowercased()
            if type == "pdf" {
                guard let document = PDFDocument(url: url) else { throw ExtractError.unreadable }
                let direct = (document.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if direct.count >= 80 { return direct }
                let images = renderPages(of: url, maxPages: 4)
                let recognized = try images.map { try recognize($0) }.joined(separator: "\n")
                guard !recognized.isEmpty else { throw ExtractError.noText }
                return recognized
            }
            guard let data = try? Data(contentsOf: url) else { throw ExtractError.unreadable }
            return try textFromImageSync(data)
        }.value
    }

    static func text(fromImageData data: Data) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            try textFromImageSync(data)
        }.value
    }

    private static func textFromImageSync(_ data: Data) throws -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw ExtractError.unreadable }
        let text = try recognize(image)
        guard !text.isEmpty else { throw ExtractError.noText }
        return text
    }

    // MARK: - Reconocimiento de texto

    private static func recognize(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Los números importan más que la corrección ortográfica.
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["es-ES", "ca-ES", "en-US"]
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        struct Piece { let text: String; let x: CGFloat; let y: CGFloat }
        let pieces: [Piece] = (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return Piece(text: candidate.string, x: observation.boundingBox.minX, y: observation.boundingBox.midY)
        }

        // Agrupa en líneas los trozos que están a la misma altura, de izquierda a derecha.
        var lines: [[Piece]] = []
        for piece in pieces.sorted(by: { $0.y > $1.y }) {
            if let last = lines.last, let first = last.first, abs(first.y - piece.y) < 0.008 {
                lines[lines.count - 1].append(piece)
            } else {
                lines.append([piece])
            }
        }
        return lines
            .map { $0.sorted { $0.x < $1.x }.map(\.text).joined(separator: "  ") }
            .joined(separator: "\n")
    }

    /// Dibuja las primeras páginas del PDF como imágenes para poder reconocer su texto.
    private static func renderPages(of url: URL, maxPages: Int) -> [CGImage] {
        guard let document = CGPDFDocument(url as CFURL) else { return [] }
        var images: [CGImage] = []
        for number in 1...max(1, min(maxPages, document.numberOfPages)) {
            guard let page = document.page(at: number) else { continue }
            let box = page.getBoxRect(.mediaBox)
            guard box.width > 0, box.height > 0 else { continue }
            let scale = min(3, 2200 / box.width)
            let width = Int(box.width * scale)
            let height = Int(box.height * scale)
            guard let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { continue }
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -box.minX, y: -box.minY)
            context.drawPDFPage(page)
            if let image = context.makeImage() { images.append(image) }
        }
        return images
    }
}
