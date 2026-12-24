import Foundation
import Testing
@testable import ShapeshiftCore

@Suite struct RegistryTests {
    /// A registry that can read WebP but not write it, like current macOS.
    let registry = FormatRegistry(
        readableImageTypes: ["public.jpeg", "public.png", "public.heic", "public.tiff", "com.compuserve.gif",
                             "com.microsoft.bmp", "org.webmproject.webp", "public.avif"],
        writableImageTypes: ["public.jpeg", "public.png", "public.heic", "public.tiff", "com.compuserve.gif",
                             "com.microsoft.bmp", "public.avif"]
    )

    func targets(_ names: String...) -> [TargetFormat] {
        registry.options(for: names.map { URL(fileURLWithPath: "/tmp/\($0)") }).map(\.target)
    }

    @Test func jpegOffersOtherImageFormatsAndPDF() {
        let t = targets("photo.jpg")
        #expect(t == [.png, .heic, .avif, .tiff, .gif, .bmp, .pdf])
        #expect(!t.contains(.jpeg))
    }

    @Test func webpIsReadableButNeverATarget() {
        #expect(registry.sourceKind(for: URL(fileURLWithPath: "/tmp/a.webp")) == .image)
        #expect(targets("a.webp").contains(.png))
        #expect(!TargetFormat.allCases.map(\.fileExtension).contains("webp"))
    }

    @Test func unwritableFormatsAreHidden() {
        let noAVIF = FormatRegistry(readableImageTypes: registry.readableImageTypes,
                                    writableImageTypes: registry.writableImageTypes.subtracting(["public.avif"]))
        #expect(!noAVIF.options(for: [URL(fileURLWithPath: "/tmp/a.png")]).map(\.target).contains(.avif))
    }

    @Test func mixedImageBatchKeepsSharedFormatsAndOffersMerge() {
        let t = targets("a.jpg", "b.png")
        #expect(t.contains(.jpeg) && t.contains(.png)) // not every file is already JPG or PNG
        #expect(t.firstIndex(of: .combinedPDF) == t.firstIndex(of: .pdf)! + 1)
    }

    @Test func pdfTargets() {
        #expect(targets("doc.pdf") == [.png, .jpeg, .compressedPDF, .txt, .rtf])
    }

    @Test func documentTargetsExcludeOwnFormat() {
        #expect(targets("letter.docx") == [.pdf, .rtf, .html, .txt, .odt])
        #expect(targets("notes.txt") == [.pdf, .docx, .rtf, .html, .odt])
        #expect(targets("readme.md") == [.pdf, .html, .docx, .rtf])
    }

    @Test func mixedKindsIntersectAndUseOriginalOnly() {
        let options = registry.options(for: [URL(fileURLWithPath: "/tmp/a.png"), URL(fileURLWithPath: "/tmp/b.pdf")])
        #expect(options.map(\.target) == [.png, .jpeg])
        #expect(options.allSatisfy { $0.presets == [.original] })
    }

    @Test func unknownFilesOfferNothing() {
        #expect(targets("archive.zip").isEmpty)
        #expect(targets("a.png", "archive.zip").isEmpty)
    }

    @Test func presetsAndDefaults() {
        let image = registry.options(for: [URL(fileURLWithPath: "/tmp/a.png")])
        #expect(image[0].presets == [.small, .medium, .original, .large])
        #expect(image[0].defaultPreset == .original)

        let pdf = registry.options(for: [URL(fileURLWithPath: "/tmp/a.pdf")])
        #expect(pdf.first { $0.target == .png }?.defaultPreset == .dpi150)
        #expect(pdf.first { $0.target == .compressedPDF }?.defaultPreset == .balanced)

        let merge = registry.options(for: [URL(fileURLWithPath: "/tmp/a.png"), URL(fileURLWithPath: "/tmp/b.png")])
        #expect(merge.first { $0.target == .combinedPDF }?.defaultPreset == .fitImage)

        let doc = registry.options(for: [URL(fileURLWithPath: "/tmp/a.rtf")])
        #expect(doc.allSatisfy { $0.presets == [.original] })
    }
}

@Suite struct NamingTests {
    @Test func suffixesAndCollisions() throws {
        let f = try Fixtures()
        defer { f.cleanup() }
        let input = f.url("photo.jpg")
        let first = OutputNaming.outputURL(for: input, extension: "png", suffix: nil)
        #expect(first.lastPathComponent == "photo.png")
        // Reserved but not yet written: a parallel job must still get a different name.
        let second = OutputNaming.outputURL(for: input, extension: "png", suffix: nil)
        #expect(second.lastPathComponent == "photo 2.png")
        #expect(OutputNaming.outputURL(for: input, extension: "png", suffix: "Small").lastPathComponent
                == "photo (Small).png")

        OutputNaming.releaseReservations([first, second])
        try Data().write(to: first)
        #expect(OutputNaming.outputURL(for: input, extension: "png", suffix: nil).lastPathComponent == "photo 2.png")
    }
}

@Suite struct GeometryTests {
    let g = WheelGeometry()

    @Test func centerAndOutside() {
        #expect(g.hit(dx: 5, dy: 5, presetCounts: [4, 4], active: nil) == .center)
        #expect(g.hit(dx: 0, dy: -400, presetCounts: [4, 4], active: nil) == .outside)
    }

    @Test func innerSlicesGoClockwiseFromTop() {
        let counts = [4, 4, 4, 4]
        #expect(g.hit(dx: 0, dy: -100, presetCounts: counts, active: nil) == .inner(0))   // up
        #expect(g.hit(dx: 100, dy: 0, presetCounts: counts, active: nil) == .inner(1))    // right
        #expect(g.hit(dx: 0, dy: 100, presetCounts: counts, active: nil) == .inner(2))    // down
        #expect(g.hit(dx: -100, dy: 0, presetCounts: counts, active: nil) == .inner(3))   // left
        #expect(g.hit(dx: -10, dy: -100, presetCounts: counts, active: nil) == .inner(0)) // just left of up
    }

    @Test func outerRingPicksPresetsAcrossTheFan() {
        let counts = [4, 4, 4, 4]
        // Fan of 4 × 34° centered on 12 o'clock: −68° … +68°.
        func at(_ degrees: Double) -> WheelGeometry.Hit {
            let a = degrees * .pi / 180
            return g.hit(dx: 180 * sin(a), dy: -180 * cos(a), presetCounts: counts, active: 0)
        }
        #expect(at(-50) == .outer(0, 0))
        #expect(at(-10) == .outer(0, 1))
        #expect(at(10) == .outer(0, 2))
        #expect(at(50) == .outer(0, 3))
        // Sticky: 60° is in slice 1's angle range, but slice 0's fan is still open.
        #expect(at(60) == .outer(0, 3))
        // Well past the fan → switch to the slice underneath.
        #expect(at(90) == .outer(1, 1) || at(90) == .outer(1, 2))
    }

    @Test func singlePresetSlicesHaveNoOuterRing() {
        #expect(g.hit(dx: 0, dy: -200, presetCounts: [1, 1, 1], active: 0) == .inner(0))
    }

    @Test func angleHelpers() {
        #expect(abs(WheelGeometry.difference(0.1, 2 * .pi - 0.1) - 0.2) < 1e-9)
        #expect(g.sliceIndex(at: 2 * .pi - 0.01, count: 6) == 0)
    }
}
