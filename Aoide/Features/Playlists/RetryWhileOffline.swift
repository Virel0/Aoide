import SwiftUI

/// Loads a screen again by itself while its last load couldn't get to the
/// server: at once when Aoide changes which of Melete's addresses it uses (a VPN
/// coming up, home again), and every few seconds while the screen is open.
///
/// Without it a screen that failed once stayed on "Couldn't reach your server"
/// long after the server answered, until it was pulled down or left.
private struct RetryWhileOffline: ViewModifier {
    let isOffline: Bool
    let load: () async -> Void

    private static let pause: Duration = .seconds(10)

    func body(content: Content) -> some View {
        content
            .task(id: isOffline) {
                guard isOffline else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: Self.pause)
                    // Its own task: a load that works ends this one, which would
                    // cancel the load just as it lands.
                    if !Task.isCancelled { await Task { await load() }.value }
                }
            }
            .onChange(of: AwayAddress.shared.choice) {
                if isOffline { Task { await load() } }
            }
    }
}

extension View {
    /// See ``RetryWhileOffline``.
    func retryWhileOffline(_ isOffline: Bool, load: @escaping () async -> Void) -> some View {
        modifier(RetryWhileOffline(isOffline: isOffline, load: load))
    }
}
