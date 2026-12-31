import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MeleteKit

/// A stand-in network where each address (`host:port`) answers with a status
/// or can't be reached at all. Each test uses addresses of its own, so tests
/// running at once never share one.
final class TwoAddresses: URLProtocol, @unchecked Sendable {
    enum Answer: Sendable {
        case status(Int)
        case unreachable
        /// Reached, maybe, but no answer came back in time.
        case timedOut
        /// Fails the next request this way, then answers 200.
        case failsOnce(URLError.Code)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var answers: [String: Answer] = [:]
    nonisolated(unsafe) private static var asked: [String: Int] = [:]

    static func set(_ address: URL, _ answer: Answer) {
        lock.withLock { answers[key(address)] = answer }
    }

    /// How many requests reached `address`.
    static func asked(_ address: URL) -> Int {
        lock.withLock { asked[key(address)] ?? 0 }
    }

    /// A signed-in client whose usual address is `usual`.
    static func client(usual: URL) -> MeleteClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TwoAddresses.self]
        return MeleteClient(
            serverURL: usual,
            device: DeviceProfile(client: "Aoide", device: "Test", deviceId: "dev-1", version: "1.0"),
            credentials: MeleteCredentials(serverURL: usual, userId: "1", username: "alex", accessToken: "mlt_tok"),
            session: URLSession(configuration: configuration)
        )
    }

    private static func key(_ url: URL) -> String {
        "\(url.host() ?? ""):\(url.port ?? 80)"
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let answer = Self.lock.withLock { () -> Answer in
            Self.asked[Self.key(url), default: 0] += 1
            let answer = Self.answers[Self.key(url)] ?? .unreachable
            if case .failsOnce = answer { Self.answers[Self.key(url)] = .status(200) }
            return answer
        }
        switch answer {
        case .unreachable:
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
        case .timedOut:
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
        case .failsOnce(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .status(let status):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(#"{"status":"ok","version":"0.10.0"}"#.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
