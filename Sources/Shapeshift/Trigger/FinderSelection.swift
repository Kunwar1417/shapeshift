import AppKit

/// Reads the files selected in Finder via Apple Events.
/// The first call shows macOS's one-time "allow Shapeshift to control Finder" prompt.
enum FinderSelection {
    enum Failure: Error {
        case notAuthorized
        case finderUnavailable(String)
    }

    private static let source = """
    tell application "Finder"
        set out to {}
        repeat with anItem in (get selection)
            set end of out to POSIX path of (anItem as alias)
        end repeat
        return out
    end tell
    """

    static func selectedFiles() -> Result<[URL], Failure> {
        guard let script = NSAppleScript(source: source) else { return .failure(.finderUnavailable("Script error")) }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int ?? 0
            // -1743: the user (or TCC) refused Automation access to Finder.
            if code == -1743 || code == -1744 { return .failure(.notAuthorized) }
            return .failure(.finderUnavailable(error[NSAppleScript.errorMessage] as? String ?? "Finder didn’t answer"))
        }
        var urls: [URL] = []
        let count = result.numberOfItems
        if count > 0 {
            for i in 1...count {
                if let path = result.atIndex(i)?.stringValue { urls.append(URL(fileURLWithPath: path)) }
            }
        }
        // Folders aren't convertible; keep files only.
        return .success(urls.filter { !$0.hasDirectoryPath })
    }

    static func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
}
