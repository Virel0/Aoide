import Foundation
import MeleteKit
import Network

/// When Aoide looks at which of Melete's addresses answers: once on starting,
/// whenever the network changes (Wi-Fi to cellular and back, a VPN coming up),
/// every 30 seconds while on the away address, so it goes back as soon as the
/// usual one answers, and whenever a request can't reach Melete. The choosing
/// itself is ``AddressChooser``'s; with no away address it never looks.
@MainActor
final class AddressWatch {
    private static let whileAway: Duration = .seconds(30)

    private var chooser: AddressChooser?
    private var monitor: NWPathMonitor?
    private var recheck: Task<Void, Never>?

    /// Watches for `client`, telling `chosen` each choice made.
    func start(client: MeleteClient, chosen: @escaping @Sendable @MainActor (AddressChooser.Choice) -> Void) {
        stop()
        let chooser = AddressChooser(client: client, chosen: Self.relay(chosen))
        chooser.watchFailures()
        self.chooser = chooser
        monitor = Self.monitor(for: chooser)
        recheck = Task {
            await chooser.check()
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.whileAway)
                if client.route.current != nil { await chooser.check() }
            }
        }
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
        recheck?.cancel()
        recheck = nil
        chooser?.stop()
        chooser = nil
    }

    /// Looks afresh: the app came back to the front, or the away address changed.
    func lookAgain() {
        guard let chooser else { return }
        Task { await chooser.startOver() }
    }

    // Formed outside the main actor: Network calls the handler on its own queue,
    // and a closure formed on the main actor would trap there.
    nonisolated private static func monitor(for chooser: AddressChooser) -> NWPathMonitor {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { _ in
            Task { await chooser.startOver() }
        }
        monitor.start(queue: DispatchQueue(label: AppIdentity.named("address-watch")))
        return monitor
    }

    nonisolated private static func relay(
        _ chosen: @escaping @Sendable @MainActor (AddressChooser.Choice) -> Void
    ) -> @Sendable (AddressChooser.Choice) -> Void {
        { choice in Task { @MainActor in chosen(choice) } }
    }
}
