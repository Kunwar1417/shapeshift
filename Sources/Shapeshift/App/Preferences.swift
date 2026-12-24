import Foundation
import Observation
import ServiceManagement

/// User settings, stored in UserDefaults.
@Observable
final class Preferences {
    private let defaults = UserDefaults.standard

    var hotKey: HotKey.Combo {
        didSet { if let data = try? JSONEncoder().encode(hotKey) { defaults.set(data, forKey: "hotKey") } }
    }
    var stripMetadata: Bool {
        didSet { defaults.set(stripMetadata, forKey: "stripMetadata") }
    }
    var showNotifications: Bool {
        didSet { defaults.set(showNotifications, forKey: "showNotifications") }
    }
    var haptics: Bool {
        didSet { defaults.set(haptics, forKey: "haptics") }
    }

    /// Launch at login, via SMAppService (works only from the bundled .app).
    var launchAtLogin: Bool {
        get { _ = launchAtLoginToken; return SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Shapeshift: launch at login change failed: \(error)")
            }
            launchAtLoginToken &+= 1
        }
    }
    /// Bumped so SwiftUI re-reads `launchAtLogin`.
    private var launchAtLoginToken = 0

    init() {
        defaults.register(defaults: ["stripMetadata": false, "showNotifications": true, "haptics": true])
        hotKey = defaults.data(forKey: "hotKey").flatMap { try? JSONDecoder().decode(HotKey.Combo.self, from: $0) }
            ?? .default
        stripMetadata = defaults.bool(forKey: "stripMetadata")
        showNotifications = defaults.bool(forKey: "showNotifications")
        haptics = defaults.bool(forKey: "haptics")
    }
}
