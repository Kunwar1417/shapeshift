import AppKit
import ShapeshiftCore
import Observation

/// Wires the flow: hotkey → Finder selection → wheel → conversion → feedback.
@Observable
final class AppController {
    let prefs = Preferences()
    let history = History()
    @ObservationIgnored private let hotKey = HotKey()
    @ObservationIgnored private let presenter = WheelPresenter()
    @ObservationIgnored private let notifications = Notifications()
    @ObservationIgnored private var hotKeyHeld = false
    @ObservationIgnored private var hotKeyPressedAt = Date.distantPast
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    private(set) var hotKeyRegistered = true

    func start() {
        notifications.setUp()
        notifications.onReveal = { [weak self] in self?.history.reveal($0) }
        notifications.onUndo = { [weak self] in self?.history.undo($0) }

        hotKey.onPress = { [weak self] in self?.hotKeyPressed() }
        hotKey.onRelease = { [weak self] in self?.hotKeyReleased() }
        applyHotKey()

        // Debug/demo: `Shapeshift --demo file1 file2 …` opens the wheel at screen center.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--demo") {
            let files = args[(i + 1)...].map { URL(fileURLWithPath: $0) }
            let screen = NSScreen.main?.frame ?? .zero
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                self.open(files: files, at: CGPoint(x: screen.midX, y: screen.midY))
                // CW_DEMO_POINT="dx,dy" simulates the pointer, for screenshots.
                let point = ProcessInfo.processInfo.environment["CW_DEMO_POINT"]?
                    .split(separator: ",").compactMap { Double($0) } ?? []
                if point.count == 2 { self.presenter.model?.pointerMoved(dx: point[0], dy: point[1]) }
                // CW_DEMO_COMMIT=seconds: release on the simulated point after a delay.
                if let delay = ProcessInfo.processInfo.environment["CW_DEMO_COMMIT"].flatMap(Double.init) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.presenter.model?.commit() }
                }
            }
        }
    }

    func applyHotKey() {
        hotKeyRegistered = hotKey.register(prefs.hotKey)
    }

    // MARK: Trigger

    private func hotKeyPressed() {
        Diagnostics.log("hotkey down (wheel visible: \(presenter.isVisible))")
        hotKeyHeld = true
        hotKeyPressedAt = .now
        if presenter.isVisible {
            // Pressing again while open closes it, unless a conversion is running.
            if presenter.model?.phase == .choosing { close() }
            return
        }
        openFromFinder()
    }

    /// Hold-and-release: if the hotkey was *held* while the pointer moved onto a slice, convert.
    /// A quick tap never converts; the wheel just stays open for clicking.
    private func hotKeyReleased() {
        guard hotKeyHeld else { return }
        hotKeyHeld = false
        let heldLongEnough = Date.now.timeIntervalSince(hotKeyPressedAt) > 0.25
        guard heldLongEnough, let model = presenter.model, model.phase == .choosing,
              model.hasMovedOut, model.pending != nil else {
            Diagnostics.log("hotkey up, no commit")
            return
        }
        Diagnostics.log("hotkey up -> commit")
        model.commit()
    }

    func openFromFinder() {
        Diagnostics.log("open: frontmost=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")")
        // Only act on Finder's selection when Finder is in front; otherwise it may be a stale selection
        // from a window the user isn't looking at.
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else {
            showMessage(symbol: "cursorarrow.click.2", title: "Select a file in Finder",
                        detail: "Click a file in Finder (or on the Desktop), then press \(prefs.hotKey.display).")
            return
        }
        let selection = FinderSelection.selectedFiles()
        Diagnostics.log("finder selection: \(selection)")
        switch selection {
        case .success(let files) where files.isEmpty:
            showMessage(symbol: "cursorarrow.click.2", title: "Select a file first",
                        detail: "Pick one or more files in Finder, then press \(prefs.hotKey.display).")
        case .success(let files):
            open(files: files)
        case .failure(.notAuthorized):
            showMessage(symbol: "lock.shield", title: "Allow access to Finder",
                        detail: "Turn on Finder for Shapeshift in System Settings › Privacy & Security › Automation.")
            FinderSelection.openAutomationSettings()
        case .failure(.finderUnavailable(let reason)):
            showMessage(symbol: "exclamationmark.triangle", title: "Finder didn’t respond", detail: reason)
        }
    }

    func open(files: [URL], at point: CGPoint = NSEvent.mouseLocation) {
        let options = FormatRegistry.current.options(for: files)
        guard !options.isEmpty else {
            let exts = Set(files.map { $0.pathExtension.uppercased() }).sorted().joined(separator: ", ")
            showMessage(symbol: "questionmark.square.dashed", title: "Can’t convert \(exts.isEmpty ? "these files" : exts)",
                        detail: files.count > 1 ? "Select files of a supported kind: images, PDFs or documents."
                                                : "Shapeshift handles images, PDFs and documents.")
            return
        }
        let model = WheelModel(files: files, options: options)
        model.onCommit = { [weak self, weak model] option, preset in
            guard let self, let model else { return }
            self.convert(model, option: option, preset: preset)
        }
        model.onCancel = { [weak self, weak model] in
            Diagnostics.log("cancel (phase=\(String(describing: model?.phase)))")
            guard model?.phase == .choosing else { return }
            self?.close()
        }
        model.onSelectionChange = { [weak self] in
            guard self?.prefs.haptics == true else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        dismissTask?.cancel()
        presenter.show(model, at: point)
    }

    private func showMessage(symbol: String, title: String, detail: String) {
        let model = WheelModel.message(symbol: symbol, title: title, detail: detail)
        model.onCancel = { [weak self] in self?.close() }
        dismissTask?.cancel()
        presenter.show(model)
        scheduleDismiss(after: 2.4)
    }

    func close() {
        dismissTask?.cancel()
        presenter.dismiss()
    }

    private func scheduleDismiss(after seconds: Double) {
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.presenter.dismiss()
        }
    }

    // MARK: Convert

    private func convert(_ model: WheelModel, option: WheelOption, preset: Preset) {
        Diagnostics.log("convert \(model.files.map(\.lastPathComponent)) -> \(option.target) \(preset)")
        model.phase = .converting(progress: 0)
        let request = ConversionRequest(inputs: model.files, target: option.target, preset: preset,
                                        options: ConversionOptions(stripMetadata: prefs.stripMetadata))
        var summary = "\(model.title) → \(option.target.displayName)"
        if option.presets.count > 1 { summary += " · \(preset.displayName)" }

        Task {
            let report = await ConversionEngine.run(request) { fraction in
                Task { @MainActor in
                    if case .converting = model.phase { model.phase = .converting(progress: fraction) }
                }
            }
            finish(model, report: report, summary: summary)
        }
    }

    private func finish(_ model: WheelModel, report: ConversionReport, summary: String) {
        Diagnostics.log("done outputs=\(report.outputs.map(\.path)) failures=\(report.failures.map(\.message)) skipped=\(report.skipped.count)")
        let made = report.outputs.count
        if made > 0 {
            let entry = history.add(summary: summary, outputs: report.outputs)
            let failed = report.failures.count
            let text = failed == 0
                ? (made == 1 ? "Saved \(report.outputs[0].lastPathComponent)" : "Converted \(made) files")
                : "\(made) converted, \(failed) failed"
            model.phase = failed == 0 ? .success(text) : .failure(text)
            if prefs.showNotifications {
                notifications.post(title: failed == 0 ? "Converted" : "Converted with errors",
                                   body: failed == 0 ? summary : "\(summary)\n\(report.failures[0].message)",
                                   entry: entry.id)
            }
            if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
            scheduleDismiss(after: failed == 0 ? 1.1 : 2.6)
        } else if let failure = report.failures.first {
            model.phase = .failure(failure.message)
            scheduleDismiss(after: 2.8)
        } else {
            model.phase = .success("Already \(summary.components(separatedBy: "→ ").last ?? "converted")")
            scheduleDismiss(after: 1.4)
        }
    }
}
