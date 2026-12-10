import Foundation

/// Kimi Code's device sign-in, under the Kimi CLI's own public client. Every call names a device, so each
/// account draws its own random id at sign-in and keeps it for renewals.
struct KimiLogin: ProviderLogin {
    static let clientID = "17e5f671-d194-4dfb-9706-5516cb48c098"
    static let deviceURL = URL(string: "https://auth.kimi.com/api/oauth/device_authorization")!
    static let tokenURL = URL(string: "https://auth.kimi.com/api/oauth/token")!
    static let deviceKey = "device_id"
    var http: any HTTPClient = URLSessionHTTPClient()

    func login(prompt: @Sendable (LoginPrompt) async -> Void, pastedCode: AsyncStream<String>) async throws -> (label: String, credential: AccountCredential) {
        let deviceID = UUID().uuidString.lowercased()
        let token = try await deviceAuthorization(
            provider: "Kimi",
            startURL: Self.deviceURL,
            tokenURL: Self.tokenURL,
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
            extras[OAuthTokens.identityKey] = "kimi:\(userID)"
        }
        return (ProviderKind.kimi.displayName, .oauth(token.tokens(extras: extras)))
    }

    static func headers(deviceID: String) -> [String: String] {
        ["User-Agent": "OpenUsage", "X-Msh-Platform": "kimi_cli", "X-Msh-Device-Id": deviceID]
    }

    /// Kimi rotates the refresh token on every renewal, and answers a spent or revoked one with 401 or 403.
    static func refresh(deviceID: String) -> @Sendable (String, any HTTPClient, Date) async throws -> OAuthGrant {
        { refreshToken, http, now in
            let response = try await LoginHTTP.postForm(tokenURL, fields: [
                "client_id": clientID,
                "grant_type": "refresh_token",
                "refresh_token": refreshToken
            ], using: http, headers: headers(deviceID: deviceID))
            if ProviderError.isAuthFailure(response) { throw ProviderError.signInExpired(.kimi) }
            return try OAuthTokenResponse(renewal: response, kind: .kimi).grant(now: now)
        }
    }
}
