import Foundation
import MeleteKit
import PlaybackKit
import os

/// Owns offline copies of tracks.
///
/// Uses a **background** `URLSession`, which is the part that matters: a foreground
/// download dies the moment the app is suspended, and downloading an album is
/// exactly the thing someone starts and then locks their phone. The system keeps
/// these running and relaunches the app to tell us they finished.
///
/// Files land in Application Support rather than Caches — the system may evict
/// Caches under disk pressure, and silently losing music someone downloaded for a
/// flight is worse than running out of space with a clear message.
@MainActor
@Observable
final class DownloadStore: NSObject {
    static let shared = DownloadStore()

    enum State: Equatable {
        case absent
        case waiting
        case downloading(fraction: Double)
        case downloaded
        case failed(String)

        var isPresent: Bool { self == .downloaded }
        var isBusy: Bool {
            switch self {
            case .waiting, .downloading: true
            default: false
            }
        }
    }

    /// Keyed by Melete track id.
    private(set) var states: [String: State] = [:]

    /// Where each downloaded track actually lives, including its extension.
    /// Held in memory so resolving a local file is a dictionary lookup rather than
    /// a directory scan — the bridge asks once per track when building a queue.
    private(set) var files: [String: URL] = [:]

    private let log = Logger(subsystem: AppIdentity.bundle, category: "downloads")
    @ObservationIgnored private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: AppIdentity.named("downloads"))
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    /// Maps a live task back to the track it is fetching.
    @ObservationIgnored private var trackForTask: [Int: String] = [:]

    /// FLAC files replaced by a converted copy but not yet deleted, because a queue
    /// still named them. See `retire(_:)`.
    @ObservationIgnored private var retiredFiles: Set<URL> = []
    /// The launch check, for `launchChecked()`.
    @ObservationIgnored private var launchCheck: Task<Void, Never>?

    /// Tracks whose file was found unplayable and removed. See `checkFiles()`.
    private(set) var damaged: Set<String> = []
    private(set) var lastCheck: CheckReport?

    /// Set once a converted file failed the player's own check, so the phone does
    /// not spend the afternoon producing files it will then throw away.
    private(set) var conversionDistrusted = false
    /// The player's words for why, when it happened.
    private(set) var conversionProblem: String?
    /// Files the converter could not read, by title, with its reason.
    private(set) var conversionFailures: [String] = []
    /// Converted this session, and still waiting.
    private(set) var conversionsDone = 0
    private(set) var conversionsPending = 0

    /// How the downloads stand, format by format, for a settings screen.
    var formatSummary: String {
        var counts: [String: Int] = [:]
        for url in files.values { counts[url.pathExtension.lowercased(), default: 0] += 1 }
        return counts.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ")
    }

    private override init() {
        super.init()
        rebuildStateFromDisk()
        // Adopt anything the system was still running while we were terminated.
        Task { await adoptRunningTasks() }
    }

    // MARK: - Locations

    nonisolated private static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        // Downloads are re-fetchable from the server, so they must not go into
        // iCloud backups — that would balloon a backup with replaceable data.
        var resource = URLResourceValues()
        resource.isExcludedFromBackup = true
        var mutable = base
        try? mutable.setResourceValues(resource)
        return base
    }()

    /// One file per track, **with the container's extension**.
    ///
    /// The extension is not cosmetic: AVFoundation works out how to decode a local
    /// file from it, and a file saved without one cannot be opened at all. Saving
    /// extensionless made every download silently unplayable.
    nonisolated static func fileURL(for trackId: String, extension ext: String) -> URL {
        directory.appendingPathComponent(trackId, isDirectory: false)
            .appendingPathExtension(ext)
    }

    /// The local copy, if there is one. Main-actor because it reads the in-memory
    /// index; the bridge that calls it is main-actor too.
    static func localURLIfPresent(for trackId: String) -> URL? {
        shared.files[trackId]
    }

    /// Works out the container from what the server actually sent.
    ///
    /// Guessing from the request would be wrong — the link says nothing of what it
    /// serves.
    nonisolated static func fileExtension(for response: URLResponse?) -> String {
        if let suggested = response?.suggestedFilename {
            let ext = (suggested as NSString).pathExtension
            if !ext.isEmpty { return ext.lowercased() }
        }
        return switch response?.mimeType?.lowercased() {
        case "audio/flac", "audio/x-flac": "flac"
        case "audio/mpeg", "audio/mp3", "audio/x-mp3": "mp3"
        case "audio/mp4", "audio/m4a", "audio/x-m4a": "m4a"
        case "audio/aac", "audio/aacp", "audio/x-aac": "aac"
        case "audio/wav", "audio/x-wav", "audio/wave": "wav"
        case "audio/aiff", "audio/x-aiff": "aiff"
        case "audio/ogg", "audio/opus": "ogg"
        // m4a is the safest fallback: it is what the server transcodes to, and
        // AVFoundation opens it without complaint.
        default: "m4a"
        }
    }

    func state(for trackId: String) -> State {
        states[trackId] ?? .absent
    }

    // MARK: - Starting and stopping

    func download(_ items: [MusicItem], client: MeleteClient) {
        for item in items where item.type == .audio {
            download(item, client: client)
        }
    }

    func download(_ item: MusicItem, client: MeleteClient) {
        guard item.type == .audio else { return }
        guard state(for: item.id) == .absent || isFailed(item.id) else { return }

        // Always the file as it is for a download. A conversion would leave the file
        // kept forever worse than the source — and with a gap between tracks that no
        // later fix can remove.
        states[item.id] = .waiting
        Task {
            // The link is asked for now, not when queued: it lasts a day, and the
            // background session may start the transfer much later than this.
            guard let link = try? await client.streamLink(for: item.id, quality: .lossless, canPlay: StreamLinkLoader.canPlay) else {
                states[item.id] = .failed("Couldn't get this from your server.")
                return
            }
            let task = session.downloadTask(with: link.url)
            // Melete's link is a token that names no track, so the task carries
            // the id itself. The background session keeps this across a relaunch.
            task.taskDescription = item.id
            trackForTask[task.taskIdentifier] = item.id
            task.resume()
        }

        // Cover and lyrics ride along with the audio. They are fetched on a plain
        // session rather than the background one: both are small enough to finish
        // inside a foreground window, and a background transfer per cover would
        // queue behind the multi-megabyte audio it exists to decorate.
        Task { await OfflineAssets.shared.cache([item], client: client) }
    }

    func cancelDownload(_ trackId: String) {
        Task {
            let tasks = await session.allTasks
            for task in tasks where trackForTask[task.taskIdentifier] == trackId {
                task.cancel()
            }
            states[trackId] = .absent
        }
    }

    func remove(_ trackId: String) {
        if let url = files[trackId] { try? FileManager.default.removeItem(at: url) }
        files[trackId] = nil
        states[trackId] = .absent
        damaged.remove(trackId)
        SilenceIndex.shared.remove(trackId)
        OfflineAssets.shared.remove(trackId: trackId)
    }

    /// Files this phone keeps under another server's ids: Melete's are numbers, and
    /// anything else was downloaded from the previous server. See `LegacyDownloads`.
    var legacyIds: [String] {
        files.keys.filter { Int64($0) == nil }.sorted()
    }

    /// Moves a download from one id to another for the same recording, keeping its
    /// container. When the new id has a file already, that one stays and this goes.
    func adopt(_ oldId: String, as newId: String) {
        guard let url = files[oldId] else { return }
        let target = Self.fileURL(for: newId, extension: url.pathExtension)
        do {
            if files[newId] != nil || FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.removeItem(at: url)
            } else {
                try FileManager.default.moveItem(at: url, to: target)
                files[newId] = target
                states[newId] = .downloaded
            }
        } catch {
            log.error("Couldn't move a download to its new id: \(error.localizedDescription, privacy: .public)")
            return
        }
        files[oldId] = nil
        states[oldId] = .absent
        SilenceIndex.shared.remove(oldId)
        OfflineAssets.shared.remove(trackId: oldId)
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: Self.directory)
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        files = [:]
        states = states.mapValues { _ in .absent }
        OfflineAssets.shared.removeAll()
        SilenceIndex.shared.removeAll()
    }

    // MARK: - Accounting

    var downloadedCount: Int {
        states.values.filter(\.isPresent).count
    }

    /// Bytes on disk, summed from the files themselves rather than tracked as we go
    /// — the two drift apart the moment anything is deleted outside the app.
    func diskUsage() -> Int64 {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: Self.directory,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }
        return contents.reduce(Int64(0)) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return total + Int64(size)
        }
    }

    // MARK: - Recovery

    /// Disk is the source of truth on launch. An in-memory record would be a second
    /// truth that goes stale the moment a download finishes while we're terminated.
    private func rebuildStateFromDisk() {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: Self.directory,
            includingPropertiesForKeys: nil
        ) else { return }
        var recovered = 0
        var pendingFLAC: [(String, URL)] = []
        for url in contents {
            // A conversion the app was killed in the middle of. Its real file, if
            // any, is a sibling; this one is incomplete and wears the wrong name.
            if LosslessConverter.isScratch(url) || url.pathExtension == "converting" {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            let trackId = url.deletingPathExtension().lastPathComponent
            guard !url.pathExtension.isEmpty else {
                // Left by an earlier build that saved without an extension. Those
                // files cannot be opened by AVFoundation, so they are dead weight —
                // delete them rather than leave the track looking downloaded.
                try? FileManager.default.removeItem(at: url)
                log.notice("Removed an extensionless download that could never have played")
                continue
            }
            if url.pathExtension.lowercased() == "flac" {
                // A converted copy beside it wins; the FLAC is what it was made
                // from. Otherwise it is from before conversion existed, and gets
                // converted now — quietly, one at a time, while the app runs.
                let converted = Self.fileURL(for: trackId, extension: "m4a")
                if FileManager.default.fileExists(atPath: converted.path) {
                    try? FileManager.default.removeItem(at: url)
                    continue
                }
                pendingFLAC.append((trackId, url))
            }
            files[trackId] = url
            states[trackId] = .downloaded
            recovered += 1
        }
        log.info("Found \(recovered, privacy: .public) downloaded tracks on disk")
        // Every file is asked whether it will play before conversion is allowed to
        // touch anything, so a damaged file is found and disowned, not converted.
        let check = Task(priority: .utility) {
            let report = await checkFiles()
            log.info("Checked \(report.checked, privacy: .public) downloads, \(report.damaged, privacy: .public) damaged")
        }
        launchCheck = check
        Task(priority: .utility) {
            await check.value
            // Files still under the previous server's ids wait to be renamed
            // (`LegacyDownloads`) before anything is made from them under the old name.
            let current = { (trackId: String) in Int64(trackId) != nil }
            ConversionFailures.keep(only: Array(files.values))
            for (trackId, url) in pendingFLAC where files[trackId] == url && current(trackId) {
                convertIfFLAC(trackId, at: url)
            }
            // Files from before silence was measured, in the same queue behind the
            // conversions.
            for (trackId, url) in files.sorted(by: { $0.key < $1.key }) where current(trackId) {
                measureSilenceIfNeeded(trackId, at: url)
            }
        }
    }

    /// Returns once the launch check has asked every file whether it plays, so
    /// nothing moves a file it is reading.
    func launchChecked() async {
        await launchCheck?.value
    }

    private func adoptRunningTasks() async {
        for task in await session.allTasks {
            guard let trackId = task.taskDescription else { continue }
            trackForTask[task.taskIdentifier] = trackId
            if states[trackId] != .downloaded { states[trackId] = .waiting }
        }
    }

    private func isFailed(_ trackId: String) -> Bool {
        if case .failed = state(for: trackId) { return true }
        return false
    }

    /// `trackId` is the task's own, for a task that finished before this launch
    /// adopted it.
    fileprivate func finish(taskId: Int, trackId taskTrackId: String?, movedTo destination: URL?, error: (any Error)?) {
        guard let trackId = trackForTask.removeValue(forKey: taskId) ?? taskTrackId else { return }
        if let error {
            let cancelled = (error as? URLError)?.code == .cancelled
            states[trackId] = cancelled ? .absent : .failed(error.localizedDescription)
            return
        }
        guard let destination else {
            states[trackId] = .failed("The download didn't complete.")
            return
        }
        files[trackId] = destination
        states[trackId] = .downloaded
        damaged.remove(trackId)
        convertIfFLAC(trackId, at: destination)
        measureSilenceIfNeeded(trackId, at: destination)
    }

    // MARK: - Silence

    /// Finds where the sound starts and stops in a downloaded file, once per track.
    /// The measurement is the same for the FLAC and its converted copy.
    private func measureSilenceIfNeeded(_ trackId: String, at url: URL) {
        guard !SilenceIndex.shared.isMeasured(trackId) else { return }
        Task(priority: .utility) {
            let found = await LosslessConversionQueue.shared.measureSilence(in: url)
            // Removed while measuring: nothing to remember.
            guard files[trackId] != nil else { return }
            SilenceIndex.shared.record(found, for: trackId)
        }
    }

    // MARK: - Gapless

    /// FLAC downloads are rewritten as Apple Lossless once they land.
    ///
    /// Apple's FLAC decoder pads the last block of a file, which leaves a short
    /// silence between tracks mastered to run together; its ALAC decoder does not.
    /// The file is playable as FLAC from the moment it lands, so nothing waits on
    /// this — the row already says downloaded, and the next play uses whichever
    /// file is there. See ``LosslessConverter``.
    private func convertIfFLAC(_ trackId: String, at url: URL) {
        guard url.pathExtension.lowercased() == "flac", !conversionDistrusted else { return }
        // Refused before, and unchanged since: it stays FLAC, which plays.
        if let reason = ConversionFailures.reason(for: url) {
            conversionFailures.append("\(title(of: trackId)): \(reason)")
            return
        }
        let target = Self.fileURL(for: trackId, extension: "m4a")
        conversionsPending += 1
        Task(priority: .utility) {
            defer { conversionsPending -= 1 }
            // A queue of hundreds waits its turn on the converter; once one has
            // been refused there is no point in the rest taking theirs.
            guard !conversionDistrusted else { return }
            if let reason = await LosslessConversionQueue.shared.convert(flac: url, to: target) {
                // One file the converter cannot read is that file's problem, not
                // the pipeline's: it stays FLAC and the rest carry on. Named, so
                // the listener can say which one.
                ConversionFailures.record(url, reason: reason)
                conversionFailures.append("\(title(of: trackId)): \(reason)")
                return
            }
            // Adopted only once the player itself says it will open the result. A
            // conversion that reads back fine but will not play is worse than no
            // conversion: the FLAC it replaced was playable.
            let verdict = await Self.isPlayable(target)
            guard verdict.ok else {
                log.error("Converted file rejected by the player, keeping the FLAC: \(verdict.problem ?? "?", privacy: .public)")
                try? FileManager.default.removeItem(at: target)
                conversionDistrusted = true
                conversionProblem = verdict.problem
                return
            }
            // Removed while converting: the listener no longer wants either file.
            guard files[trackId] == url else {
                try? FileManager.default.removeItem(at: target)
                return
            }
            files[trackId] = target
            conversionsDone += 1
            retire(url)
        }
    }

    /// A downloaded track's title, for a screen to name it by.
    private func title(of trackId: String) -> String {
        DownloadIndex.shared.tracks.first { $0.id == trackId }?.name ?? trackId
    }

    /// Deletes a superseded file — unless something is still going to play it.
    ///
    /// A queue is built with each track's file URL baked in, and the player opens
    /// a queued file only when it gets near it. Deleting the FLAC the moment its
    /// ALAC copy landed pulled the floor out from under every queued track that
    /// named it: they failed one after another, which looked like the downloads
    /// had vanished. So a file still named by the queue waits, and is swept the
    /// next time a conversion finishes, a queue is loaded, or the app launches.
    private func retire(_ url: URL) {
        retiredFiles.insert(url)
        sweepRetired()
    }

    func sweepRetired() {
        guard !retiredFiles.isEmpty else { return }
        let inUse = Set(PlaybackEngine.shared.queue.entries.map(\.track.streamURL))
        for url in retiredFiles where !inUse.contains(url) {
            try? FileManager.default.removeItem(at: url)
            retiredFiles.remove(url)
        }
    }

    fileprivate func progress(taskId: Int, fraction: Double) {
        guard let trackId = trackForTask[taskId] else { return }
        states[trackId] = .downloading(fraction: fraction)
    }
}

