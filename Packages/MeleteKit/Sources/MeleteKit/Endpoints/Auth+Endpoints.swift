import Foundation

extension MeleteClient {
    /// Confirms the address really is a Melete server, before a password goes
    /// anywhere.
    public func serverInfo() async throws -> ServerInfo {
        do {
            let info = try await get(ServerInfo.self, path: "api/v1/health")
            guard info.status == "ok" else { throw MeleteError.notAMeleteServer(serverURL) }
            return info
        } catch MeleteError.decoding, MeleteError.notFound {
            // Something answered, but it wasn't Melete — a router admin page, a
            // reverse proxy 404, another service on the port.
            throw MeleteError.notAMeleteServer(serverURL)
        }
    }

    /// Signs in with a username and password, as this client's device. A wrong
    /// password and an unknown username are both `.unauthorized`; five wrong tries
    /// lock the pair for 15 minutes (HTTP 429). A right password from a user with
    /// two-factor sign-in on is `.secondFactorNeeded`: finish with
    /// ``finishSignIn(challenge:code:)``.
    public func signIn(username: String, password: String) async throws -> (MeleteCredentials, MeleteUser) {
        let session: Session = try await post(
            path: "api/v1/auth/login",
            body: LoginRequest(username: username, password: password, deviceName: device.signInName)
        )
        return credentials(for: session)
    }

    /// Finishes a two-factor sign-in with the challenge from
    /// `.secondFactorNeeded` and the six-digit code from the user's authenticator
    /// app. A wrong code is `.unauthorized` and leaves the challenge for another
    /// try; HTTP 410 once it ran out or was used (sign in with the password
    /// again); HTTP 429 after five wrong codes (locked for 15 minutes).
    public func finishSignIn(challenge: String, code: String) async throws -> (MeleteCredentials, MeleteUser) {
        struct Body: Encodable { let challenge: String; let code: String }
        let session: Session = try await post(
            path: "api/v1/auth/login/second-factor",
            body: Body(challenge: challenge, code: code.trimmingCharacters(in: .whitespaces))
        )
        return credentials(for: session)
    }

    /// Starts Quick Connect: show the code, then ``pollQuickConnect(secret:)``
    /// every few seconds until someone approves it in Melete's web UI.
    ///
    /// With `username`, who's signing in, Melete 0.17 also shows this device to them
    /// where they're signed in, to let in without typing the code, when it asks from
    /// home or through their own tunnel device. The answer never says whether it did.
    public func startQuickConnect(username: String? = nil) async throws -> QuickConnectCode {
        struct Body: Encodable {
            let deviceName: String
            let username: String?
        }
        let name = username?.trimmingCharacters(in: .whitespaces)
        return try await post(path: "api/v1/auth/quick-connect", body: Body(
            deviceName: device.signInName, username: name.flatMap { $0.isEmpty ? nil : $0 }
        ))
    }

    /// Asks once whether the code was approved: the session once it was (and only
    /// that once), `nil` while it waits. `.notFound` once the code ran out.
    public func pollQuickConnect(secret: String) async throws -> (MeleteCredentials, MeleteUser)? {
        struct Body: Encodable { let secret: String }
        let path = "api/v1/auth/quick-connect/poll"
        let (data, status) = try await sendWithStatus(
            try jsonRequest("POST", path: path, body: Body(secret: secret)),
            path: path
        )
        if status == 202 { return nil }
        return credentials(for: try decode(Session.self, from: data, path: path))
    }

    /// Ends the session on the server, which revokes the token.
    public func signOut() async throws {
        try await sendIgnoringResponse("POST", path: "api/v1/auth/logout")
    }

    /// Who is signed in, with their profile picture.
    public func me() async throws -> MeleteUser {
        try await get(path: "api/v1/me")
    }

    /// Every user's name on the server, for choosing whom to share with. Any
    /// signed-in user may list them.
    public func userDirectory() async throws -> [MeleteUser] {
        try await get(path: "api/v1/users/directory")
    }

    /// Where a profile picture is fetched from: `avatar_url`'s path beneath the
    /// server address, with its `?v=` version kept, so the address changes with
    /// the picture. `nil` without one, or for anything but a path on this server.
    public func avatarURL(_ servedPath: String?) -> URL? {
        guard let servedPath, !servedPath.contains("#") else { return nil }
        let parts = servedPath.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        guard let base = url(servedPath: String(parts[0])) else { return nil }
        guard parts.count == 2 else { return base }
        guard let query = URLComponents(string: "?" + parts[1])?.queryItems, !query.isEmpty else { return nil }
        return base.appending(queryItems: query)
    }

    private func credentials(for session: Session) -> (MeleteCredentials, MeleteUser) {
        let credentials = MeleteCredentials(
            serverURL: serverURL,
            userId: session.user.id,
            username: session.user.name,
            accessToken: session.token
        )
        return (credentials, session.user)
    }
}
