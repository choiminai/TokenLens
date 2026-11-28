import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct NormalizedCropRegion: Sendable {
    /// Top-left normalized coordinates in 0...1000 (matching OCRService coordinate space)
    let x1: Int
    let y1: Int
    let x2: Int
    let y2: Int
}

struct EncodedImageResult: Sendable {
    let base64Data: String
    let mimeType: String
    let width: Int
    let height: Int
    let byteCount: Int
}

enum ImageEncodingError: Error, LocalizedError {
    case invalidRegion
    case cropFailed
    case resizeFailed
    case encodeFailed

    var errorDescription: String? {
        switch self {
        case .invalidRegion:
            return "Invalid crop region: expected 0 <= x1 < x2 <= 1000 and 0 <= y1 < y2 <= 1000."
        case .cropFailed:
            return "Failed to crop image to the requested region."
        case .resizeFailed:
            return "Failed to resize image."
        case .encodeFailed:
            return "Failed to encode image as JPEG."
        }
    }
}

enum ImageEncodingService {
    static let defaultMaxDimension = 1280
    static let minMaxDimension = 256
    static let maxMaxDimension = 2048

    static func encodeJPEG(
        from image: CGImage,
        region: NormalizedCropRegion? = nil,
        maxDimension: Int = defaultMaxDimension,
        compressionQuality: CGFloat = 0.82
    ) async throws -> EncodedImageResult {
        try await Task.detached(priority: .userInitiated) {
            let workingImage: CGImage
            if let region {
                workingImage = try crop(image, to: region)
            } else {
                workingImage = image
            }

            let clampedMax = min(maxMaxDimension, max(minMaxDimension, maxDimension))
            let resizedImage = try resizeIfNeeded(workingImage, maxDimension: clampedMax)
            let jpegData = try encodeToJPEGData(resizedImage, quality: compressionQuality)

            return EncodedImageResult(
                base64Data: jpegData.base64EncodedString(),
                mimeType: "image/jpeg",
                width: resizedImage.width,
                height: resizedImage.height,
                byteCount: jpegData.count
            )
        }.value
    }

    private static func crop(_ image: CGImage, to region: NormalizedCropRegion) throws -> CGImage {
        guard region.x1 >= 0, region.y1 >= 0,
              region.x2 <= 1000, region.y2 <= 1000,
              region.x1 < region.x2, region.y1 < region.y2 else {
            throw ImageEncodingError.invalidRegion
        }

        let imgW = CGFloat(image.width)
        let imgH = CGFloat(image.height)

        let px = floor((CGFloat(region.x1) / 1000.0) * imgW)
        let py = floor((CGFloat(region.y1) / 1000.0) * imgH)
        let pw = max(1.0, ceil((CGFloat(region.x2 - region.x1) / 1000.0) * imgW))
        let ph = max(1.0, ceil((CGFloat(region.y2 - region.y1) / 1000.0) * imgH))

        let cropRect = CGRect(
            x: min(max(0, px), imgW - 1),
            y: min(max(0, py), imgH - 1),
            width: min(pw, imgW - min(max(0, px), imgW - 1)),
            height: min(ph, imgH - min(max(0, py), imgH - 1))
        ).integral

        guard cropRect.width >= 1, cropRect.height >= 1,
              let cropped = image.cropping(to: cropRect) else {
            throw ImageEncodingError.cropFailed
        }
        return cropped
    }

    private static func resizeIfNeeded(_ image: CGImage, maxDimension: Int) throws -> CGImage {
        let currentMax = max(image.width, image.height)
        guard currentMax > maxDimension else {
            return image
        }

        let scale = CGFloat(maxDimension) / CGFloat(currentMax)
        let targetWidth = max(1, Int((CGFloat(image.width) * scale).rounded()))
        let targetHeight = max(1, Int((CGFloat(image.height) * scale).rounded()))

        let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        guard let context = CGContext(
            data: nil,
            width: targetWidth,
            height: targetHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw ImageEncodingError.resizeFailed
        }

        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))

        guard let resized = context.makeImage() else {
            throw ImageEncodingError.resizeFailed
        }
        return resized
    }

    private static func encodeToJPEGData(_ image: CGImage, quality: CGFloat) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw ImageEncodingError.encodeFailed
        }

        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)

        guard CGImageDestinationFinalize(destination) else {
            throw ImageEncodingError.encodeFailed
        }
        return data as Data
    }
}
