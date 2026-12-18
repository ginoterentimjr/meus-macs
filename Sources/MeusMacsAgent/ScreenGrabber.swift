import Foundation
import CoreGraphics
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

enum CaptureError: LocalizedError {
    case noPermission
    case noDisplay
    case encodeFailed

    var errorDescription: String? {
        switch self {
        case .noPermission: return "Sem permissão de Gravação de Tela para o MeusMacsAgent"
        case .noDisplay: return "Nenhuma tela encontrada"
        case .encodeFailed: return "Não foi possível gerar a imagem"
        }
    }
}

/// Tira uma foto reduzida da tela principal. Guarda o resultado por um instante,
/// para que vários pedidos seguidos não gerem várias capturas.
actor ScreenGrabber {
    private var cache: (date: Date, width: Int, data: Data)?

    func jpeg(maxWidth: Int) async throws -> Data {
        if let cache, cache.width == maxWidth, Date().timeIntervalSince(cache.date) < 1.5 {
            return cache.data
        }
        guard CGPreflightScreenCaptureAccess() else { throw CaptureError.noPermission }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let mainID = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == mainID }) ?? content.displays.first else {
            throw CaptureError.noDisplay
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        let scale = min(1.0, Double(maxWidth) / Double(max(display.width, 1)))
        configuration.width = max(Int(Double(display.width) * scale), 64)
        configuration.height = max(Int(Double(display.height) * scale), 40)
        configuration.showsCursor = true

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        let data = try Self.encodeJPEG(image, quality: 0.62)
        cache = (Date(), maxWidth, data)
        return data
    }

    static func encodeJPEG(_ image: CGImage, quality: Double) throws -> Data {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CaptureError.encodeFailed
        }
        let options = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { throw CaptureError.encodeFailed }
        return output as Data
    }
}
