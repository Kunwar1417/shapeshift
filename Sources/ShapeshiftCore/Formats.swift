import Foundation
import UniformTypeIdentifiers

/// What kind of file a source is. Decides which converter handles it.
public enum SourceKind: String, Sendable, Hashable {
    case image, pdf, document, markdown
}

/// A slice on the inner ring.
public enum TargetFormat: String, CaseIterable, Sendable, Hashable, Identifiable {
    case png, jpeg, heic, avif, tiff, gif, bmp
    case pdf, combinedPDF, compressedPDF
    case docx, rtf, html, txt, odt

    public var id: String { rawValue }

    /// Short label shown on the slice.
    public var displayName: String {
        switch self {
        case .png: "PNG"
        case .jpeg: "JPG"
        case .heic: "HEIC"
        case .avif: "AVIF"
        case .tiff: "TIFF"
        case .gif: "GIF"
        case .bmp: "BMP"
        case .pdf: "PDF"
        case .combinedPDF: "Merge PDF"
        case .compressedPDF: "Compress"
        case .docx: "Word"
        case .rtf: "RTF"
        case .html: "HTML"
        case .txt: "Text"
        case .odt: "ODT"
        }
    }

    public var fileExtension: String {
        switch self {
        case .png: "png"
        case .jpeg: "jpg"
        case .heic: "heic"
        case .avif: "avif"
        case .tiff: "tiff"
        case .gif: "gif"
        case .bmp: "bmp"
        case .pdf, .combinedPDF, .compressedPDF: "pdf"
        case .docx: "docx"
        case .rtf: "rtf"
        case .html: "html"
        case .txt: "txt"
        case .odt: "odt"
        }
    }

    /// The UTType written to disk.
    public var utType: UTType {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        case .heic: .heic
        case .avif: UTType("public.avif") ?? .image
        case .tiff: .tiff
        case .gif: .gif
        case .bmp: .bmp
        case .pdf, .combinedPDF, .compressedPDF: .pdf
        case .docx: UTType("org.openxmlformats.wordprocessingml.document") ?? .data
        case .rtf: .rtf
        case .html: .html
        case .txt: .plainText
        case .odt: UTType("org.oasis-open.opendocument.text") ?? .data
        }
    }

    /// SF Symbol for the slice.
    public var symbolName: String {
        switch self {
        case .png: "photo"
        case .jpeg: "photo.fill"
        case .heic: "camera.aperture"
        case .avif: "sparkles"
        case .tiff: "photo.stack"
        case .gif: "square.stack.3d.forward.dottedline"
        case .bmp: "square.grid.3x3"
        case .pdf: "doc.richtext"
        case .combinedPDF: "rectangle.stack"
        case .compressedPDF: "arrow.down.right.and.arrow.up.left"
        case .docx: "doc.text"
        case .rtf: "textformat"
        case .html: "chevron.left.forwardslash.chevron.right"
        case .txt: "text.alignleft"
        case .odt: "doc.plaintext"
        }
    }

    /// True for raster image outputs written with ImageIO.
    public var isRasterImage: Bool {
        switch self {
        case .png, .jpeg, .heic, .avif, .tiff, .gif, .bmp: true
        default: false
        }
    }

    /// Formats with no alpha channel; transparency is flattened onto white.
    public var flattensAlpha: Bool { self == .jpeg || self == .bmp }

    public var isLossy: Bool { self == .jpeg || self == .heic || self == .avif }
}

/// A slice on the outer ring.
public enum Preset: String, CaseIterable, Sendable, Hashable, Identifiable {
    // Raster size presets
    case small, medium, original, large
    // Page size for "Merge PDF"
    case fitImage, a4, letter
    // PDF → image resolution
    case dpi72, dpi150, dpi300
    // PDF compression
    case smallest, balanced

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .original: "Original"
        case .large: "Large"
        case .fitImage: "Fit"
        case .a4: "A4"
        case .letter: "Letter"
        case .dpi72: "72 dpi"
        case .dpi150: "150 dpi"
        case .dpi300: "300 dpi"
        case .smallest: "Smallest"
        case .balanced: "Balanced"
        }
    }

    /// One-line explanation shown in the result capsule.
    public var detail: String {
        switch self {
        case .small: "≤ 1280 px"
        case .medium: "≤ 2560 px"
        case .original: "Same size"
        case .large: "2× upscale"
        case .fitImage: "Page fits image"
        case .a4: "A4 pages"
        case .letter: "US Letter pages"
        case .dpi72: "Screen"
        case .dpi150: "Standard"
        case .dpi300: "Print"
        case .smallest: "Max compression"
        case .balanced: "Good quality"
        }
    }

    public var symbolName: String {
        switch self {
        case .small: "s.circle"
        case .medium: "m.circle"
        case .original: "equal.circle"
        case .large: "l.circle"
        case .fitImage: "aspectratio"
        case .a4: "doc"
        case .letter: "envelope"
        case .dpi72: "display"
        case .dpi150: "rectangle.and.text.magnifyingglass"
        case .dpi300: "printer"
        case .smallest: "arrow.down.circle"
        case .balanced: "circle.lefthalf.filled"
        }
    }

    /// Text appended to the output filename, e.g. "photo (Small).png". `nil` = no suffix.
    public var filenameSuffix: String? {
        switch self {
        case .original, .fitImage: nil
        case .small, .medium, .large, .a4, .letter: displayName
        case .dpi150: nil
        case .dpi72, .dpi300: displayName
        case .smallest: "Smallest"
        case .balanced: "Compressed"
        }
    }

    /// Maximum long edge in pixels for raster size presets (`nil` = no cap).
    public var maxPixelSize: Int? {
        switch self {
        case .small: 1280
        case .medium: 2560
        default: nil
        }
    }

    /// Upscale factor for raster size presets.
    public var scaleFactor: Double { self == .large ? 2 : 1 }

    /// Lossy encoder quality.
    public var quality: Double {
        switch self {
        case .small: 0.7
        case .medium: 0.85
        default: 0.92
        }
    }

    /// Render resolution for PDF → image.
    public var dpi: Double {
        switch self {
        case .dpi72: 72
        case .dpi300: 300
        default: 150
        }
    }
}

/// User options that apply to every conversion.
public struct ConversionOptions: Sendable, Hashable {
    public var stripMetadata: Bool

    public init(stripMetadata: Bool = false) {
        self.stripMetadata = stripMetadata
    }
}
