import AppKit
import CoreGraphics
import Foundation
import ImageIO
import PDFKit

/// PDF conversions with PDFKit and Quartz. Thread-safe; runs off the main thread.
public enum PDFConverter {

    // MARK: PDF → images

    /// Renders every page. One page → one file next to the PDF; several → a folder of numbered files.
    /// Returns the top-level item created (the file, or the folder).
    public static func renderPages(of input: URL, to target: TargetFormat, preset: Preset) throws -> [URL] {
        guard target.isRasterImage else { throw ConversionError.unsupported("PDF → \(target.displayName)") }
        guard let doc = PDFDocument(url: input), doc.pageCount > 0 else { throw ConversionError.unreadable(input) }

        let stem = input.deletingPathExtension().lastPathComponent
        let folder: URL?
        if doc.pageCount > 1 {
            var label = "\(target.displayName) pages"
            if let suffix = preset.filenameSuffix { label += ", \(suffix)" }
            let dir = OutputNaming.outputFolder(for: input, label: label)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            folder = dir
        } else {
            folder = nil
        }

        let digits = String(doc.pageCount).count
        var outputs: [URL] = []
        for index in 0..<doc.pageCount {
            guard let page = doc.page(at: index) else { continue }
            let image = try render(page, dpi: preset.dpi)
            let output: URL
            if let folder {
                let number = String(repeating: "0", count: digits - String(index + 1).count) + String(index + 1)
                output = OutputNaming.unique(folder.appendingPathComponent("\(stem) \(number)")
                    .appendingPathExtension(target.fileExtension))
            } else {
                output = OutputNaming.outputURL(for: input, extension: target.fileExtension, suffix: preset.filenameSuffix)
            }
            var props: [CFString: Any] = [kCGImagePropertyDPIWidth: preset.dpi, kCGImagePropertyDPIHeight: preset.dpi]
            if target.isLossy { props[kCGImageDestinationLossyCompressionQuality] = 0.9 }
            try ImageConverter.write(image, to: output, as: target, properties: props)
            outputs.append(output)
        }
        if let folder { return [folder] }
        return outputs
    }

