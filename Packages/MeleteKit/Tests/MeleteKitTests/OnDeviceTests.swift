import CryptoKit
import Foundation
import Testing
@testable import MeleteKit

private func file(_ name: String, _ contents: String) -> OnDeviceModels.File {
    let data = Data(contents.utf8)
    let sum = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    return OnDeviceModels.File(name: name, bytes: Int64(data.count), sha256: sum)
}

private func models(_ version: String = "v1", weights: String = "encoder weights") -> OnDeviceModels {
    OnDeviceModels(version: version, models: [
        .init(id: "text-encoder-1", files: [file("text-encoder-1.bpk", weights), file("text-encoder-1-tokenizer.json", "{}")]),
        .init(id: "mix-rules-1", files: [file("mix-rules-1.bpk", "head")]),
    ])
}

@Suite("What a device may keep")
struct OnDeviceModelsTests {
    @Test("the server's listing is read, and asked for signed in")
    func listing() async throws {
        let sum = String(repeating: "a", count: 64)
        let entry = { (name: String) -> [String: Any] in
            ["name": name, "bytes": 5, "sha256": sum, "url": "/api/v1/ai/device/files/\(name)"]
        }
        let answer = Fixture.json([
            "on": true, "version": "abcd", "helicon": "0.1.0", "packs": [], "keep_days": 30,
            "features": [["feature": "mixes", "models": ["text-encoder-1", "mix-rules-1"], "packs": []]],
            "models": [
                ["id": "text-encoder-1", "licence": "Apache-2.0", "attribution": "IBM", "files": [entry("e.bpk")]],
                ["id": "mix-rules-1", "licence": "Apache-2.0", "attribution": "", "files": [entry("h.bpk")]],
            ],
        ])
        let client = StubServer.client(host: "device-listing.test") { _, _ in (200, answer) }
        let models = try await client.onDeviceModels()
        #expect(models.version == "abcd")
        #expect(models.files.map(\.name).sorted() == ["e.bpk", "h.bpk"])
        #expect(models.totalBytes == 10)
        let request = try #require(client.onDeviceFileRequest(models.files[0]))
        #expect(request.url?.path().hasPrefix("/api/v1/ai/device/files/") == true)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer mlt_tok")
        let json = try #require(models.listing)
        #expect(json.contains(#""encoder":{"#) && json.contains(#""head":{"#) && json.contains(sum))
    }

    @Test("not allowed, or a Melete from before it, is AI off", arguments: [403, 404])
    func off(status: Int) async {
        let client = StubServer.client(host: "device-off-\(status).test") { _, _ in (status, Data()) }
        await #expect { try await client.onDeviceModels() } throws: { ($0 as? MeleteError)?.meansAIOff == true }
    }

    @Test("a name that could leave the folder keeps the whole listing out", arguments: [
        "../token", "a/b.bpk", "/etc/passwd", ".hidden", "", "a\\b", "a b", "%2e%2e",
    ])
    func names(name: String) {
        let bad = OnDeviceModels.File(name: name, bytes: 5, sha256: String(repeating: "a", count: 64))
        let listed = OnDeviceModels(version: "1", models: [
            .init(id: "text-encoder-1", files: [bad]), .init(id: "mix-rules-1", files: [file("h.bpk", "h")]),
        ])
        #expect(listed.pair == nil && listed.files.isEmpty && listed.listing == nil)
        let client = StubServer.client(host: "device-names.test") { _, _ in (200, Data()) }
        #expect(client.onDeviceFileRequest(bad) == nil)
    }

    @Test("a model this app doesn't know, or half a pair, is nothing to keep")
    func unknown() {
        let head = models().models[1]
        #expect(OnDeviceModels(version: "1", models: [.init(id: "text-encoder-2", files: [file("a", "a")]), head]).files.isEmpty)
        #expect(OnDeviceModels(version: "1", models: [head]).files.isEmpty)
        #expect(OnDeviceModels(version: "1", models: []).listing == nil)
    }
}

