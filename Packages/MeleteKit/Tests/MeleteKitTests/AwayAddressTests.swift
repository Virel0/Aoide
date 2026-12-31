import Foundation
import Testing
@testable import MeleteKit

@Suite("Choosing between the usual and the away address")
struct AwayAddressTests {
    /// The usual address, at `home`.
    private func usualAddress(_ home: String) -> URL { URL(string: "http://\(home)")! }

    /// The away address: the tunnel's, on `port`.
    private func awayAddress(_ port: Int) -> URL { URL(string: "http://10.73.0.1:\(port)")! }

    /// A client with those two addresses, and a chooser for it.
    private func setUp(usual: URL, away: URL) -> (MeleteClient, AddressChooser) {
        let client = TwoAddresses.client(usual: usual)
        client.route.setAwayAddress(away)
        return (client, AddressChooser(client: client))
    }

    @Test("the usual address answering keeps it, and the away one isn't asked")
    func usualAnswers() async {
        let usual = usualAddress("answers.example"), away = awayAddress(8101)
        let (client, chooser) = setUp(usual: usual, away: away)
        TwoAddresses.set(usual, .status(200))
        TwoAddresses.set(away, .status(200))
        #expect(await chooser.check() == .usual)
        #expect(client.route.current == nil)
        #expect(TwoAddresses.asked(away) == 0)
    }

    @Test("the usual address unreachable moves every request to the away address")
    func usualUnreachable() async throws {
        let usual = usualAddress("unreachable.example"), away = awayAddress(8102)
        let (client, chooser) = setUp(usual: usual, away: away)
        TwoAddresses.set(usual, .unreachable)
        TwoAddresses.set(away, .status(200))
        #expect(await chooser.check() == .away)

        let copy = client.signedOut()
        let request = copy.request("GET", path: "api/v1/me")
        #expect(request.url?.absoluteString == "http://10.73.0.1:8102/api/v1/me")
        let cover = client.artworkURL(itemId: "7")
        #expect(cover.host() == "unreachable.example", "kept addresses stay on the usual one")
        #expect(client.routed(cover).absoluteString == "http://10.73.0.1:8102/api/v1/music/albums/7/cover")
        _ = try await client.serverInfo()
        #expect(TwoAddresses.asked(away) == 2)
    }

    @Test("an HTTP error at the usual address is an answer: it stays")
    func httpErrorStays() async {
        let usual = usualAddress("error.example"), away = awayAddress(8103)
        let (client, chooser) = setUp(usual: usual, away: away)
        TwoAddresses.set(usual, .status(503))
        TwoAddresses.set(away, .status(200))
        #expect(await chooser.check() == .usual)
        #expect(client.route.current == nil)
        #expect(TwoAddresses.asked(away) == 0)
        #expect(!MeleteClient.isConnectionFailure(URLError(.badServerResponse)))
        #expect(MeleteClient.isConnectionFailure(URLError(.timedOut)))
    }