// MARK: - URLSessionDownloadDelegate

extension DownloadStore: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // The temporary file is deleted the moment this method returns, so it has to
        // be moved here — synchronously, on this thread — rather than after a hop.
        let taskId = downloadTask.taskIdentifier
        var moved: URL?
        if let response = downloadTask.response as? HTTPURLResponse, (200..<300).contains(response.statusCode),
           let trackId = downloadTask.taskDescription {
            let ext = DownloadStore.fileExtension(for: response)
            let destination = DownloadStore.fileURL(for: trackId, extension: ext)
            try? FileManager.default.removeItem(at: destination)
            do {
                try FileManager.default.moveItem(at: location, to: destination)
                moved = destination
            } catch {
                moved = nil
            }
        }
        let result = moved
        let trackId = downloadTask.taskDescription
        Task { @MainActor in
            DownloadStore.shared.finish(taskId: taskId, trackId: trackId, movedTo: result, error: nil)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: (any Error)?
    ) {
        guard let error else { return }   // success is handled above
        let taskId = task.taskIdentifier
        let trackId = task.taskDescription
        Task { @MainActor in
            DownloadStore.shared.finish(taskId: taskId, trackId: trackId, movedTo: nil, error: error)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let taskId = downloadTask.taskIdentifier
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            DownloadStore.shared.progress(taskId: taskId, fraction: fraction)
        }
    }
}

