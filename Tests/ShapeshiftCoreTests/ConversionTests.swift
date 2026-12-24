import Foundation
import PDFKit
import Testing
@testable import ShapeshiftCore

@Suite(.serialized) struct ImageConversionTests {
    @Test func pngToJpegSmallResizesAndFlattens() async throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let input = try f.image("wide.png", width: 3000, height: 2000)
        let report = await ConversionEngine.run(.init(inputs: [input], target: .jpeg, preset: .small))
        let out = try #require(report.outputs.first)
        #expect(out.lastPathComponent == "wide (Small).jpg")
        #expect(imageType(of: out) == "public.jpeg")
        #expect(ImageConverter.pixelSize(of: out) == CGSize(width: 1280, height: 853))
    }

    @Test func originalKeepsSizeAndLargeDoubles() async throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let input = try f.image("tiny.png", width: 100, height: 50)
        let same = await ConversionEngine.run(.init(inputs: [input], target: .heic, preset: .original))
        #expect(ImageConverter.pixelSize(of: try #require(same.outputs.first)) == CGSize(width: 100, height: 50))
        let large = await ConversionEngine.run(.init(inputs: [input], target: .tiff, preset: .large))
        let out = try #require(large.outputs.first)
        #expect(out.lastPathComponent == "tiny (Large).tiff")
        #expect(ImageConverter.pixelSize(of: out) == CGSize(width: 200, height: 100))
    }

    @Test func smallNeverUpscales() async throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let input = try f.image("icon.png", width: 64, height: 64)
        let report = await ConversionEngine.run(.init(inputs: [input], target: .jpeg, preset: .small))
        #expect(ImageConverter.pixelSize(of: try #require(report.outputs.first)) == CGSize(width: 64, height: 64))
    }

    @Test func predictedSizeMatchesPresets() throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let input = try f.image("p.png", width: 4000, height: 3000)
        #expect(ImageConverter.predictedSize(of: input, preset: .medium) == CGSize(width: 2560, height: 1920))
        #expect(ImageConverter.predictedSize(of: input, preset: .large) == CGSize(width: 8000, height: 6000))
    }

    @Test func batchRunsEveryFileAndSkipsNoOps() async throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let a = try f.image("a.png", width: 300, height: 200)
        let b = try f.image("b.jpg", width: 300, height: 200, type: .jpeg)
        let c = try f.image("c.png", width: 300, height: 200)
        let report = await ConversionEngine.run(.init(inputs: [a, b, c], target: .jpeg, preset: .original))
        #expect(report.outputs.count == 2)
        #expect(report.skipped == [b])
        #expect(report.failures.isEmpty)
    }

    @Test func imagesToPDFAndMerge() async throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let a = try f.image("a.png", width: 600, height: 400)
        let b = try f.image("b.png", width: 400, height: 600)

        let single = await ConversionEngine.run(.init(inputs: [a], target: .pdf, preset: .original))
        let pdfURL = try #require(single.outputs.first)
        let pdf = try #require(PDFDocument(url: pdfURL))
        #expect(pdf.pageCount == 1)
        #expect(pdf.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 600, height: 400))

        let merged = await ConversionEngine.run(.init(inputs: [a, b], target: .combinedPDF, preset: .a4))
        let out = try #require(merged.outputs.first)
        #expect(out.lastPathComponent == "Combined (2 images).pdf")
        let doc = try #require(PDFDocument(url: out))
        #expect(doc.pageCount == 2)
        // Landscape image → landscape A4, portrait → portrait.
        #expect(Int(doc.page(at: 0)!.bounds(for: .mediaBox).width) == 841)
        #expect(Int(doc.page(at: 1)!.bounds(for: .mediaBox).width) == 595)
    }
}

