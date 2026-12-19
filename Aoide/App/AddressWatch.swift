import Foundation
import MeleteKit
import Network

/// When Aoide looks at which of Melete's addresses answers: once on starting,
/// whenever the network changes (Wi-Fi to cellular and back, a VPN coming up),
/// every 30 seconds while on the away address, so it goes back as soon as the
/// usual one answers, or while neither answered last time, and whenever a
/// request can't reach Melete. The choosing itself is ``AddressChooser``'s;
/// with no away address it never looks.
@MainActor
final class AddressWatch {
    private static let whileAway: Duration = .seconds(30)

    private var chooser: AddressChooser?
    private var monitor: NWPathMonitor?
    private var recheck: Task<Void, Never>?

    /// Watches for `client`, telling `chosen` each choice made. `cellularKey`
    /// keeps, between launches, whether the away address answered on a cellular
    /// network last time.
    func start(
        client: MeleteClient,
        cellularKey: String,
        chosen: @escaping @Sendable @MainActor (AddressChooser.Choice) -> Void
    ) {
        stop()
        let chooser = AddressChooser(
            client: client,
            awayOnCellular: UserDefaults.standard.bool(forKey: cellularKey),
            rememberCellular: { UserDefaults.standard.set($0, forKey: cellularKey) },
            chosen: Self.relay(chosen)
        )
        chooser.watchFailures()
        self.chooser = chooser
        monitor = Self.monitor(for: chooser)
        recheck = Task {
            await chooser.check()
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.whileAway)
                let answered = await chooser.answered
                if client.route.current != nil || !answered { await chooser.check() }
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
        monitor.pathUpdateHandler = { path in
            let cellular = path.status == .satisfied && !path.usesInterfaceType(.wifi)
                && !path.usesInterfaceType(.wiredEthernet)
                && path.availableInterfaces.contains { $0.type == .cellular }
            Task { await chooser.networkChanged(cellular: cellular) }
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