    @Test("a network change looks at the usual address again and moves back")
    func networkChangeMovesBack() async {
        let usual = usualAddress("back.example"), away = awayAddress(8104)
        let (client, chooser) = setUp(usual: usual, away: away)
        TwoAddresses.set(usual, .unreachable)
        TwoAddresses.set(away, .status(200))
        #expect(await chooser.check() == .away)
        let madeAway = client.routed(client.artworkURL(itemId: "7"))

        TwoAddresses.set(usual, .status(200))
        let before = TwoAddresses.asked(usual)
        #expect(await chooser.startOver() == .usual)
        #expect(TwoAddresses.asked(usual) == before + 1)
        #expect(client.route.current == nil)
        #expect(client.routed(madeAway).absoluteString == "http://back.example/api/v1/music/albums/7/cover",
                "a link made while away moves back")
    }

    @Test("with no away address nothing is asked and nothing moves")
    func noAwayAddress() async throws {
        let usual = URL(string: "http://alone.example")!
        let client = TwoAddresses.client(usual: usual)
        let chooser = AddressChooser(client: client)
        chooser.watchFailures()
        TwoAddresses.set(usual, .unreachable)

        #expect(await chooser.check() == .usual)
        #expect(await chooser.startOver() == .usual)
        #expect(TwoAddresses.asked(usual) == 0)
        await #expect(throws: MeleteError.self) { try await client.serverInfo() }
        try await Task.sleep(for: .milliseconds(200))
        #expect(TwoAddresses.asked(usual) == 1, "only the request itself; no look follows")
        #expect(client.request("GET", path: "api/v1/me").url == client.url(path: "api/v1/me"))
        let cover = client.artworkURL(itemId: "7")
        #expect(client.routed(cover) == cover)
    }

    @Test("a request that can't reach Melete starts a look, and is sent again where it chose")
    func failedRequestLooks() async throws {
        let usual = usualAddress("fails.example"), away = awayAddress(8105)
        let (client, chooser) = setUp(usual: usual, away: away)
        chooser.watchFailures()
        defer { chooser.stop() }
        TwoAddresses.set(usual, .unreachable)
        TwoAddresses.set(away, .status(200))
        _ = try await client.serverInfo()
        #expect(client.route.current == away)
        #expect(TwoAddresses.asked(away) == 2, "the look, then the request again")
    }

    @Test("a request that may have reached Melete isn't sent twice unless it only reads")
    func notSentTwice() async throws {
        let usual = usualAddress("twice.example"), away = awayAddress(8107)
        let (client, chooser) = setUp(usual: usual, away: away)
        chooser.watchFailures()
        defer { chooser.stop() }
        TwoAddresses.set(away, .status(200))

        TwoAddresses.set(usual, .timedOut)
        let post = client.request("POST", path: "api/v1/requests")
        await #expect(throws: MeleteError.self) { try await client.send(post, path: "api/v1/requests") }
        #expect(client.route.current == away)
        #expect(TwoAddresses.asked(away) == 1, "only the look: the POST may have arrived")

        client.route.useAway(false)
        let read = client.request("GET", path: "api/v1/me")
        try await Task.sleep(for: .milliseconds(10))
        await chooser.startOver()
        _ = try await client.send(read, path: "api/v1/me")
        #expect(TwoAddresses.asked(away) == 3, "the look, then the GET again")
    }

    @Test("a request dropped for a moment is sent again at the same address, once it answers")
    func sentAgainWhereItWas() async throws {
        let usual = usualAddress("dropped.example"), away = awayAddress(8111)
        let (client, chooser) = setUp(usual: usual, away: away)
        chooser.watchFailures()
        defer { chooser.stop() }
        client.route.useAway(true)
        TwoAddresses.set(usual, .unreachable)

        TwoAddresses.set(away, .failsOnce(.networkConnectionLost))
        _ = try await client.send(client.request("GET", path: "api/v1/me"), path: "api/v1/me")
        #expect(client.route.current == away)
        #expect(TwoAddresses.asked(away) == 3, "the request, the look, the request again")

        TwoAddresses.set(away, .failsOnce(.networkConnectionLost))
        _ = try await client.send(client.request("GET", path: "api/v1/me"), path: "api/v1/me")
        #expect(TwoAddresses.asked(away) == 5, "it answered a moment ago: sent again without a look")

        TwoAddresses.set(away, .failsOnce(.networkConnectionLost))
        let post = client.request("POST", path: "api/v1/requests")
        await #expect(throws: MeleteError.self) { try await client.send(post, path: "api/v1/requests") }
        #expect(TwoAddresses.asked(away) == 6, "the POST may have arrived: not sent again")

        TwoAddresses.set(away, .failsOnce(.cannotConnectToHost))
        _ = try await client.send(post, path: "api/v1/requests")
        #expect(TwoAddresses.asked(away) == 8, "this POST never left: sent again")
    }

    @Test("a request isn't sent again while nothing answers")
    func notSentAgainUnanswered() async {
        let usual = usualAddress("silent.example"), away = awayAddress(8112)
        let (client, chooser) = setUp(usual: usual, away: away)
        chooser.watchFailures()
        defer { chooser.stop() }
        client.route.useAway(true)
        TwoAddresses.set(usual, .unreachable)
        TwoAddresses.set(away, .unreachable)
        let read = client.request("GET", path: "api/v1/me")
        await #expect(throws: MeleteError.self) { try await client.send(read, path: "api/v1/me") }
        #expect(TwoAddresses.asked(away) == 2, "the request and the look")
    }

    @Test("neither answering keeps the route where it was")
    func neitherAnswers() async {
        let usual = usualAddress("neither.example"), away = awayAddress(8106)
        let (client, chooser) = setUp(usual: usual, away: away)
        TwoAddresses.set(usual, .unreachable)
        TwoAddresses.set(away, .unreachable)
        #expect(await chooser.check() == .usual)
        #expect(client.route.current == nil)
        #expect(await !chooser.answered)

        TwoAddresses.set(away, .status(200))
        #expect(await chooser.startOver() == .away)
        #expect(await chooser.answered)
        TwoAddresses.set(away, .unreachable)
        #expect(await chooser.startOver() == .away, "a moment's silence doesn't send it home")
        #expect(client.route.current == away)
        #expect(await !chooser.answered)
    }

    @Test("on a phone network where the away address answered last time, requests go there at once")
    func cellularGuess() async {
        let route = MeleteRoute()
        let usual = usualAddress("cellular.example"), away = awayAddress(8108)
        route.setAwayAddress(away)
        let kept = Kept()
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        let chooser = AddressChooser(
            route: route, usual: usual, awayOnCellular: true, rememberCellular: { kept.value = $0 },
            probe: { base in
                for await _ in gate { break }
                return base == away
            }
        )
        let look = Task { await chooser.networkChanged(cellular: true) }
        for _ in 0..<40 where route.current == nil {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(route.current == away, "before the look has an answer")
        open.yield()
        open.yield()
        #expect(await look.value == .away)
        #expect(kept.value == nil, "nothing new to keep")

        open.finish()
        let home = AddressChooser(
            route: route, usual: usual, awayOnCellular: true, rememberCellular: { kept.value = $0 },
            probe: { $0 == usual }
        )
        #expect(await home.networkChanged(cellular: true) == .usual)
        #expect(kept.value == false, "the usual address answered on this network: kept")
        #expect(await home.networkChanged(cellular: false) == .usual)
        #expect(route.current == nil)
    }

    @Test("on a phone network the away address comes first, even when the usual one answers")
    func cellularPrefersAway() async {
        let route = MeleteRoute()
        let usual = usualAddress("both-answer.example"), away = awayAddress(8109)
        route.setAwayAddress(away)
        let kept = Kept()
        let chooser = AddressChooser(
            route: route, usual: usual, rememberCellular: { kept.value = $0 }, probe: { _ in true }
        )
        #expect(await chooser.networkChanged(cellular: true) == .away)
        #expect(route.current == away)
        #expect(kept.value == true, "the away address answered on a phone network: kept")
        #expect(await chooser.networkChanged(cellular: false) == .usual, "on Wi-Fi the usual one comes first")
        #expect(route.current == nil)
    }

    @Test("on a phone network with the tunnel down, the usual address still answers for it")
    func cellularTunnelDown() async {
        let route = MeleteRoute()
        let usual = usualAddress("tunnel-down.example"), away = awayAddress(8110)
        route.setAwayAddress(away)
        let chooser = AddressChooser(route: route, usual: usual, probe: { $0 == usual })
        #expect(await chooser.networkChanged(cellular: true) == .usual)
        #expect(route.current == nil)
    }

    @Test("a server under a path keeps the path at home and drops it away")
    func underAPath() {
        let client = StubServer.client(host: "proxied.example", path: "/melete") { _, _ in (404, Data()) }
        client.route.setAwayAddress(URL(string: "http://10.73.0.1")!)
        client.route.useAway(true)
        let cover = client.artworkURL(itemId: "7")
        #expect(cover.absoluteString == "http://proxied.example/melete/api/v1/music/albums/7/cover")
        #expect(client.routed(cover).absoluteString == "http://10.73.0.1/api/v1/music/albums/7/cover")
        let elsewhere = URL(string: "http://proxied.example/meleteX/a")!
        #expect(client.routed(elsewhere) == elsewhere)
        client.route.setAwayAddress(nil)
        #expect(client.route.current == nil, "clearing the away address goes back to the usual one")
    }

    @Test("Melete's tunnel says its address inside the tunnel, when it does")
    func tunnelInfo() async throws {
        let says = StubServer.client(host: "tunnel-says.test") { _, _ in
            (200, Data(#"{"enabled":true,"limit":10,"devices":[],"server":"http://10.73.0.1"}"#.utf8))
        }
        #expect(try await says.tunnelInfo().server == "http://10.73.0.1")
        let older = StubServer.client(host: "tunnel-older.test") { _, _ in
            (200, Data(#"{"enabled":true,"limit":10,"devices":[]}"#.utf8))
        }
        #expect(try await older.tunnelInfo() == TunnelInfo(enabled: true, server: nil))
    }
}

/// What a test's `rememberCellular` was last given.
private final class Kept: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: Bool?
    var value: Bool? {
        get { lock.withLock { kept } }
        set { lock.withLock { kept = newValue } }
    }
}