    /// Rasterizes one page on white at the given resolution. Honors page rotation.
    static func render(_ page: PDFPage, dpi: Double) throws -> CGImage {
        let box = page.bounds(for: .cropBox)
        let rotated = page.rotation % 180 != 0
        let size = rotated ? CGSize(width: box.height, height: box.width) : box.size
        let scale = dpi / 72
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw ConversionError.encodeFailed("page image") }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: ctx) // applies rotation itself
        guard let image = ctx.makeImage() else { throw ConversionError.encodeFailed("page image") }
        return image
    }

    // MARK: PDF → text

    public static func extractText(from input: URL, to target: TargetFormat) throws -> URL {
        guard let doc = PDFDocument(url: input) else { throw ConversionError.unreadable(input) }
        let output = OutputNaming.outputURL(for: input, extension: target.fileExtension, suffix: nil)
        switch target {
        case .txt:
            try (doc.string ?? "").write(to: output, atomically: true, encoding: .utf8)
        case .rtf:
            let text = NSMutableAttributedString()
            for i in 0..<doc.pageCount {
                guard let page = doc.page(at: i), let pageText = page.attributedString else { continue }
                if i > 0 { text.append(NSAttributedString(string: "\n\u{000C}")) } // page break
                text.append(pageText)
            }
            let data = try text.data(from: NSRange(location: 0, length: text.length),
                                     documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
            try data.write(to: output)
        default:
            throw ConversionError.unsupported("PDF → \(target.displayName)")
        }
        return output
    }

    // MARK: PDF → smaller PDF

    public static func compress(_ input: URL, preset: Preset) throws -> URL {
        guard let doc = PDFDocument(url: input) else { throw ConversionError.unreadable(input) }
        let output = OutputNaming.outputURL(for: input, extension: "pdf", suffix: preset.filenameSuffix)
        var options: [PDFDocumentWriteOption: Any] = [.saveImagesAsJPEGOption: true]
        if preset == .smallest { options[.optimizeImagesForScreenOption] = true }
        guard doc.write(to: output, withOptions: options) else {
            try? FileManager.default.removeItem(at: output)
            throw ConversionError.encodeFailed(output.lastPathComponent)
        }
        return output
    }

    // MARK: Images → PDF

    /// One PDF per image (`combine == false`) or a single merged PDF (`combine == true`).
    public static func imagesToPDF(_ inputs: [URL], preset: Preset, combine: Bool) throws -> [URL] {
        if combine {
            guard let first = inputs.first else { return [] }
            let name = inputs.count > 1 ? "Combined (\(inputs.count) images)" : first.deletingPathExtension().lastPathComponent
            let output = OutputNaming.unique(first.deletingLastPathComponent()
                .appendingPathComponent(name).appendingPathExtension("pdf"))
            try writePDF(images: inputs, to: output, pagePreset: preset, sizePreset: .original)
            return [output]
        }
        return try inputs.map { input in
            let output = OutputNaming.outputURL(for: input, extension: "pdf", suffix: preset.filenameSuffix)
            try writePDF(images: [input], to: output, pagePreset: .fitImage, sizePreset: preset)
            return output
        }
    }

    private static func writePDF(images: [URL], to output: URL, pagePreset: Preset, sizePreset: Preset) throws {
        var mediaBox = CGRect.zero
        guard let ctx = CGContext(output as CFURL, mediaBox: &mediaBox, nil) else {
            throw ConversionError.encodeFailed(output.lastPathComponent)
        }
        do {
            for url in images {
                let (image, props) = try ImageConverter.loadImage(at: url, preset: sizePreset)
                let embedded = compressedForEmbedding(image, quality: sizePreset.quality)
                let imageSize = pointSize(of: image, properties: props, preset: sizePreset)

                var page: CGRect
                var drawRect: CGRect
                switch pagePreset {
                case .a4, .letter:
                    var paper = pagePreset == .a4 ? CGSize(width: 595.28, height: 841.89) : CGSize(width: 612, height: 792)
                    if imageSize.width > imageSize.height { paper = CGSize(width: paper.height, height: paper.width) }
                    page = CGRect(origin: .zero, size: paper)
                    drawRect = aspectFit(imageSize, in: page.insetBy(dx: 28, dy: 28))
                default:
                    page = CGRect(origin: .zero, size: imageSize)
                    drawRect = page
                }
                ctx.beginPDFPage([kCGPDFContextMediaBox: NSData(bytes: &page, length: MemoryLayout<CGRect>.size)] as CFDictionary)
                ctx.interpolationQuality = .high
                ctx.draw(embedded, in: drawRect)
                ctx.endPDFPage()
            }
            ctx.closePDF()
        } catch {
            ctx.closePDF()
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }

    /// Re-wraps pixels as JPEG (opaque) or PNG (transparent) data so Quartz embeds them compressed
    /// instead of as raw bitmaps. Keeps PDFs close to the size of the source images.
    static func compressedForEmbedding(_ image: CGImage, quality: Double) -> CGImage {
        let opaque: Bool
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: opaque = true
        default: opaque = false
        }
        let data = NSMutableData()
        let type = (opaque ? "public.jpeg" : "public.png") as CFString
        guard let dest = CGImageDestinationCreateWithData(data, type, 1, nil) else { return image }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest), let provider = CGDataProvider(data: data) else { return image }
        let wrapped = opaque
            ? CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            : CGImage(pngDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        return wrapped ?? image
    }

    /// Page size in points, using the image's DPI when it has one (72 otherwise).
    static func pointSize(of image: CGImage, properties: [CFString: Any], preset: Preset) -> CGSize {
        let dpi = (properties[kCGImagePropertyDPIWidth] as? Double).flatMap { $0 > 0 ? $0 : nil } ?? 72
        let scale = 72 / dpi
        return CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale)
    }

    static func aspectFit(_ size: CGSize, in rect: CGRect) -> CGRect {
        let scale = min(rect.width / size.width, rect.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: rect.midX - fitted.width / 2, y: rect.midY - fitted.height / 2,
                      width: fitted.width, height: fitted.height)
    }
}