@Suite("Keeping the models")
struct OnDeviceModelFolderTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "on-device-\(UUID().uuidString)")

    private func download(_ contents: String) throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let place = root.appending(path: UUID().uuidString)
        try Data(contents.utf8).write(to: place)
        return place
    }

    private func fill(_ folder: OnDeviceModelFolder, _ models: OnDeviceModels, weights: String = "encoder weights") throws {
        let contents = ["text-encoder-1.bpk": weights, "text-encoder-1-tokenizer.json": "{}", "mix-rules-1.bpk": "head"]
        for file in folder.missing(of: models) { try folder.add(download(#require(contents[file.name])), as: file) }
    }

    @Test("files are fetched small ones first, and kept once they're all here")
    func keeps() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = OnDeviceModelFolder(root: root, userId: "7")
        #expect(folder.kept == nil && folder.lastUsed == nil && !folder.hasLapsed())
        #expect(folder.missing(of: models()).map(\.name).last == "text-encoder-1.bpk")
        try fill(folder, models())
        #expect(folder.missing(of: models()).isEmpty)
        try folder.keep(models())
        #expect(folder.kept == models())
        #expect(folder.diskUsage == models().totalBytes)
        #expect(try folder.url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test("a download that isn't the file is deleted and refused", arguments: ["encoder weightS", "encoder", "encoder weights and more"])
    func refuses(contents: String) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = OnDeviceModelFolder(root: root, userId: "7")
        let wanted = file("text-encoder-1.bpk", "encoder weights")
        let place = try download(contents)
        #expect(throws: OnDeviceModelFolder.Failure.notTheFile("text-encoder-1.bpk")) { try folder.add(place, as: wanted) }
        #expect(!FileManager.default.fileExists(atPath: place.path))
        #expect(folder.missing(of: models()).contains(wanted))
    }

    @Test("newer models replace the old ones only once they're complete")
    func updates() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = OnDeviceModelFolder(root: root, userId: "7")
        try fill(folder, models())
        try folder.keep(models())
        let stray = folder.url.appending(path: "text-encoder-0.bpk")
        try Data("old".utf8).write(to: stray)
        let newer = models("v2", weights: "better encoder weights")
        #expect(folder.missing(of: newer).map(\.name) == ["text-encoder-1.bpk"])
        #expect(folder.kept?.version == "v1", "still the ones in use")
        try fill(folder, newer, weights: "better encoder weights")
        try folder.keep(newer)
        #expect(folder.kept?.version == "v2")
        #expect(!FileManager.default.fileExists(atPath: stray.path))
    }

    @Test("models unused for 90 days lapse, and each person's are their own")
    func lapses() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let mine = OnDeviceModelFolder(root: root, userId: "7"), theirs = OnDeviceModelFolder(root: root, userId: "8")
        try fill(mine, models()); try mine.keep(models())
        try fill(theirs, models()); try theirs.keep(models())
        let day: TimeInterval = 86_400
        mine.noteUse(at: Date(timeIntervalSince1970: 0))
        #expect(!mine.hasLapsed(at: Date(timeIntervalSince1970: 89 * day)))
        #expect(mine.hasLapsed(at: Date(timeIntervalSince1970: 91 * day)))
        mine.removeAll()
        #expect(mine.kept == nil && theirs.kept != nil)
        #expect(OnDeviceModelFolder(root: root, userId: "../8").url.deletingLastPathComponent().path == root.path)
    }
}

@Suite("Answers made on the device")
struct OnDeviceAnswerTests {
    @Test("a mix and a search are asked as the library takes them")
    func asks() throws {
        #expect(OnDeviceAnswer.mixRequest("calm", genres: ["Jazz"]).contains(#""mix":{"#))
        let search = OnDeviceAnswer.searchRequest("90s rock", genres: ["Rock"], artists: ["A"], thisYear: 2026)
        let read = try #require(JSONSerialization.jsonObject(with: Data(search.utf8)) as? [String: [String: Any]])
        #expect(read["music_search"]?["this_year"] as? Int == 2026)
        #expect(read["music_search"]?["phrase"] as? String == "90s rock")
    }

    @Test("its answers read as the server's do")
    func reads() throws {
        let mix = try OnDeviceAnswer.mix(from: """
            {"ok":{"names":[],"rejected":[],"rules":{"limit":40,"match":"all","rules":[
            {"field":"genre","op":"is","value":"Jazz"},{"field":"last_played","op":"notInTheLast","value":"-6m"}]}}}
            """)
        #expect(mix.rules?.rules.map(\.field) == ["genre", "last_played"])
        let filters = try OnDeviceAnswer.filters(from: """
            {"ok":{"from_year":2010,"genres":["Jazz"],"liked_only":true,"ordering":"by_name","search_term":null,"to_year":null}}
            """)
        #expect(filters.genres == ["Jazz"] && filters.fromYear == 2010 && filters.likedOnly)
        try OnDeviceAnswer.succeeded(#"{"ok":null}"#)
    }

    @Test("a refusal keeps its kind and words")
    func refusals() {
        let answer = #"{"error":{"kind":"file","message":"the model file x is Missing","file":"x","state":"missing"}}"#
        let expected = OnDeviceAnswer.Failure(kind: "file", message: "the model file x is Missing")
        #expect(throws: expected) { try OnDeviceAnswer.mix(from: answer) }
        #expect(throws: expected) { try OnDeviceAnswer.succeeded(answer) }
        #expect(expected.needsFilesAgain)
        #expect(throws: (any Error).self) { try OnDeviceAnswer.mix(from: "") }
    }

    @Test("a query runs over the downloads when the server can't be reached")
    func downloads() {
        let song = { (id: String, name: String, year: Int?, genres: [String], liked: Bool) in
            MusicItem(id: id, name: name, type: .audio, album: "Café Nights", albumArtist: "The Quiet Hours",
                      genres: genres, year: year, liked: liked)
        }
        let items = [
            song("1", "Zebra", 1994, ["Rock"], false), song("2", "Alder", 1999, ["indie rock", "Pop"], true),
            song("3", "Moss", nil, ["Jazz"], true), MusicItem(id: "4", name: "Rock", type: .musicAlbum, genres: ["Rock"]),
        ]
        #expect(MusicQuery(genres: ["rock", "Indie Rock"]).songs(in: items).map(\.id) == ["2", "1"])
        #expect(MusicQuery(years: Array(1990...1995)).songs(in: items).map(\.id) == ["1"])
        #expect(MusicQuery(favoritesOnly: true).songs(in: items).map(\.id) == ["2", "3"])
        #expect(MusicQuery(searchTerm: "cafe", sort: .releaseDate).songs(in: items).map(\.id) == ["2", "1", "3"])
        #expect(MusicQuery(searchTerm: "quiet hours", limit: 1).songs(in: items).count == 1)
        #expect(MusicQuery(genres: ["Folk"]).songs(in: items).isEmpty)
    }
}