@Suite(.serialized) struct PDFConversionTests {
    @Test func multiPagePDFRendersIntoAFolder() async throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let input = try f.pdf("report.pdf", pages: 3)
        let report = await ConversionEngine.run(.init(inputs: [input], target: .png, preset: .dpi150))
        let folder = try #require(report.outputs.first)
        #expect(folder.lastPathComponent == "report (PNG pages)")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        #expect(files == ["report 1.png", "report 2.png", "report 3.png"])
        // Letter at 150 dpi = 1275 × 1650 px.
        #expect(ImageConverter.pixelSize(of: folder.appendingPathComponent(files[0])) == CGSize(width: 1275, height: 1650))
    }

    @Test func singlePagePDFRendersNextToIt() async throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let input = try f.pdf("one.pdf", pages: 1)
        let report = await ConversionEngine.run(.init(inputs: [input], target: .jpeg, preset: .dpi72))
        let out = try #require(report.outputs.first)
        #expect(out.lastPathComponent == "one (72 dpi).jpg")
        #expect(ImageConverter.pixelSize(of: out) == CGSize(width: 612, height: 792))
    }

    @Test func textExtraction() async throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let input = try f.pdf("t.pdf", pages: 2)
        let txt = await ConversionEngine.run(.init(inputs: [input], target: .txt, preset: .original))
        let text = try String(contentsOf: try #require(txt.outputs.first), encoding: .utf8)
        #expect(text.contains("Page 1 hello wheel") && text.contains("Page 2"))
        let rtf = await ConversionEngine.run(.init(inputs: [input], target: .rtf, preset: .original))
        #expect(rtf.succeeded)
    }

    @Test func compression() async throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let input = try f.pdf("big.pdf", pages: 2)
        let report = await ConversionEngine.run(.init(inputs: [input], target: .compressedPDF, preset: .balanced))
        let out = try #require(report.outputs.first)
        #expect(out.lastPathComponent == "big (Compressed).pdf")
        #expect(PDFDocument(url: out)?.pageCount == 2)
    }
}

@Suite(.serialized) struct DocumentConversionTests {
    @Test func docxToPDF() async throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let input = try f.docx("letter.docx", "Dear wheel, this is a letter.")
        let report = await ConversionEngine.run(.init(inputs: [input], target: .pdf, preset: .original))
        #expect(report.failures.map(\.message) == [])
        let docURL = try #require(report.outputs.first)
        let doc = try #require(PDFDocument(url: docURL))
        #expect(doc.pageCount >= 1)
        #expect(doc.string?.contains("Dear wheel") == true)
    }

    @Test func longTextPaginates() async throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let input = try f.text("long.txt", (1...400).map { "Line \($0) of a long document." }.joined(separator: "\n"))
        let report = await ConversionEngine.run(.init(inputs: [input], target: .pdf, preset: .original))
        let docURL = try #require(report.outputs.first)
        let doc = try #require(PDFDocument(url: docURL))
        #expect(doc.pageCount > 3)
    }

    @Test func docxRoundTrips() async throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let input = try f.docx("memo.docx", "Hello from Word")
        for target in [TargetFormat.rtf, .html, .txt, .odt] {
            let report = await ConversionEngine.run(.init(inputs: [input], target: target, preset: .original))
            let out = try #require(report.outputs.first, "\(target)")
            #expect(out.pathExtension == target.fileExtension)
        }
        let txt = f.url("memo.txt")
        #expect(try String(contentsOf: txt, encoding: .utf8).contains("Hello from Word"))
    }

    @Test func markdownToHTMLAndPDF() async throws {
        let f = try Fixtures(); defer { f.cleanup() }
        let md = """
        # Wheel

        Some **bold** and *italic* and `code`, plus a [link](https://example.com).

        - one
        - two

        | a | b |
        |---|---|
        | 1 | 2 |
        """
        let input = try f.text("readme.md", md)
        let html = await ConversionEngine.run(.init(inputs: [input], target: .html, preset: .original))
        let page = try String(contentsOf: try #require(html.outputs.first), encoding: .utf8)
        #expect(page.contains("<h1>Wheel</h1>"))
        #expect(page.contains("<strong>bold</strong>") && page.contains("<em>italic</em>") && page.contains("<code>code</code>"))
        #expect(page.contains("<a href=\"https://example.com\">link</a>"))
        #expect(page.contains("<ul>\n<li><p>one</p>\n</li>") || page.contains("<li><p>one</p>"))
        #expect(page.contains("<th>a</th>") && page.contains("<td>1</td>"))

        let pdf = await ConversionEngine.run(.init(inputs: [input], target: .pdf, preset: .original))
        let docURL = try #require(pdf.outputs.first)
        let doc = try #require(PDFDocument(url: docURL))
        #expect(doc.string?.contains("Wheel") == true)
    }
}
