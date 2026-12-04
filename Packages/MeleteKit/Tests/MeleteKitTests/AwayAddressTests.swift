import Foundation
import Testing
@testable import MeleteKit

@Suite("Choosing between the usual and the away address")
struct AwayAddressTests {
    /// A client whose usual address is `home` and away address is the tunnel's
    /// on `port`, with a chooser for it.
    private func setUp(home: String, port: Int) -> (MeleteClient, AddressChooser, usual: URL, away: URL) {
        let usual = URL(string: "http://\(home)")!
        let away = URL(string: "http://10.73.0.1:\(port)")!
        let client = TwoAddresses.client(usual: usual)
        client.route.setAwayAddress(away)
        return (client, AddressChooser(client: client), usual, away)
    }

    @Test("the usual address answering keeps it, and the away one isn't asked")
    func usualAnswers() async {
        let (client, chooser, usual, away) = setUp(home: "answers.example", port: 8101)
        TwoAddresses.set(usual, .status(200))
        TwoAddresses.set(away, .status(200))
        #expect(await chooser.check() == .usual)
        #expect(client.route.current == nil)
        #expect(TwoAddresses.asked(away) == 0)
    }

    @Test("the usual address unreachable moves every request to the away address")
    func usualUnreachable() async throws {
        let (client, chooser, usual, away) = setUp(home: "unreachable.example", port: 8102)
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
        let (client, chooser, usual, away) = setUp(home: "error.example", port: 8103)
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
        let (client, chooser, usual, away) = setUp(home: "back.example", port: 8104)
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

    @Test("a request that can't reach Melete starts a look")
    func failedRequestLooks() async throws {
        let (client, chooser, usual, away) = setUp(home: "fails.example", port: 8105)
        chooser.watchFailures()
        defer { chooser.stop() }
        TwoAddresses.set(usual, .unreachable)
        TwoAddresses.set(away, .status(200))
        await #expect(throws: MeleteError.self) { try await client.serverInfo() }
        for _ in 0..<40 where client.route.current == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(client.route.current == away)
    }

    @Test("neither answering stays on the usual address")
    func neitherAnswers() async {
        let (client, chooser, usual, away) = setUp(home: "neither.example", port: 8106)
        TwoAddresses.set(usual, .unreachable)
        TwoAddresses.set(away, .unreachable)
        #expect(await chooser.check() == .usual)
        #expect(client.route.current == nil)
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
