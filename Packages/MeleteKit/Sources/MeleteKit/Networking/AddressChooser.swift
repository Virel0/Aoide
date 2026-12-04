import Foundation

/// Chooses which of Melete's addresses a client's ``MeleteRoute`` uses: the
/// usual one while it answers; else the away address, if that answers; else
/// the usual one again, as with no away address at all.
///
/// It looks only when asked: the app asks when the network changes, now and
/// then while away, and when a request couldn't reach Melete. Looks asked for
/// while one is under way share its answer; a network change starts afresh
/// (``startOver()``), since a look begun on the old network says nothing about
/// the new one. With
/// no away address it never looks and never moves the route.
public actor AddressChooser {
    public enum Choice: Sendable, Equatable {
        case usual, away
    }

    /// Whether Melete answers at an address.
    public typealias Probe = @Sendable (URL) async -> Bool

    /// How long the usual address gets to answer: short, so being away costs
    /// little. The away address gets longer, for the VPN's handshake.
    public static let usualWait: TimeInterval = 3
    public static let awayWait: TimeInterval = 6

    private let route: MeleteRoute
    private let usual: URL
    private let probe: Probe
    private let chosen: @Sendable (Choice) -> Void
    private let calm: Duration
    private var looking: (id: Int, task: Task<Choice, Never>)?
    private var looks = 0
    private var lastLook: ContinuousClock.Instant?

    /// Chooses for `client`'s route, asking Melete's health endpoint. `chosen`
    /// hears every choice made; `calm` is how soon after a look a failed request
    /// may start another.
    public init(
        client: MeleteClient,
        calm: Duration = .seconds(10),
        chosen: @escaping @Sendable (Choice) -> Void = { _ in }
    ) {
        let usual = client.serverURL
        self.init(route: client.route, usual: usual, calm: calm, chosen: chosen) { base in
            await client.answers(at: base, within: base == usual ? Self.usualWait : Self.awayWait)
        }
    }

    public init(
        route: MeleteRoute,
        usual: URL,
        calm: Duration = .seconds(10),
        chosen: @escaping @Sendable (Choice) -> Void = { _ in },
        probe: @escaping Probe
    ) {
        self.route = route
        self.usual = usual
        self.calm = calm
        self.chosen = chosen
        self.probe = probe
    }

    /// Looks again whenever a request fails to reach Melete; ``stop()`` ends it.
    public nonisolated func watchFailures() {
        route.whenUnreachable { [weak self] in
            Task { await self?.requestFailed() }
        }
    }

    public nonisolated func stop() {
        route.whenUnreachable(nil)
    }

    /// Looks now, or joins the look under way.
    @discardableResult
    public func check() async -> Choice {
        guard route.awayAddress != nil else { return .usual }
        if let looking { return await looking.task.value }
        return await look()
    }

    /// The network or the away address changed: any look under way is stale,
    /// so this starts afresh.
    @discardableResult
    public func startOver() async -> Choice {
        guard route.awayAddress != nil else { return .usual }
        looking?.task.cancel()
        looking = nil
        return await look()
    }

    /// A request couldn't reach Melete: looks, unless it looked a moment ago.
    func requestFailed() async {
        if let lastLook, ContinuousClock.now - lastLook < calm { return }
        await check()
    }

    private func look() async -> Choice {
        looks += 1
        let id = looks
        let task = Task { await decide() }
        looking = (id, task)
        let choice = await task.value
        // A fresh look replaced this one while it ran: its answer is stale.
        guard looking?.id == id else { return await check() }
        looking = nil
        lastLook = .now
        route.useAway(choice == .away)
        chosen(choice)
        return choice
    }

    private func decide() async -> Choice {
        guard let away = route.awayAddress else { return .usual }
        if await probe(usual) { return .usual }
        guard !Task.isCancelled else { return .usual }
        return await probe(away) ? .away : .usual
    }
}
