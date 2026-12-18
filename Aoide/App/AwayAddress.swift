import Foundation
import MeleteKit
import OSLog

/// Melete's away address: where Aoide reaches it when its usual address doesn't
/// answer, as away from home, through the WireGuard app with the config from
/// Melete's tunnel page. Melete says it (`server` on its tunnel) where it can;
/// otherwise it's typed in Settings. Kept per account on this device.
///
/// Shared, like `SyncCoordinator`: the route it sets is the signed-in client's,
/// which every copy of that client shares, so CarPlay and the phone go the same
/// way.
@MainActor
@Observable
final class AwayAddress {
    static let shared = AwayAddress()

    /// The away address for the signed-in account, if there is one.
    private(set) var address: URL?
    /// Which address Aoide chose last; `nil` until it has looked.
    private(set) var choice: AddressChooser.Choice?

    private static let log = Logger(subsystem: AppIdentity.bundle, category: "away-address")

    private var client: MeleteClient?
    private var account: String?
    @ObservationIgnored private let watch = AddressWatch()

    private init() {}

    private static func key(_ account: String) -> String { "aoide.awayAddress.\(account)" }

    /// Signed in, or restored: the account's away address, the watch, and a
    /// question to Melete in case it says the address itself.
    func connect(client: MeleteClient, account: String) {
        self.client = client
        self.account = account
        address = UserDefaults.standard.string(forKey: Self.key(account)).flatMap(URL.init(string:))
        client.route.setAwayAddress(address)
        choice = nil
        watch.start(client: client, cellularKey: "aoide.awayAddress.cellular.\(account)") { [weak self] choice in
            self?.choice = choice
        }
        Task { await learn() }
    }

    /// Signed out: nothing watched; the address stays kept for the account.
    func disconnect() {
        watch.stop()
        client = nil
        account = nil
        address = nil
        choice = nil
    }

    /// Looks again: the app came back to the front, maybe on another network.
    func lookAgain() {
        watch.lookAgain()
    }

    /// Keeps the address Melete gives for itself inside its tunnel, when it
    /// gives one. A Melete that doesn't leaves the address as it is.
    func learn() async {
        guard let client,
              let server = try? await client.tunnelInfo().server,
              let url = try? MeleteClient.normalizeServerURL(server),
              url != address
        else { return }
        Self.log.info("Melete gave its away address")
        keep(url)
    }

    /// The address as typed in Settings; empty clears it.
    ///
    /// # Errors
    /// `MeleteError.malformedServerURL` when it isn't an address.
    func set(_ typed: String) throws {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        keep(trimmed.isEmpty ? nil : try MeleteClient.normalizeServerURL(trimmed))
    }

    private func keep(_ url: URL?) {
        guard let client, let account, url != address else { return }
        address = url
        if let url {
            UserDefaults.standard.set(url.absoluteString, forKey: Self.key(account))
        } else {
            UserDefaults.standard.removeObject(forKey: Self.key(account))
        }
        client.route.setAwayAddress(url)
        choice = nil
        watch.lookAgain()
    }
}
