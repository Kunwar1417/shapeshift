import AppKit
import ShapeshiftCore
import Observation
import QuickLookThumbnailing

/// State of one wheel session: the selected files, the slices, what's under the pointer, and the phase.
@Observable
final class WheelModel {
    enum Phase: Equatable {
        case choosing
        case converting(progress: Double)
        case success(String)
        case failure(String)
        /// A short message with no wheel (e.g. "Select a file in Finder first").
        case message(symbol: String, title: String, detail: String)
    }

    let files: [URL]
    let options: [WheelOption]
    let geometry = WheelGeometry()
    /// Pixel size of a single selected image, for the live "1280 × 853" preview.
    private let sourcePixelSize: CGSize?

    var phase: Phase = .choosing
    private(set) var hit: WheelGeometry.Hit = .center
    /// The format whose preset fan is open. Stays set while the pointer sweeps the outer ring.
    private(set) var activeIndex: Int?
    var thumbnail: NSImage?
    /// Set once the pointer has really moved onto a slice, so a quick hotkey tap never converts.
    private(set) var hasMovedOut = false
    @ObservationIgnored private var firstPointer: (dx: Double, dy: Double)?

    var onCommit: (WheelOption, Preset) -> Void = { _, _ in }
    var onCancel: () -> Void = {}
    var onSelectionChange: () -> Void = {}

    init(files: [URL], options: [WheelOption]) {
        self.files = files
        self.options = options
        sourcePixelSize = files.count == 1 && FormatRegistry.current.sourceKind(for: files[0]) == .image
            ? ImageConverter.pixelSize(of: files[0]) : nil
    }

    static func message(symbol: String, title: String, detail: String) -> WheelModel {
        let model = WheelModel(files: [], options: [])
        model.phase = .message(symbol: symbol, title: title, detail: detail)
        return model
    }

    // MARK: Derived

    var activePresetIndex: Int? {
        if case .outer(_, let p) = hit { return p }
        return nil
    }

    /// What a release right now would do.
    var pending: (option: WheelOption, preset: Preset)? {
        switch hit {
        case .inner(let i): return (options[i], options[i].defaultPreset)
        case .outer(let i, let p): return (options[i], options[i].presets[p])
        default: return nil
        }
    }

    var title: String {
        files.count == 1 ? files[0].lastPathComponent : "\(files.count) files"
    }

    /// The live line under the wheel: "PNG · Small · 1280 × 853".
    var resultLine: String {
        guard let (option, preset) = pending else {
            return options.isEmpty ? "" : "Drag to a format · Esc to cancel"
        }
        var parts = [option.target == .combinedPDF ? "One PDF" : option.target.displayName]
        if option.presets.count > 1 { parts.append(preset.displayName) }
        if let source = sourcePixelSize, option.target.isRasterImage || option.target == .pdf {
            let size = ImageConverter.predictedSize(from: source, preset: preset)
            parts.append("\(Int(size.width)) × \(Int(size.height))")
        } else if option.presets.count > 1 {
            parts.append(preset.detail)
        }
        return parts.joined(separator: " · ")
    }

    var fileSizeLine: String {
        let bytes = files.reduce(Int64(0)) { sum, url in
            sum + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    // MARK: Input

    /// Pointer moved; `dx`, `dy` are offsets from the wheel center with y pointing down.
    func pointerMoved(dx: Double, dy: Double) {
        guard phase == .choosing, !options.isEmpty else { return }
        let new = geometry.hit(dx: dx, dy: dy, presetCounts: options.map(\.presets.count), active: activeIndex)
        let first = firstPointer ?? (dx, dy)
        firstPointer = first
        let travelled = hypot(dx - first.dx, dy - first.dy)
        if case .center = new {} else if travelled > 12 { hasMovedOut = true }
        setHit(new)
    }

    private func setHit(_ new: WheelGeometry.Hit) {
        guard new != hit else { return }
        let changed = new.formatIndex != hit.formatIndex || activePresetIndex != {
            if case .outer(_, let p) = new { return p } else { return nil }
        }()
        hit = new
        switch new {
        case .inner(let i), .outer(let i, _): activeIndex = i
        case .center: activeIndex = nil
        case .outside: break
        }
        if changed, new.formatIndex != nil { onSelectionChange() }
    }

    /// Click, mouse-up after a drag, or hotkey release.
    func commit() {
        guard phase == .choosing else { return }
        if let (option, preset) = pending { onCommit(option, preset) } else { onCancel() }
    }

    // MARK: Keyboard

    func selectFormat(_ index: Int) {
        guard options.indices.contains(index) else { return }
        hasMovedOut = true
        setHit(.inner(index))
    }

    func stepFormat(_ delta: Int) {
        guard !options.isEmpty else { return }
        let current = hit.formatIndex ?? (delta > 0 ? -1 : 0)
        selectFormat((current + delta + options.count) % options.count)
    }

    func stepPreset(_ delta: Int) {
        guard let i = hit.formatIndex ?? (options.isEmpty ? nil : 0) else { return }
        let presets = options[i].presets
        guard presets.count > 1 else { return }
        let current: Int
        if case .outer(_, let p) = hit { current = p }
        else { current = presets.firstIndex(of: options[i].defaultPreset) ?? 0 }
        hasMovedOut = true
        setHit(.outer(i, min(max(current + delta, 0), presets.count - 1)))
    }

    // MARK: Thumbnail

    func loadThumbnail(scale: CGFloat) {
        guard let file = files.first else { return }
        let request = QLThumbnailGenerator.Request(fileAt: file, size: CGSize(width: 96, height: 96), scale: scale,
                                                   representationTypes: .thumbnail)
        Task { [weak self] in
            let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            self?.thumbnail = rep?.nsImage ?? NSWorkspace.shared.icon(forFile: file.path)
        }
    }
}
