#if canImport(Vision)
import Foundation
import SkydiveCore
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public enum ImagePreprocessor {
    /// Downscales a screenshot so vision models get a readable but small payload.
    public static func downscale(_ image: CGImage, maxDimension: Int = 1280) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        let largest = max(width, height)
        guard largest > maxDimension else { return image }
        let scale = Double(maxDimension) / Double(largest)
        let newWidth = max(1, Int(Double(width) * scale))
        let newHeight = max(1, Int(Double(height) * scale))
        guard let context = CGContext(
            data: nil,
            width: newWidth,
            height: newHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: newWidth, height: newHeight))
        return context.makeImage()
    }

    public static func jpegData(_ image: CGImage, quality: Double = 0.6) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    public static func jpegBase64(_ image: CGImage, quality: Double = 0.6) -> String? {
        jpegData(image, quality: quality)?.base64EncodedString()
    }
}
#endif
