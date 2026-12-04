import Foundation

/// Something a listener was *in*: an album, a playlist, a station — the things a
/// session starts from — or a song picked out of an album, which is what was
/// chosen when it wasn't the whole album.
///
/// Kept so Home can open on the last few of them and resume any in one tap. The
/// brief this follows is blunt about it: most sessions should start in one tap,
/// and that beats a beautiful empty state. Local to the device on purpose — what
/// the desk was in is not what the phone was in, and the queue handover already
/// covers "carry on from the other one".
public struct RecentContext: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case album
        case localPlaylist
        case station
        /// One song chosen from an album's list; resumed from that song on.
        case song
    }

    public var kind: Kind
    /// The album, playlist or seed item id, in whichever store the kind names.
    public var id: String
    public var name: String
    public var subtitle: String?
    /// An item whose cover stands for this context, if any.
    public var artworkItemId: String?
    public var lastOpened: Millis
    /// A song's album, which it is resumed in. Nil for every other kind.
    public var albumId: String?

    public init(
        kind: Kind, id: String, name: String, subtitle: String? = nil, artworkItemId: String? = nil,
        albumId: String? = nil, lastOpened: Millis
    ) {
        self.kind = kind
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.artworkItemId = artworkItemId
        self.albumId = albumId
        self.lastOpened = lastOpened
    }

    /// One entry per thing, whatever its name is today.
    public var key: String { "\(kind.rawValue):\(id)" }

    /// The album this stands for, an album's own id or a song's album: one album
    /// is one tile, whether it was last played whole or from one of its songs.
    var album: String? {
        switch kind {
        case .album: id
        case .song: albumId
        case .localPlaylist, .station: nil
        }
    }
}

/// The recent contexts, newest first, one per thing, bounded.
public struct RecentContextList: Codable, Equatable, Sendable {
    /// More than a Home screen will ever show; enough that a busy week of
    /// listening does not push the album from Monday out before the weekend.
    public static let capacity = 24

    public private(set) var contexts: [RecentContext] = []

    public init(contexts: [RecentContext] = []) {
        self.contexts = contexts
    }

    private enum CodingKeys: String, CodingKey { case contexts }

    /// Skips an entry of a kind this build doesn't know, such as one a retired kind
    /// left behind, rather than losing the whole list over it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        contexts = try container.decode([SavedContext].self, forKey: .contexts).compactMap(\.context)
    }

    /// Records a visit. The same thing opened again moves to the front and takes
    /// the new name and artwork; nothing is ever listed twice. An album played
    /// whole replaces a song of it played before, and the other way round.
    public mutating func remember(_ context: RecentContext) {
        contexts.removeAll { $0.key == context.key || (context.album != nil && $0.album == context.album) }
        contexts.insert(context, at: 0)
        if contexts.count > Self.capacity {
            contexts.removeLast(contexts.count - Self.capacity)
        }
    }

    public mutating func forget(key: String) {
        contexts.removeAll { $0.key == key }
    }

    /// The most recent `limit`, newest first.
    public func latest(_ limit: Int) -> [RecentContext] {
        Array(contexts.prefix(max(0, limit)))
    }
}

/// One saved entry, or `nil` when its kind is unknown.
private struct SavedContext: Decodable {
    let context: RecentContext?

    private enum CodingKeys: String, CodingKey { case kind }

    init(from decoder: any Decoder) throws {
        let kind = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .kind)
        context = RecentContext.Kind(rawValue: kind) == nil ? nil : try RecentContext(from: decoder)
    }
}
