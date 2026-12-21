import Foundation

/// Downloaded FLAC files the converter refused, so a launch doesn't try one again.
///
/// Every launch converts the FLAC files still waiting, and a file the converter
/// can't read fails the same way each time: the work is wasted and the log fills
/// with it. Kept by file name and size, so a file fetched again (a different size,
/// or the same name after a remove) gets a fresh try. The reason is kept too, for
/// Settings to say.
enum ConversionFailures {
    static let key = "aoide.conversionFailed"

    /// Why `file` was refused before, or nil when it wasn't (or has changed since).
    static func reason(for file: URL) -> String? {
        guard let id = id(of: file) else { return nil }
        return stored[id]
    }

    static func record(_ file: URL, reason: String) {
        guard let id = id(of: file) else { return }
        var all = stored
        all[id] = reason
        UserDefaults.standard.set(all, forKey: key)
    }

    /// Forgets the files no longer downloaded.
    static func keep(only files: [URL]) {
        let present = Set(files.compactMap(id(of:)))
        let kept = stored.filter { present.contains($0.key) }
        if kept.count != stored.count { UserDefaults.standard.set(kept, forKey: key) }
    }

    private static var stored: [String: String] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    /// The file's name and size: what changes when it's fetched again.
    private static func id(of file: URL) -> String? {
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size]) as? NSNumber
        return size.map { "\(file.lastPathComponent):\($0.int64Value)" }
    }
}
