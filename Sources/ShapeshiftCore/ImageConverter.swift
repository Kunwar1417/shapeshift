import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ConversionError: LocalizedError, Sendable {
    case unreadable(URL)
    case encodeFailed(String)
    case unsupported(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let url): "Couldn’t read “\(url.lastPathComponent)”."
        case .encodeFailed(let what): "Couldn’t write \(what)."
        case .unsupported(let what): "\(what) isn’t supported."
        }
    }
}

/// Raster image conversions with ImageIO and Core Image. Thread-safe; runs off the main thread.
public enum ImageConverter {
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    /// Loads an image with its EXIF orientation applied, resized for the preset.
    static func loadImage(at url: URL, preset: Preset) throws -> (image: CGImage, properties: [CFString: Any]) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else { throw ConversionError.unreadable(url) }

        let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let width = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        let longEdge = max(width, height, 1)

        // The thumbnail API decodes, downsamples and applies orientation in one high-quality pass.
        let target = min(preset.maxPixelSize ?? longEdge, longEdge)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: target,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard var image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ConversionError.unreadable(url)
        }
        if preset.scaleFactor > 1 { image = try upscale(image, by: preset.scaleFactor) }
        return (image, props)
    }

    /// Lanczos upscale.
    static func upscale(_ image: CGImage, by factor: Double) throws -> CGImage {
        let input = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CILanczosScaleTransform") else { throw ConversionError.unsupported("Upscaling") }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(factor, forKey: kCIInputScaleKey)
        filter.setValue(1.0, forKey: kCIInputAspectRatioKey)
        guard let output = filter.outputImage else { throw ConversionError.encodeFailed("upscaled image") }
        let rect = CGRect(x: 0, y: 0, width: (Double(image.width) * factor).rounded(), height: (Double(image.height) * factor).rounded())
        guard let result = ciContext.createCGImage(output, from: rect, format: .RGBA8,
                                                    colorSpace: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB))
        else { throw ConversionError.encodeFailed("upscaled image") }
        return result
    }

    /// Draws the image over white, for formats with no alpha channel.
    static func flattened(_ image: CGImage) -> CGImage {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return image
        default: break
        }
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return image }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(rect)
        ctx.draw(image, in: rect)
        return ctx.makeImage() ?? image
    }

    /// Metadata to carry over. Orientation is reset because pixels are already upright.
    static func outputProperties(from source: [CFString: Any], target: TargetFormat, preset: Preset,
                                 options: ConversionOptions) -> [CFString: Any] {
        var props: [CFString: Any] = [:]
        if !options.stripMetadata {
            for key in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyIPTCDictionary,
                        kCGImagePropertyTIFFDictionary] {
                if var dict = source[key] as? [CFString: Any] {
                    dict.removeValue(forKey: kCGImagePropertyTIFFOrientation)
                    props[key] = dict
                }
            }
        }
        props[kCGImagePropertyOrientation] = 1
        if target.isLossy { props[kCGImageDestinationLossyCompressionQuality] = preset.quality }
        return props
    }

    /// Writes a CGImage to disk in a raster format.
    static func write(_ image: CGImage, to url: URL, as target: TargetFormat, properties: [CFString: Any]) throws {
        let image = target.flattensAlpha ? flattened(image) : image
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, target.utType.identifier as CFString, 1, nil) else {
            throw ConversionError.unsupported("\(target.displayName) output")
        }
        CGImageDestinationAddImage(dest, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: url)
            throw ConversionError.encodeFailed(url.lastPathComponent)
        }
    }

    /// Converts one image file. Returns the written file.
    public static func convert(_ input: URL, to target: TargetFormat, preset: Preset,
                               options: ConversionOptions) throws -> URL {
        precondition(target.isRasterImage, "use PDFConverter for PDF output")
        let (image, sourceProps) = try loadImage(at: input, preset: preset)
        let output = OutputNaming.outputURL(for: input, extension: target.fileExtension, suffix: preset.filenameSuffix)
        let props = outputProperties(from: sourceProps, target: target, preset: preset, options: options)
        try write(image, to: output, as: target, properties: props)
        return output
    }

    /// Pixel size of an image file, with orientation applied (handy for previews and tests).
    public static func pixelSize(of url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        return orientation >= 5 ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }

    /// Predicted output pixel size for a preset, for the live result line in the wheel.
    public static func predictedSize(of url: URL, preset: Preset) -> CGSize? {
        pixelSize(of: url).map { predictedSize(from: $0, preset: preset) }
    }

    public static func predictedSize(from size: CGSize, preset: Preset) -> CGSize {
        let longEdge = max(size.width, size.height)
        var scale = 1.0
        if let cap = preset.maxPixelSize, longEdge > Double(cap) { scale = Double(cap) / longEdge }
        scale *= preset.scaleFactor
        return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }
}
