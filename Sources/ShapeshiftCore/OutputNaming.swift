import Foundation
import Synchronization

/// Picks output paths next to the original: "photo.png", "photo (Small).jpg",
/// and "photo 2.png" when the name is already taken. Never returns an existing path.
public enum OutputNaming {
    /// Paths handed out but maybe not written yet, so parallel conversions never collide.
    private static let reserved = Mutex<Set<String>>([])

    /// Forget reservations once a batch has finished writing.
    public static func releaseReservations(_ urls: [URL]) {
        reserved.withLock { set in urls.forEach { set.remove($0.standardizedFileURL.path) } }
    }

    public static func outputURL(
        for input: URL,
        extension ext: String,
        suffix: String?,
        in directory: URL? = nil,
        fileManager: FileManager = .default
    ) -> URL {
        let folder = directory ?? input.deletingLastPathComponent()
        var base = input.deletingPathExtension().lastPathComponent
        if let suffix { base += " (\(suffix))" }
        return unique(folder.appendingPathComponent(base).appendingPathExtension(ext), fileManager: fileManager)
    }

    /// A folder for multi-file output, e.g. "report (PNG pages)".
    public static func outputFolder(
        for input: URL,
        label: String,
        fileManager: FileManager = .default
    ) -> URL {
        let base = input.deletingPathExtension().lastPathComponent + " (\(label))"
        return unique(input.deletingLastPathComponent().appendingPathComponent(base, isDirectory: true),
                      fileManager: fileManager)
    }

    /// Appends " 2", " 3", … until the path is free, and reserves it.
    public static func unique(_ proposed: URL, fileManager: FileManager = .default) -> URL {
        reserved.withLock { taken in
            func isFree(_ url: URL) -> Bool {
                !fileManager.fileExists(atPath: url.path) && !taken.contains(url.standardizedFileURL.path)
            }
            var result = proposed
            if !isFree(proposed) {
                let folder = proposed.deletingLastPathComponent()
                let ext = proposed.pathExtension
                let stem = proposed.deletingPathExtension().lastPathComponent
                var n = 2
                repeat {
                    result = folder.appendingPathComponent("\(stem) \(n)")
                    if !ext.isEmpty { result.appendPathExtension(ext) }
                    n += 1
                } while !isFree(result)
            }
            taken.insert(result.standardizedFileURL.path)
            return result
        }
    }
}
