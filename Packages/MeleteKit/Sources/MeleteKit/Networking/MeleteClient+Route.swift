import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension MeleteClient {
    /// `url` moved onto the address in use now, when it is under either of
    /// Melete's addresses; anything else unchanged.
    ///
    /// Addresses the app keeps (a cover's, a queued track's) are always built on
    /// the usual address, so they stay the same key wherever the phone is; they
    /// are moved only as they are fetched. A link made while away moves back.
    public func routed(_ url: URL) -> URL {
        let target = route.current ?? serverURL
        for base in [serverURL, route.awayAddress].compactMap({ $0 }) where base != target {
            if let moved = Self.rebase(url, from: base, to: target) { return moved }
        }
        return url
    }

    /// `url` with `base`'s scheme, host, port and path prefix swapped for
    /// `target`'s; nil when `url` isn't under `base`.
    static func rebase(_ url: URL, from base: URL, to target: URL) -> URL? {
        guard url.scheme == base.scheme, url.host() == base.host(), url.port == base.port,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let targetComponents = URLComponents(url: target, resolvingAgainstBaseURL: false)
        else { return nil }
        let prefix = base.path(percentEncoded: true)
        let path = components.percentEncodedPath
        let rest = path.dropFirst(prefix.count)
        guard path.hasPrefix(prefix), prefix.isEmpty || rest.isEmpty || rest.hasPrefix("/") else { return nil }
        components.scheme = targetComponents.scheme
        components.host = targetComponents.host
        components.port = targetComponents.port
        components.percentEncodedPath = targetComponents.percentEncodedPath + rest
        return components.url
    }

    /// Whether Melete answers at `base` within `timeout` seconds. Any HTTP
    /// answer counts, an error status too: only a failure to reach it at all
    /// (``isConnectionFailure(_:)``) doesn't. Never signed in: it asks
    /// `api/v1/health`.
    public func answers(at base: URL, within timeout: TimeInterval) async -> Bool {
        var request = URLRequest(url: base.appending(path: "api/v1/health"))
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            _ = try await session.data(for: request)
            return true
        } catch let error as URLError {
            return !Self.isConnectionFailure(error)
        } catch {
            return true
        }
    }

    /// Whether a request failed for want of a connection (timed out, no route,
    /// nothing listening, name not found) rather than with an answer.
    public static func isConnectionFailure(_ error: URLError) -> Bool {
        switch error.code {
        case .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost,
             .dnsLookupFailed, .notConnectedToInternet:
            true
        default:
            false
        }
    }

    /// Whether a request failed before any of it could reach Melete: no
    /// connection was made. A timeout or a dropped connection may come after
    /// Melete had it.
    static func neverArrived(_ error: URLError) -> Bool {
        switch error.code {
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .notConnectedToInternet:
            true
        default:
            false
        }
    }
}
