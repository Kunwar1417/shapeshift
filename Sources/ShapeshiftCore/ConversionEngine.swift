import Foundation

public struct ConversionRequest: Sendable {
    public var inputs: [URL]
    public var target: TargetFormat
    public var preset: Preset
    public var options: ConversionOptions

    public init(inputs: [URL], target: TargetFormat, preset: Preset, options: ConversionOptions = .init()) {
        self.inputs = inputs
        self.target = target
        self.preset = preset
        self.options = options
    }
}

public struct ConversionReport: Sendable {
    public struct Failure: Sendable {
        public let input: URL
        public let message: String
    }

    /// Top-level items created (files, or a folder for multi-page output). Used for Reveal and Undo.
    public var outputs: [URL] = []
    public var failures: [Failure] = []
    /// Inputs already in the target format with nothing to change.
    public var skipped: [URL] = []

    public var succeeded: Bool { failures.isEmpty && !outputs.isEmpty }
}

/// Runs a request: dispatches each file to the right converter, several at a time.
public enum ConversionEngine {
    public static func run(
        _ request: ConversionRequest,
        registry: FormatRegistry = .current,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async -> ConversionReport {
        var report = ConversionReport()
        defer { OutputNaming.releaseReservations(report.outputs) }

        // Merge is one job over every input.
        if request.target == .combinedPDF {
            do {
                report.outputs = try PDFConverter.imagesToPDF(request.inputs, preset: request.preset, combine: true)
            } catch {
                report.failures.append(.init(input: request.inputs.first ?? URL(fileURLWithPath: "/"),
                                             message: error.localizedDescription))
            }
            progress(1)
            return report
        }

        let jobs = request.inputs.filter { input in
            let isNoOp = registry.ownTarget(for: input) == request.target && request.preset == .original
            if isNoOp { report.skipped.append(input) }
            return !isNoOp
        }
        guard !jobs.isEmpty else { return report }

        let maxParallel = max(2, min(6, ProcessInfo.processInfo.activeProcessorCount / 2))
        var done = 0
        await withTaskGroup(of: (URL, Result<[URL], any Error>).self) { group in
            var next = 0
            func enqueue() {
                guard next < jobs.count else { return }
                let input = jobs[next]
                next += 1
                group.addTask {
                    do { return (input, .success(try await convert(input, request: request, registry: registry))) }
                    catch { return (input, .failure(error)) }
                }
            }
            for _ in 0..<min(maxParallel, jobs.count) { enqueue() }
            for await (input, result) in group {
                switch result {
                case .success(let urls): report.outputs += urls
                case .failure(let error): report.failures.append(.init(input: input, message: error.localizedDescription))
                }
                done += 1
                progress(Double(done) / Double(jobs.count))
                enqueue()
            }
        }
        return report
    }

    static func convert(_ input: URL, request: ConversionRequest, registry: FormatRegistry) async throws -> [URL] {
        let target = request.target, preset = request.preset
        switch registry.sourceKind(for: input) {
        case .image:
            if target.isRasterImage {
                return [try ImageConverter.convert(input, to: target, preset: preset, options: request.options)]
            }
            if target == .pdf { return try PDFConverter.imagesToPDF([input], preset: preset, combine: false) }
        case .pdf:
            switch target {
            case .png, .jpeg: return try PDFConverter.renderPages(of: input, to: target, preset: preset)
            case .txt, .rtf: return [try PDFConverter.extractText(from: input, to: target)]
            case .compressedPDF: return [try PDFConverter.compress(input, preset: preset)]
            default: break
            }
        case .document, .markdown:
            return [try await DocumentConverter.convert(input, to: target)]
        case nil:
            throw ConversionError.unreadable(input)
        }
        throw ConversionError.unsupported("\(input.pathExtension.uppercased()) → \(target.displayName)")
    }
}
