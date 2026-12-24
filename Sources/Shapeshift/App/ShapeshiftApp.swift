import AppKit
import SwiftUI

@main
struct ShapeshiftApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(controller: delegate.controller)
        } label: {
            Image(nsImage: MenuBarIcon.image)
        }
        Settings {
            SettingsView(controller: delegate.controller)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = AppController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // menu-bar only, even under `swift run`
        controller.start()
    }
}

struct MenuContent: View {
    let controller: AppController
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Convert Finder Selection") { controller.openFromFinder() }
        Text("Shortcut: \(controller.prefs.hotKey.display)")

        if !controller.hotKeyRegistered {
            Text("⚠︎ Shortcut is taken by another app")
        }

        Divider()

        Menu("Recent") {
            if controller.history.entries.isEmpty {
                Text("Nothing yet")
            }
            ForEach(controller.history.entries) { entry in
                Button {
                    controller.history.reveal(entry.id)
                } label: {
                    Text(entry.undone ? "\(entry.summary) (undone)" : entry.summary)
                }
                .disabled(entry.undone || entry.existingOutputs.isEmpty)
            }
        }
        Button("Undo Last Conversion") {
            if let entry = controller.history.lastUndoable { controller.history.undo(entry.id) }
        }
        .disabled(controller.history.lastUndoable == nil)

        Divider()

        Button("Settings…") {
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")
        Button("Quit Shapeshift") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