// MARK: - Checking the files

import AVFoundation

extension DownloadStore {
    /// What a pass over the files on disk found.
    struct CheckReport: Equatable {
        var checked = 0
        var damaged = 0
        /// The player's own words for the first damaged file, for a screen to show.
        var firstProblem: String?
    }

    /// Whether the player will have this file — the same question `AVPlayer`
    /// asks, answered before anything is queued.
    nonisolated static func isPlayable(_ url: URL) async -> (ok: Bool, problem: String?) {
        let asset = AVURLAsset(url: url)
        do {
            let (playable, tracks) = try await asset.load(.isPlayable, .tracks)
            guard playable else { return (false, "not playable") }
            guard tracks.contains(where: { $0.mediaType == .audio }) else { return (false, "no audio track") }
            return (true, nil)
        } catch {
            let nsError = error as NSError
            return (false, "\(nsError.localizedDescription) [\(nsError.domain) \(nsError.code)]")
        }
    }

    /// Checks every downloaded file, one at a time, and disowns the ones the player
    /// cannot open — they are deleted and their tracks marked so the Downloads
    /// screen can offer to fetch them again.
    ///
    /// Exists because a file can be on disk, the right size, and still unplayable,
    /// and nothing else in the app can tell the difference between that and a
    /// good one until it is too late.
    @discardableResult
    func checkFiles() async -> CheckReport {
        var report = CheckReport()
        for (trackId, url) in files.sorted(by: { $0.key < $1.key }) {
            let verdict = await Self.isPlayable(url)
            report.checked += 1
            guard !verdict.ok else { continue }
            report.damaged += 1
            if report.firstProblem == nil { report.firstProblem = verdict.problem }
            log.error("Damaged download \(url.lastPathComponent, privacy: .public): \(verdict.problem ?? "?", privacy: .public)")
            try? FileManager.default.removeItem(at: url)
            files[trackId] = nil
            states[trackId] = .failed("This download can't be played. Download it again.")
            damaged.insert(trackId)
        }
        lastCheck = report
        return report
    }
}
