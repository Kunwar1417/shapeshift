import Foundation
import ImageIO
import UniformTypeIdentifiers

/// One slice of the wheel: a target format and the presets for its outer ring.
public struct WheelOption: Sendable, Hashable, Identifiable {
    public let target: TargetFormat
    public let presets: [Preset]
    public let defaultPreset: Preset

    public var id: TargetFormat { target }

    public init(target: TargetFormat, presets: [Preset], defaultPreset: Preset) {
        self.target = target
        self.presets = presets
        self.defaultPreset = defaultPreset
    }
}

/// The single source of truth for what converts to what.
/// The UI must ask the registry; it never hardcodes formats.
public struct FormatRegistry: Sendable {
    /// UTType identifiers ImageIO can read on this machine.
    public let readableImageTypes: Set<String>
    /// UTType identifiers ImageIO can write on this machine.
    public let writableImageTypes: Set<String>

    /// Registry built from what ImageIO actually supports on this Mac.
    public static let current = FormatRegistry(
        readableImageTypes: Set((CGImageSourceCopyTypeIdentifiers() as? [String]) ?? []),
        writableImageTypes: Set((CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? [])
    )

    public init(readableImageTypes: Set<String>, writableImageTypes: Set<String>) {
        self.readableImageTypes = readableImageTypes
        self.writableImageTypes = writableImageTypes
    }

    // MARK: Source classification

    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd"]
    static let documentTypes: [UTType] = [
        .rtf, .rtfd, .flatRTFD, .html, .plainText,
        UTType("org.openxmlformats.wordprocessingml.document"),
        UTType("com.microsoft.word.doc"),
        UTType("org.oasis-open.opendocument.text"),
        UTType("com.microsoft.word.wordml"),
    ].compactMap { $0 }

    /// The UTType of a file, from its extension.
    public func type(of url: URL) -> UTType? {
        UTType(filenameExtension: url.pathExtension.lowercased())
    }

    public func sourceKind(for url: URL) -> SourceKind? {
        let ext = url.pathExtension.lowercased()
        if Self.markdownExtensions.contains(ext) { return .markdown }
        guard let type = type(of: url) else { return nil }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .image), readableImageTypes.contains(type.identifier) { return .image }
        if Self.documentTypes.contains(where: { type.conforms(to: $0) }) { return .document }
        return nil
    }

    /// The target format a file already is, so we never offer "PNG → PNG".
    func ownTarget(for url: URL) -> TargetFormat? {
        guard let type = type(of: url) else { return nil }
        if Self.markdownExtensions.contains(url.pathExtension.lowercased()) { return nil }
        return TargetFormat.allCases.first { target in
            switch target {
            case .combinedPDF, .compressedPDF: false
            case .txt: type == .plainText
            default: type.conforms(to: target.utType)
            }
        }
    }

    // MARK: Targets

    private func isWritable(_ target: TargetFormat) -> Bool {
        guard target.isRasterImage else { return true }
        return writableImageTypes.contains(target.utType.identifier)
    }

    /// Ordered candidate targets for one kind of source (before removing the file's own format).
    func candidates(for kind: SourceKind) -> [TargetFormat] {
        switch kind {
        case .image: [.png, .jpeg, .heic, .avif, .tiff, .gif, .bmp, .pdf].filter(isWritable)
        case .pdf: [.png, .jpeg, .compressedPDF, .txt, .rtf].filter(isWritable)
        case .document: [.pdf, .docx, .rtf, .html, .txt, .odt]
        case .markdown: [.pdf, .html, .docx, .rtf]
        }
    }

    /// The wheel's slices for a selection of files. With several files, a target is offered only
    /// if every file can make it. Files already in the target format are skipped at conversion time.
    public func options(for urls: [URL]) -> [WheelOption] {
        let kinds = urls.compactMap(sourceKind(for:))
        guard !urls.isEmpty, kinds.count == urls.count else { return [] }
        let kindSet = Set(kinds)

        // Intersection of candidates, keeping the first kind's order.
        var targets = candidates(for: kinds[0])
        for kind in kindSet { targets = targets.filter(candidates(for: kind).contains) }

        // Drop a target only if *every* file is already in that format.
        let owns = urls.map(ownTarget(for:))
        targets = targets.filter { target in !owns.allSatisfy { $0 == target } }

        // Several images can also be merged into one PDF.
        if kindSet == [.image], urls.count > 1 {
            if let i = targets.firstIndex(of: .pdf) { targets.insert(.combinedPDF, at: i + 1) }
            else { targets.append(.combinedPDF) }
        }

        return targets.map { target in
            let presets = presets(for: target, kinds: kindSet)
            let preferred: [Preset] = [.original, .fitImage, .dpi150, .balanced]
            let fallback = preferred.first(where: presets.contains) ?? presets[0]
            return WheelOption(target: target, presets: presets, defaultPreset: fallback)
        }
    }

    /// Outer-ring presets for a target, given the kinds of files selected.
    public func presets(for target: TargetFormat, kinds: Set<SourceKind>) -> [Preset] {
        if kinds.count > 1 { return [.original] }
        switch (kinds.first, target) {
        case (.image, .combinedPDF): return [.fitImage, .a4, .letter]
        case (.image, _) where target.isRasterImage || target == .pdf:
            return [.small, .medium, .original, .large]
        case (.pdf, .png), (.pdf, .jpeg): return [.dpi72, .dpi150, .dpi300]
        case (.pdf, .compressedPDF): return [.smallest, .balanced]
        default: return [.original]
        }
    }
}
