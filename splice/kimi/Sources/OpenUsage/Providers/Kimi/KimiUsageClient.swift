import Foundation

struct KimiUsageClient: Sendable {
    static let usageURL = URL(string: "https://api.kimi.com/coding/v1/usages")!

    var http: any HTTPClient

    func fetchUsage(accessToken: String) async throws -> HTTPResponse {
        try await http.send(HTTPRequest(
            method: "GET",
            url: Self.usageURL,
            headers: ["Authorization": "Bearer \(accessToken)", "Accept": "application/json", "User-Agent": "OpenUsage"],
            timeout: 15
        ))
    }
}

extension AccountProviderRuntime {
    func refreshKimi(_ credential: AccountCredential) async throws -> ProviderUsage {
        guard case .oauth(let tokens) = credential, let deviceID = tokens.extras[KimiLogin.deviceKey] else {
            throw ProviderError.invalidResponse
        }
        let client = KimiUsageClient(http: http)
        let (_, response) = try await authorizedRead(credential, grant: KimiLogin.refresh(deviceID: deviceID)) { tokens in
            try await client.fetchUsage(accessToken: tokens.accessToken)
        }
        try ProviderError.requireSuccess(response, kind: .kimi)
        return try KimiUsageMapper.map(response.body)
    }
}
