import Foundation

struct KimiUsageClient: Sendable {
    let kind: ProviderKind
    var http: any HTTPClient

    var usageURL: URL { URL(string: "https://api.\(kind.kimiDomain)/coding/v1/usages")! }

    func fetchUsage(accessToken: String) async throws -> HTTPResponse {
        try await http.send(HTTPRequest(
            method: "GET",
            url: usageURL,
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
        let kind = account.kind
        let client = KimiUsageClient(kind: kind, http: http)
        let (_, response) = try await authorizedRead(credential, grant: KimiLogin.refresh(kind, deviceID: deviceID)) { tokens in
            try await client.fetchUsage(accessToken: tokens.accessToken)
        }
        try ProviderError.requireSuccess(response, kind: kind)
        return try KimiUsageMapper.map(response.body)
    }
}
