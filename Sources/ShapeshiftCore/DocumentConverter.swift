import AppKit
import Foundation
import UniformTypeIdentifiers

/// Text document conversions with the AppKit text system (the same engine as TextEdit and `textutil`).
/// HTML import and printing need the main thread, so this is main-actor isolated.
@MainActor
public enum DocumentConverter {

    public static func convert(_ input: URL, to target: TargetFormat) throws -> URL {
        let isMarkdown = FormatRegistry.markdownExtensions.contains(input.pathExtension.lowercased())
        let output = OutputNaming.outputURL(for: input, extension: target.fileExtension, suffix: nil)
        do {
            if isMarkdown, target == .html {
                // Our own HTML is cleaner than a round-trip through the text system.
                let markdown = try String(contentsOf: input, encoding: .utf8)
                let html = try MarkdownHTML.render(markdown, title: input.deletingPathExtension().lastPathComponent)
                try html.write(to: output, atomically: true, encoding: .utf8)
                return output
            }
            let text = try load(input, isMarkdown: isMarkdown)
            if target == .pdf {
                try printPDF(text, to: output)
            } else {
                try write(text, to: output, as: target)
            }
            return output
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }

    // MARK: Reading

    static func load(_ url: URL, isMarkdown: Bool) throws -> NSAttributedString {
        if isMarkdown {
            let markdown = try String(contentsOf: url, encoding: .utf8)
            let html = try MarkdownHTML.render(markdown, title: url.deletingPathExtension().lastPathComponent)
            return try fromHTML(Data(html.utf8))
        }
        var options: [NSAttributedString.DocumentReadingOptionKey: Any] = [:]
        if let type = documentType(for: url) { options[.documentType] = type }
        if options[.documentType] as? NSAttributedString.DocumentType == .plain {
            options[.characterEncoding] = String.Encoding.utf8.rawValue
        }
        do {
            let text = try NSAttributedString(url: url, options: options, documentAttributes: nil)
            return options[.documentType] as? NSAttributedString.DocumentType == .plain ? styledPlainText(text) : text
        } catch {
            throw ConversionError.unreadable(url)
        }
    }

    static func fromHTML(_ data: Data) throws -> NSAttributedString {
        try NSAttributedString(data: data, options: [
            .documentType: NSAttributedString.DocumentType.html,
            .characterEncoding: String.Encoding.utf8.rawValue,
        ], documentAttributes: nil)
    }

    /// Plain text gets a clean default font instead of 12 pt Helvetica.
    static func styledPlainText(_ text: NSAttributedString) -> NSAttributedString {
        let styled = NSMutableAttributedString(attributedString: text)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        styled.addAttributes([.font: NSFont.systemFont(ofSize: 12), .paragraphStyle: paragraph],
                             range: NSRange(location: 0, length: styled.length))
        return styled
    }

    static func documentType(for url: URL) -> NSAttributedString.DocumentType? {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return nil }
        let table: [(String, NSAttributedString.DocumentType)] = [
            ("org.openxmlformats.wordprocessingml.document", .officeOpenXML),
            ("com.microsoft.word.doc", .docFormat),
            ("com.microsoft.word.wordml", .wordML),
            ("org.oasis-open.opendocument.text", .openDocument),
            (UTType.rtfd.identifier, .rtfd),
            (UTType.flatRTFD.identifier, .rtfd),
            (UTType.rtf.identifier, .rtf),
            (UTType.html.identifier, .html),
            (UTType.plainText.identifier, .plain),
        ]
        return table.first { id, _ in UTType(id).map(type.conforms(to:)) ?? false }?.1
    }

    // MARK: Writing

    static func write(_ text: NSAttributedString, to url: URL, as target: TargetFormat) throws {
        let type: NSAttributedString.DocumentType
        switch target {
        case .docx: type = .officeOpenXML
        case .odt: type = .openDocument
        case .rtf: type = .rtf
        case .html: type = .html
        case .txt: type = .plain
        default: throw ConversionError.unsupported("Document → \(target.displayName)")
        }
        var attributes: [NSAttributedString.DocumentAttributeKey: Any] = [.documentType: type]
        if type == .plain || type == .html { attributes[.characterEncoding] = String.Encoding.utf8.rawValue }
        let data = try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: attributes)
        try data.write(to: url, options: .atomic)
    }

    /// Paginated PDF through the print system, with no panels shown.
    static func printPDF(_ text: NSAttributedString, to url: URL) throws {
        let usesLetter = ["US", "CA", "MX", "PH", "CL", "CO"].contains(Locale.current.region?.identifier ?? "")
        let paper = usesLetter ? NSSize(width: 612, height: 792) : NSSize(width: 595.28, height: 841.89)
        let margin: CGFloat = 54

        let info = NSPrintInfo()
        info.paperSize = paper
        info.topMargin = margin; info.bottomMargin = margin
        info.leftMargin = margin; info.rightMargin = margin
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url

        let width = paper.width - margin * 2
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: paper.height - margin * 2))
        view.appearance = NSAppearance(named: .aqua) // always print dark text on white
        view.isVerticallyResizable = true
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        view.textStorage?.setAttributedString(withDefaultColor(text))
        if let container = view.textContainer { view.layoutManager?.ensureLayout(for: container) }
        view.sizeToFit()

        let op = NSPrintOperation(view: view, printInfo: info)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        guard op.run(), FileManager.default.fileExists(atPath: url.path) else {
            throw ConversionError.encodeFailed(url.lastPathComponent)
        }
    }

    /// Text with no color would follow Dark Mode and print white; make it black.
    static func withDefaultColor(_ text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        result.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: result.length)) { value, range, _ in
            if value == nil { result.addAttribute(.foregroundColor, value: NSColor.black, range: range) }
        }
        return result
    }
}
