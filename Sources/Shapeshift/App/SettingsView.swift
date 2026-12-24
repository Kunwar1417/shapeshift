import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable var controller: AppController
    private var prefs: Preferences { controller.prefs }

    var body: some View {
        @Bindable var prefs = prefs
        Form {
            Section {
                LabeledContent("Open the wheel") {
                    ShortcutRecorder(combo: $prefs.hotKey)
                        .onChange(of: prefs.hotKey) { controller.applyHotKey() }
                }
                if !controller.hotKeyRegistered {
                    Label("Another app already uses this shortcut. Pick a different one.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }
            } header: {
                Text("Shortcut")
            } footer: {
                Text("Select files in Finder, then press the shortcut. Hold it and release over a slice, or tap it and click.")
            }

            Section("Conversion") {
                Toggle("Remove location and camera info (EXIF/GPS)", isOn: $prefs.stripMetadata)
                LabeledContent("Saved to") { Text("Next to the original").foregroundStyle(.secondary) }
            }

            Section("Feedback") {
                Toggle("Show a notification with Reveal and Undo", isOn: $prefs.showNotifications)
                Toggle("Trackpad haptics", isOn: $prefs.haptics)
            }

            Section {
                Toggle("Open at login", isOn: $prefs.launchAtLogin)
            } footer: {
                Label("Works completely offline. Your files never leave this Mac.", systemImage: "lock.fill")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Click, then press a key combination with at least one of ⌘ ⌥ ⌃.
struct ShortcutRecorder: View {
    @Binding var combo: HotKey.Combo
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Text(recording ? "Type shortcut…" : combo.display)
                .font(.system(.body, design: .rounded).weight(.medium))
                .frame(minWidth: 110)
        }
        .buttonStyle(.glass)
        .tint(recording ? .accentColor : nil)
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil } // Esc cancels
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !flags.intersection([.command, .option, .control]).isEmpty else { NSSound.beep(); return nil }
            combo = HotKey.Combo(keyCode: UInt32(event.keyCode), modifiers: HotKey.carbonModifiers(flags),
                                 keyName: HotKey.keyName(for: event))
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
