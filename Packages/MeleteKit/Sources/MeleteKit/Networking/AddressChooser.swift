import Foundation

/// Chooses which of Melete's addresses a client's ``MeleteRoute`` uses: the
/// usual one while it answers; else the away address, if that answers. On a
/// phone network the away address comes first: the usual one may answer there
/// too, but by a slower way round than the tunnel set up for being away. When
/// neither answers (a tunnel, or a signal, dropping for a moment) the route
/// stays where it was: moving to an address no better can only stall what was
/// playing.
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
    private var looking: (id: Int, task: Task<Choice?, Never>)?
    private var looks = 0
    private var lastLook: ContinuousClock.Instant?
    /// Whether the last look found an address that answers.
    public private(set) var answered = true
    /// On a cellular network now, as ``networkChanged(cellular:)`` last said.
    private var onCellular = false
    /// Whether the away address was the one that answered on a cellular
    /// network last time, kept between launches through `rememberCellular`.
    private var awayOnCellular: Bool
    private let rememberCellular: @Sendable (Bool) -> Void

    /// Chooses for `client`'s route, asking Melete's health endpoint. `chosen`
    /// hears every choice made; `calm` is how soon after a look a failed request
    /// may start another. `awayOnCellular` is what `rememberCellular` kept last.
    public init(
        client: MeleteClient,
        calm: Duration = .seconds(10),
        awayOnCellular: Bool = false,
        rememberCellular: @escaping @Sendable (Bool) -> Void = { _ in },
        chosen: @escaping @Sendable (Choice) -> Void = { _ in }
    ) {
        let usual = client.serverURL
        self.init(
            route: client.route, usual: usual, calm: calm, awayOnCellular: awayOnCellular,
            rememberCellular: rememberCellular, chosen: chosen
        ) { base in
            await client.answers(at: base, within: base == usual ? Self.usualWait : Self.awayWait)
        }
    }

    public init(
        route: MeleteRoute,
        usual: URL,
        calm: Duration = .seconds(10),
        awayOnCellular: Bool = false,
        rememberCellular: @escaping @Sendable (Bool) -> Void = { _ in },
        chosen: @escaping @Sendable (Choice) -> Void = { _ in },
        probe: @escaping Probe
    ) {
        self.route = route
        self.usual = usual
        self.calm = calm
        self.awayOnCellular = awayOnCellular
        self.rememberCellular = rememberCellular
        self.chosen = chosen
        self.probe = probe
    }

    /// Looks again whenever a request fails to reach Melete; ``stop()`` ends it.
    public nonisolated func watchFailures() {
        route.whenUnreachable { [weak self] in
            await self?.requestFailed() ?? false
        }
    }

    public nonisolated func stop() {
        route.whenUnreachable(nil)
    }

    /// Looks now, or joins the look under way.
    @discardableResult
    public func check() async -> Choice {
        guard route.awayAddress != nil else { return .usual }
        if let looking { return await looking.task.value ?? inUse }
        return await look()
    }

    /// The network changed. On a cellular network where the away address
    /// answered last time, requests go there at once, before the look that
    /// confirms it: a home address seldom answers on a phone network, and a
    /// request sent there can wait a minute for nothing.
    @discardableResult
    public func networkChanged(cellular: Bool) async -> Choice {
        onCellular = cellular
        if cellular, awayOnCellular { route.useAway(true) }
        return await startOver()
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
    /// Whether an address answered that look.
    func requestFailed() async -> Bool {
        if let lastLook, ContinuousClock.now - lastLook < calm { return answered }
        await check()
        return answered
    }

    private func look() async -> Choice {
        looks += 1
        let id = looks
        let task = Task { await decide() }
        looking = (id, task)
        let decided = await task.value
        // A fresh look replaced this one while it ran: its answer is stale.
        guard looking?.id == id else { return await check() }
        looking = nil
        lastLook = .now
        answered = decided != nil
        guard let choice = decided else { return inUse }
        route.useAway(choice == .away)
        if onCellular, awayOnCellular != (choice == .away) {
            awayOnCellular = choice == .away
            rememberCellular(awayOnCellular)
        }
        chosen(choice)
        return choice
    }

    /// The address that answers, or nil when neither does.
    private func decide() async -> Choice? {
        guard let away = route.awayAddress else { return .usual }
        let order: [(URL, Choice)] = onCellular
            ? [(away, .away), (usual, .usual)]
            : [(usual, .usual), (away, .away)]
        for (address, choice) in order {
            guard !Task.isCancelled else { return nil }
            if await probe(address) { return choice }
        }
        return nil
    }

    /// The address the route uses now.
    private var inUse: Choice {
        route.current == nil ? .usual : .away
    }
}
