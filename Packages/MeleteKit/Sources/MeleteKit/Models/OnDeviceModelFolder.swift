#if canImport(CryptoKit)
import CryptoKit
import Foundation

/// The folder one signed-in person's model files are kept in.
///
/// Nothing is kept that isn't the file the server listed, by size and SHA-256;
/// the library that runs them checks each again before every load.
public struct OnDeviceModelFolder: Sendable {
    public enum Failure: Error, Equatable {
        /// The download isn't the file listed: cut short, or something else.
        case notTheFile(String)
    }

    /// How long models stay without being used.
    public static let unusedFor: TimeInterval = 90 * 24 * 60 * 60

    public let url: URL
    private var listingURL: URL { url.appending(path: "listing.json") }
    private var usedURL: URL { url.appending(path: "used") }

    /// The folder for `userId` under `root`. Each person signed in on a device
    /// has their own.
    public init(root: URL, userId: String) {
        let safe = userId.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        url = root.appending(path: "user-\(safe)", directoryHint: .isDirectory)
    }

    /// What the files here are for, as last kept with ``keep(_:)``.
    public var kept: OnDeviceModels? {
        guard let data = try? Data(contentsOf: listingURL) else { return nil }
        return try? JSONDecoder().decode(OnDeviceModels.self, from: data)
    }

    /// Makes `models` what this folder is for: files that aren't theirs go. The
    /// models kept before stay in use until every new file is here, so this is
    /// for after ``missing(of:)`` says none is.
    public func keep(_ models: OnDeviceModels) throws {
        try make()
        try JSONEncoder().encode(models).write(to: listingURL, options: .atomic)
        let wanted = Set(models.files.map(\.name) + [listingURL, usedURL].map(\.lastPathComponent))
        for name in try FileManager.default.contentsOfDirectory(atPath: url.path) where !wanted.contains(name) {
            try? FileManager.default.removeItem(at: url.appending(path: name))
        }
        if lastUsed == nil { noteUse() }
    }

    /// The files of `models` not here at their full size, small ones first.
    /// Quick: whether each is the right one is checked as it's added, and by
    /// the library before each load.
    public func missing(of models: OnDeviceModels) -> [OnDeviceModels.File] {
        models.files.filter { size(of: $0) != $0.bytes }
    }

    /// Moves a finished download into place, once it's shown to be `file`;
    /// anything else is deleted and refused.
    public func add(_ download: URL, as file: OnDeviceModels.File) throws {
        guard file.isPlain, Self.isFile(at: download, file) else {
            try? FileManager.default.removeItem(at: download)
            throw Failure.notTheFile(file.name)
        }
        try make()
        let place = url.appending(path: file.name)
        try? FileManager.default.removeItem(at: place)
        try FileManager.default.moveItem(at: download, to: place)
    }

    /// Deletes one file, for a library that says it's no longer the right one.
    public func remove(_ file: OnDeviceModels.File) {
        guard file.isPlain else { return }
        try? FileManager.default.removeItem(at: url.appending(path: file.name))
    }

    /// Deletes everything here.
    public func removeAll() {
        try? FileManager.default.removeItem(at: url)
    }

    /// What the folder takes.
    public var diskUsage: Int64 { (kept?.files ?? []).reduce(0) { $0 + (size(of: $1) ?? 0) } }

    public func noteUse(at now: Date = .now) {
        try? Data("\(now.timeIntervalSince1970)".utf8).write(to: usedURL, options: .atomic)
    }

    public var lastUsed: Date? {
        guard let text = try? String(contentsOf: usedURL, encoding: .utf8) else { return nil }
        return Double(text).map(Date.init(timeIntervalSince1970:))
    }

    /// Whether the models have gone unused long enough to be let go.
    public func hasLapsed(at now: Date = .now) -> Bool {
        lastUsed.map { now.timeIntervalSince($0) > Self.unusedFor } ?? false
    }

    /// Whether the file at `place` has `file`'s size and checksum, read a piece
    /// at a time so a 200 MB one is never held whole.
    static func isFile(at place: URL, _ file: OnDeviceModels.File) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: place) else { return false }
        defer { try? handle.close() }
        var hasher = SHA256()
        var read: Int64 = 0
        do {
            while let piece = try handle.read(upToCount: 1 << 20), !piece.isEmpty {
                read += Int64(piece.count)
                guard read <= file.bytes else { return false }
                hasher.update(data: piece)
            }
        } catch {
            return false
        }
        return read == file.bytes && hasher.finalize().map { String(format: "%02x", $0) }.joined() == file.sha256
    }

    private func size(of file: OnDeviceModels.File) -> Int64? {
        let path = url.appending(path: file.name).path
        return (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value
    }

    /// Makes the folder, out of backups: the server has the files already.
    private func make() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = url
        try folder.setResourceValues(values)
    }
}
#endif
