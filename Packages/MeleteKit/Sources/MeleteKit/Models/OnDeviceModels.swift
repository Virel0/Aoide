import Foundation

/// What `/api/v1/ai/device` says this device may keep, so mixes from a mood and
/// Search by Description still answer without the server: the models' files,
/// each with the size and checksum it must have.
///
/// `Codable` in its own shape too, for the copy kept beside the files.
public struct OnDeviceModels: Codable, Equatable, Sendable {
    public struct File: Codable, Equatable, Hashable, Sendable {
        public let name: String
        public let bytes: Int64
        /// Lower-case hex.
        public let sha256: String

        public init(name: String, bytes: Int64, sha256: String) {
            self.name = name
            self.bytes = bytes
            self.sha256 = sha256
        }

        /// Whether the name can only be a file in the folder it's put in, and
        /// the rest is what it should be. The name comes from the server and
        /// becomes a path here, so it's never taken on trust.
        var isPlain: Bool {
            let letters = name.unicodeScalars.allSatisfy { scalar in
                switch scalar {
                case "a"..."z", "A"..."Z", "0"..."9", ".", "-", "_": true
                default: false
                }
            }
            let hex = sha256.unicodeScalars.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
            return letters && !name.isEmpty && !name.hasPrefix(".") && name.count <= 100
                && bytes > 0 && sha256.count == 64 && hex
        }
    }

    public struct Model: Codable, Equatable, Sendable {
        public let id: String
        public let licence: String
        public let attribution: String
        public let files: [File]

        public init(id: String, licence: String = "", attribution: String = "", files: [File]) {
            self.id = id
            self.licence = licence
            self.attribution = attribution
            self.files = files
        }
    }

    /// Changes whenever anything a device keeps does.
    public let version: String
    public let models: [Model]

    public init(version: String, models: [Model]) {
        self.version = version
        self.models = models
    }

    /// The models this app's library can run. A newer one is left alone until
    /// the app is updated: the server answers meanwhile.
    static let encoders = ["text-encoder-1"]
    static let heads = ["mix-rules-1"]

    /// The two models an answer takes; nil when the server offers none, or ones
    /// this app doesn't know, or lists a file that can't be one.
    public var pair: (encoder: Model, head: Model)? {
        guard let encoder = models.first(where: { Self.encoders.contains($0.id) }),
              let head = models.first(where: { Self.heads.contains($0.id) })
        else { return nil }
        let files = encoder.files + head.files
        guard !encoder.files.isEmpty, !head.files.isEmpty, files.allSatisfy(\.isPlain),
              Set(files.map(\.name)).count == files.count
        else { return nil }
        return (encoder, head)
    }

    /// Every file to keep, the small ones first; none without a ``pair``.
    public var files: [File] {
        guard let pair else { return [] }
        return (pair.encoder.files + pair.head.files).sorted { $0.bytes < $1.bytes }
    }

    /// What keeping them takes.
    public var totalBytes: Int64 { files.reduce(0) { $0 + $1.bytes } }

    /// The two models as `helicon_answerer_new` takes them.
    public var listing: String? {
        guard let pair else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try? encoder.encode(["encoder": pair.encoder, "head": pair.head])
        return data.flatMap { String(data: $0, encoding: .utf8) }
    }
}

extension MeleteClient {
    /// What this device may keep to answer music AI without the server. While an
    /// admin hasn't allowed it Melete answers 403, and before 0.16 404: both are
    /// ``MeleteError/meansAIOff``.
    public func onDeviceModels() async throws -> OnDeviceModels {
        try await get(OnDeviceModels.self, path: "api/v1/ai/device")
    }

    /// The request for one of ``onDeviceModels()``'s files, signed in, for a
    /// download that carries on in the background. Nil for a name that isn't one.
    public func onDeviceFileRequest(_ file: OnDeviceModels.File) -> URLRequest? {
        guard file.isPlain else { return nil }
        var request = request("GET", path: "api/v1/ai/device/files/\(file.name)")
        request.setValue(nil, forHTTPHeaderField: "Accept")
        return request
    }
}
