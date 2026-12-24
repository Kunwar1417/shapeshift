import Foundation

/// Markdown → standalone HTML, using Foundation's built-in CommonMark/GFM parser (offline).
public enum MarkdownHTML {
    public static func render(_ markdown: String, title: String) throws -> String {
        let parsed = try AttributedString(
            markdown: markdown,
            options: .init(allowsExtendedAttributes: true, interpretedSyntax: .full,
                           failurePolicy: .returnPartiallyParsedIfPossible)
        )
        return document(body: body(of: parsed), title: title)
    }

    // MARK: Blocks

    static func body(of text: AttributedString) -> String {
        var html = ""
        var open: [PresentationIntent.IntentType] = [] // outermost first

        for (intent, range) in text.runs[\.presentationIntent] {
            let path = Array((intent?.components ?? []).reversed())
            var shared = 0
            while shared < min(open.count, path.count), open[shared].identity == path[shared].identity { shared += 1 }
            html += closeTags(open, from: shared)
            for (i, block) in path.enumerated() where i >= shared {
                html += openTag(block.kind, parent: i > 0 ? path[i - 1].kind : nil)
            }
            open = path

            let isCode = path.last.map { if case .codeBlock = $0.kind { true } else { false } } ?? false
            html += isCode ? escape(String(text[range].characters)) : inline(text[range])
        }
        html += closeTags(open, from: 0)
        return html
    }

    static func openTag(_ kind: PresentationIntent.Kind, parent: PresentationIntent.Kind?) -> String {
        switch kind {
        case .paragraph: "<p>"
        case .header(let level): "<h\(level)>"
        case .orderedList: "<ol>"
        case .unorderedList: "<ul>"
        case .listItem: "<li>"
        case .codeBlock(let language):
            language.map { "<pre><code class=\"language-\(escape($0))\">" } ?? "<pre><code>"
        case .blockQuote: "<blockquote>"
        case .thematicBreak: "<hr>"
        case .table: "<table>"
        case .tableHeaderRow: "<thead><tr>"
        case .tableRow: "<tr>"
        case .tableCell:
            if case .tableHeaderRow = parent { "<th>" } else { "<td>" }
        @unknown default: "<div>"
        }
    }

    /// Closes `stack[from...]`, innermost first.
    static func closeTags(_ stack: [PresentationIntent.IntentType], from start: Int) -> String {
        guard start < stack.count else { return "" }
        return (start..<stack.count).reversed()
            .map { closeTag(stack[$0].kind, parent: $0 > 0 ? stack[$0 - 1].kind : nil) }
            .joined()
    }

    static func closeTag(_ kind: PresentationIntent.Kind, parent: PresentationIntent.Kind?) -> String {
        switch kind {
        case .paragraph: "</p>\n"
        case .header(let level): "</h\(level)>\n"
        case .orderedList: "</ol>\n"
        case .unorderedList: "</ul>\n"
        case .listItem: "</li>\n"
        case .codeBlock: "</code></pre>\n"
        case .blockQuote: "</blockquote>\n"
        case .thematicBreak: "\n"
        case .table: "</table>\n"
        case .tableHeaderRow: "</tr></thead>\n"
        case .tableRow: "</tr>\n"
        case .tableCell:
            if case .tableHeaderRow = parent { "</th>" } else { "</td>" }
        @unknown default: "</div>"
        }
    }

    // MARK: Inline

    static func inline(_ text: AttributedSubstring) -> String {
        var html = ""
        for run in text.runs {
            let raw = String(text[run.range].characters)
            let style = run.inlinePresentationIntent ?? []
            if style.contains(.softBreak) { html += "\n"; continue }
            if style.contains(.lineBreak) { html += "<br>\n"; continue }
            if style.contains(.inlineHTML) || style.contains(.blockHTML) { html += raw; continue }

            var piece = escape(raw)
            if style.contains(.code) { piece = "<code>\(piece)</code>" }
            if style.contains(.emphasized) { piece = "<em>\(piece)</em>" }
            if style.contains(.stronglyEmphasized) { piece = "<strong>\(piece)</strong>" }
            if style.contains(.strikethrough) { piece = "<del>\(piece)</del>" }
            if let image = run.imageURL {
                piece = "<img src=\"\(escape(image.absoluteString))\" alt=\"\(escape(raw))\">"
            } else if let link = run.link {
                piece = "<a href=\"\(escape(link.absoluteString))\">\(piece)</a>"
            }
            html += piece
        }
        return html
    }

    static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for c in s {
            switch c {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(c)
            }
        }
        return out
    }

    // MARK: Page

    static func document(body: String, title: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escape(title))</title>
        <style>
        body { font-family: -apple-system, "Helvetica Neue", Helvetica, sans-serif; font-size: 15px; line-height: 1.55;
               color: #1d1d1f; max-width: 720px; margin: 48px auto; padding: 0 24px; }
        h1, h2, h3, h4 { line-height: 1.2; margin: 1.4em 0 0.5em; }
        h1 { font-size: 2em; } h2 { font-size: 1.5em; } h3 { font-size: 1.2em; }
        p { margin: 0 0 0.9em; }
        li > p { margin: 0; }
        a { color: #0066cc; }
        code { font-family: "SF Mono", Menlo, monospace; font-size: 0.88em; background: #f2f2f4; padding: 0.1em 0.3em; border-radius: 4px; }
        pre { background: #f5f5f7; padding: 14px 16px; border-radius: 10px; overflow-x: auto; }
        pre code { background: none; padding: 0; }
        blockquote { margin: 0 0 1em; padding: 0.2em 1em; border-left: 3px solid #d2d2d7; color: #515154; }
        table { border-collapse: collapse; margin: 0 0 1em; }
        th, td { border: 1px solid #d2d2d7; padding: 6px 10px; text-align: left; }
        th { background: #f5f5f7; }
        hr { border: none; border-top: 1px solid #d2d2d7; margin: 2em 0; }
        img { max-width: 100%; }
        </style>
        </head>
        <body>
        \(body)</body>
        </html>
        """
    }
}
