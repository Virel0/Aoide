import Foundation

/// What Melete says of its own WireGuard tunnel to a signed-in user.
public struct TunnelInfo: Decodable, Sendable, Equatable {
    /// Whether the server's tunnel is set up.
    public let enabled: Bool
    /// Melete's address inside the tunnel, such as `http://10.73.0.1`, while
    /// the tunnel is on. A Melete that doesn't say leaves it out.
    public let server: String?
}

extension MeleteClient {
    /// The tunnel as Melete describes it to the signed-in user.
    ///
    /// # Errors
    /// `MeleteError.notFound` from a Melete without a tunnel; otherwise as any
    /// request.
    public func tunnelInfo() async throws -> TunnelInfo {
        try await get(path: "api/v1/tunnel/devices")
    }
}
