import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Borderless, non-activating floating panel. It can take keyboard focus (Esc, arrows) without
/// activating the app, so Finder stays frontmost.
final class WheelPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Shows one `WheelModel` at the cursor and feeds it pointer and keyboard input.
final class WheelPresenter {
    private var panel: WheelPanel?
    private var monitors: [Any] = []
    private(set) var model: WheelModel?
    /// Wheel center in screen coordinates (y up).
    private var center: CGPoint = .zero
    private var mouseIsDown = false

    var isVisible: Bool { panel != nil }

    func show(_ model: WheelModel, at point: CGPoint = NSEvent.mouseLocation) {
        dismiss(animated: false)
        self.model = model

        let size = WheelView.canvas
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        // Keep the rings on screen; the wheel stays centered on the cursor whenever possible.
        let ring = model.options.isEmpty ? 160 : model.geometry.outerRadius + 60
        center = CGPoint(x: min(max(point.x, visible.minX + ring), visible.maxX - ring),
                         y: min(max(point.y, visible.minY + ring), visible.maxY - ring))

        let panel = WheelPanel(contentRect: CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.acceptsMouseMovedEvents = true
        // Transparent windows let clicks fall through by default; setting this explicitly catches them all.
        panel.ignoresMouseEvents = false
        panel.animationBehavior = .none

        let host = NSHostingView(rootView: WheelView(model: model))
        host.frame = CGRect(x: 0, y: 0, width: size, height: size)
        host.sizingOptions = []
        panel.contentView = host
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel

        // Near a screen edge the wheel can't center on the cursor. Move the cursor to the hub instead,
        // so it never starts on a slice (which would make a quick tap convert by accident).
        if !model.options.isEmpty, hypot(center.x - point.x, center.y - point.y) > 1,
           let mainHeight = NSScreen.screens.first?.frame.height {
            CGWarpMouseCursorPosition(CGPoint(x: center.x, y: mainHeight - center.y))
            CGAssociateMouseAndMouseCursorPosition(1)
        }

        model.loadThumbnail(scale: panel.backingScaleFactor)
        installMonitors()
    }

    func dismiss(animated: Bool = true) {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        mouseIsDown = false
        guard let panel else { return }
        self.panel = nil
        model = nil
        guard animated else { panel.orderOut(nil); return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }
        Task {
            try? await Task.sleep(for: .milliseconds(240))
            panel.orderOut(nil)
        }
    }

    // MARK: Input

    private func installMonitors() {
        let mouseMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        // Local: events aimed at our panel. Global: events aimed at other apps (when we aren't key).
        if let m = NSEvent.addLocalMonitorForEvents(matching: mouseMask, handler: { [weak self] e in
            self?.pointerMoved(); return e
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mouseMask, handler: { [weak self] _ in
            self?.pointerMoved()
        }) { monitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown], handler: { [weak self] e in
            self?.mouseButton(e); return nil
        }) { monitors.append(m) }
        // A click anywhere else dismisses.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            Diagnostics.log("click went to another app -> cancel (hit=\(String(describing: self?.model?.hit)))")
            self?.model?.onCancel()
        }) { monitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            self?.key(e) == true ? nil : e
        }) { monitors.append(m) }
    }

    private func pointerMoved() {
        guard let model else { return }
        let p = NSEvent.mouseLocation
        model.pointerMoved(dx: p.x - center.x, dy: center.y - p.y)
    }

    private func mouseButton(_ event: NSEvent) {
        guard let model else { return }
        Diagnostics.log("mouse \(event.type == .leftMouseDown ? "down" : event.type == .leftMouseUp ? "up" : "right") hit=\(model.hit) phase=\(model.phase)")
        switch event.type {
        case .leftMouseDown:
            mouseIsDown = true
            pointerMoved()
        case .leftMouseUp:
            // Press-drag-release and plain clicks both land here.
            guard mouseIsDown else { return }
            mouseIsDown = false
            pointerMoved()
            if case .message = model.phase { model.onCancel(); return }
            model.commit()
        case .rightMouseDown:
            model.onCancel()
        default:
            break
        }
    }

    /// Returns true when the key was handled.
    private func key(_ event: NSEvent) -> Bool {
        guard let model else { return false }
        switch Int(event.keyCode) {
        case kVK_Escape: model.onCancel()
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space: model.commit()
        case kVK_RightArrow: model.stepFormat(1)
        case kVK_LeftArrow: model.stepFormat(-1)
        case kVK_UpArrow: model.stepPreset(1)
        case kVK_DownArrow: model.stepPreset(-1)
        default:
            if let c = event.charactersIgnoringModifiers?.first, let digit = c.wholeNumberValue, digit >= 1 {
                model.selectFormat(digit - 1)
            } else {
                return false
            }
        }
        return true
    }
}
