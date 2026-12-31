import Foundation

/// Which of Melete's addresses a client's requests go to: its usual one, or the
/// away address it also answers at (through a VPN such as WireGuard) when the
/// usual one doesn't answer. Every copy of a client shares one route, so a
/// switch moves every request at once, CarPlay's included.
///
/// Without an away address the route stays on the usual address and nothing
/// about a request changes.
public final class MeleteRoute: @unchecked Sendable {
    private let lock = NSLock()
    private var away: URL?
    private var usingAway = false
    private var unreachable: (@Sendable () async -> Bool)?

    public init() {}

    /// The away address, whether or not it is in use.
    public var awayAddress: URL? {
        lock.withLock { away }
    }

    /// The address in use instead of the usual one, if any.
    public var current: URL? {
        lock.withLock { usingAway ? away : nil }
    }

    /// Sets or clears the away address. Clearing it goes back to the usual one.
    public func setAwayAddress(_ address: URL?) {
        lock.withLock {
            away = address
            if address == nil { usingAway = false }
        }
    }

    /// Sends requests to the away address (`true`) or the usual one. Ignored
    /// while there is no away address.
    public func useAway(_ on: Bool) {
        lock.withLock { usingAway = on && away != nil }
    }

    /// What to do when a request fails at the connection level: look again at
    /// which address answers, and say whether one does. Called only while there
    /// is an away address.
    public func whenUnreachable(_ action: (@Sendable () async -> Bool)?) {
        lock.withLock { unreachable = action }
    }

    /// A request couldn't reach Melete at all (no HTTP answer).
    func reportUnreachable() {
        guard let action = lock.withLock({ away == nil ? nil : unreachable }) else { return }
        Task { _ = await action() }
    }

    /// ``reportUnreachable()``, returning once the look it starts is over, so
    /// the request can be sent again wherever the route now goes: whether Melete
    /// answers there, `false` when nothing looked.
    func reportUnreachableAndWait() async -> Bool {
        let action = lock.withLock { away == nil ? nil : unreachable }
        return await action?() ?? false
    }
}
