import AVFoundation
import Foundation

/// Rewrites a FLAC file as Apple Lossless, sample for sample.
///
/// Apple's FLAC decoder pads the last block of a file out to a whole block, which
/// leaves a short silence — measured at about 57ms — between two tracks that were
/// mastered to run together. Its ALAC decoder does not, because an `.m4a` carries
/// the exact frame count and the player trims to it. Both are lossless, so the
/// conversion changes nothing but the container: the same samples, gapless.
///
/// Done once, at download time, on the phone. Asking the server to transcode would
/// work too, but a downloaded file is kept forever and re-fetching every download
/// to fix a gap is a worse deal than a few seconds of CPU per track.
public enum LosslessConverter {
    public enum Failure: Error, Equatable, LocalizedError {
        case notFLAC
        case unreadable
        /// A step AVFoundation refused, with where in the file it got to and its
        /// own words. Its errors often say nothing ("The operation couldn't be
        /// completed"), so the step and the place are what tell one cause from another.
        case refused(step: String, at: Int64, of: Int64, reason: String)

        public var errorDescription: String? {
            switch self {
            case .notFLAC: "not FLAC"
            case .unreadable: "unreadable"
            case let .refused(step, at, of, reason): "\(step) at sample \(at) of \(of): \(reason)"
            }
        }
    }

    /// `body`, with a refusal said as which step and where.
    private static func step<T>(_ name: String, at: Int64, of: Int64, _ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch {
            let ns = error as NSError
            throw Failure.refused(step: name, at: at, of: of, reason: "\(ns.localizedDescription) [\(ns.domain) \(ns.code)]")
        }
    }

    /// Frames read and written per pass. Large enough that a track is a few dozen
    /// passes; small enough that memory stays a few megabytes.
    private static let framesPerPass: AVAudioFrameCount = 65_536

    /// Where the file is written before it earns the real name.
    ///
    /// The extension has to stay `.m4a`: `AVAudioFile` chooses the *container*
    /// from the extension it is asked to write, so a scratch file called
    /// `x.m4a.converting` is not an MPEG-4 file at all, whatever it is renamed to
    /// afterwards — the player then refuses it as "file format not recognized".
    /// That is exactly what happened; hence the marker sits before the extension.
    public static func scratchURL(for destination: URL) -> URL {
        destination.deletingPathExtension()
            .appendingPathExtension("converting")
            .appendingPathExtension(destination.pathExtension)
    }

    /// Whether a file is a conversion the app was interrupted in the middle of.
    public static func isScratch(_ url: URL) -> Bool {
        url.deletingPathExtension().pathExtension == "converting"
    }

    /// Converts `source` into an Apple Lossless `.m4a` at `destination`, replacing
    /// anything already there. Written to a scratch name first and moved into
    /// place whole, so a crash mid-write can never leave a half file wearing the
    /// real one's name. Synchronous and CPU-bound: call it off the main actor.
    public static func convertFLAC(at source: URL, to destination: URL) throws {
        let scratch = scratchURL(for: destination)
        do {
            try write(source, to: scratch)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: scratch, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: scratch)
            throw error
        }
    }

    private static func write(_ source: URL, to destination: URL) throws {
        let probe = try step("opening", at: 0, of: 0) { try AVAudioFile(forReading: source) }
        let description = probe.fileFormat.streamDescription.pointee
        guard description.mFormatID == kAudioFormatFLAC else { throw Failure.notFLAC }
        let depth = bitDepth(of: description)

        // Decoded at the file's own depth. Going through 32-bit integers and back
        // down cost one bit of the lowest place on the way — measured, not
        // theorised — which is not "lossless" by any definition worth the name.
        let pcm: AVAudioCommonFormat = depth == 16 ? .pcmFormatInt16 : .pcmFormatInt32
        let input = try step("opening to decode", at: 0, of: 0) {
            try AVAudioFile(forReading: source, commonFormat: pcm, interleaved: false)
        }
        let length = input.length

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatAppleLossless,
            AVSampleRateKey: input.fileFormat.sampleRate,
            AVNumberOfChannelsKey: Int(input.fileFormat.channelCount),
            // Told the source's real depth, or a 16-bit rip would be padded into a
            // 32-bit ALAC twice the size for no more information.
            AVEncoderBitDepthHintKey: depth,
        ]

        try? FileManager.default.removeItem(at: destination)
        let output = try step("creating the Apple Lossless file", at: 0, of: length) {
            try AVAudioFile(forWriting: destination, settings: settings, commonFormat: pcm, interleaved: false)
        }

        guard let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: framesPerPass) else {
            throw Failure.unreadable
        }

        while input.framePosition < length {
            let at = input.framePosition
            try step("reading", at: at, of: length) { try input.read(into: buffer, frameCount: framesPerPass) }
            guard buffer.frameLength > 0 else { break }
            try step("writing", at: at, of: length) { try output.write(from: buffer) }
        }
    }

    /// FLAC shares Apple Lossless's format flags, which carry the source bit depth.
    /// A file that says nothing is taken as CD audio.
    static func bitDepth(of description: AudioStreamBasicDescription) -> Int {
        // The depth is a small number in the low bits, not a bit mask: 1, 2, 3, 4.
        switch description.mFormatFlags & 0x7 {
        case AudioFormatFlags(kAppleLosslessFormatFlag_16BitSourceData): 16
        case AudioFormatFlags(kAppleLosslessFormatFlag_20BitSourceData): 20
        case AudioFormatFlags(kAppleLosslessFormatFlag_24BitSourceData): 24
        case AudioFormatFlags(kAppleLosslessFormatFlag_32BitSourceData): 32
        default: 16
        }
    }
}
