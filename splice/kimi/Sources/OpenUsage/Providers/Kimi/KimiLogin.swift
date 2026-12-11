import Foundation

extension ProviderKind {
    /// Kimi Code runs as one service under two domains: kimi.ai for international accounts, kimi.com for
    /// mainland China. Each account signs in, renews, and reads usage on its own.
    var kimiDomain: String { self == .kimiCN ? "kimi.com" : "kimi.ai" }
}

/// Kimi Code's device sign-in, under the Kimi CLI's own public client. Every call names a device, so each
/// account draws its own random id at sign-in and keeps it for renewals.
struct KimiLogin: ProviderLogin {
    static let clientID = "17e5f671-d194-4dfb-9706-5516cb48c098"
    static let deviceKey = "device_id"
    let kind: ProviderKind
    var http: any HTTPClient = URLSessionHTTPClient()

    static func authURL(_ endpoint: String, for kind: ProviderKind) -> URL {
        URL(string: "https://auth.\(kind.kimiDomain)/api/oauth/\(endpoint)")!
    }

    func login(prompt: @Sendable (LoginPrompt) async -> Void, pastedCode: AsyncStream<String>) async throws -> (label: String, credential: AccountCredential) {
        let deviceID = UUID().uuidString.lowercased()
        let token = try await deviceAuthorization(
            provider: kind.displayName,
            startURL: Self.authURL("device_authorization", for: kind),
            tokenURL: Self.authURL("token", for: kind),
            clientID: Self.clientID,
            scopes: nil,
            headers: Self.headers(deviceID: deviceID),
            deniedMessage: "Kimi device sign-in was denied.",
            http: http,
            prompt: prompt
        )
        let claims = ProviderParse.jwtPayload(token.accessToken)
        var extras = [Self.deviceKey: deviceID]
        if let userID = (claims?["user_id"] as? String ?? claims?["sub"] as? String)?.nilIfEmpty {
            extras[OAuthTokens.identityKey] = "\(kind.rawValue):\(userID)"
        }
        return (kind.displayName, .oauth(token.tokens(extras: extras)))
    }

    static func headers(deviceID: String) -> [String: String] {
        ["User-Agent": "OpenUsage", "X-Msh-Platform": "kimi_cli", "X-Msh-Device-Id": deviceID]
    }

    /// Kimi rotates the refresh token on every renewal, and answers a spent or revoked one with 401 or 403.
    static func refresh(_ kind: ProviderKind, deviceID: String) -> @Sendable (String, any HTTPClient, Date) async throws -> OAuthGrant {
        { refreshToken, http, now in
            let response = try await http.postForm(authURL("token", for: kind), [
                "client_id": clientID,
                "grant_type": "refresh_token",
                "refresh_token": refreshToken
            ], headers: headers(deviceID: deviceID))
            if ProviderError.isAuthFailure(response) { throw ProviderError.signInExpired(kind) }
            return try OAuthTokenResponse(renewal: response, kind: kind).grant(now: now)
        }
    }
}
