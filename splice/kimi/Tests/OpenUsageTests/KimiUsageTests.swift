import Foundation
import XCTest
@testable import OpenUsage

private let bothShapes = #"""
{"user":{"membership":{"level":"LEVEL_INTERMEDIATE"}},
 "usage":{"limit":"2048","used":"1024","resetTime":"2026-12-09T15:23:13.716839300Z"},
 "limits":[{"window":{"duration":300,"timeUnit":"TIME_UNIT_MINUTE"},
            "detail":{"limit":"200","remaining":"50","resetTime":"2026-12-04T13:33:02.717479433Z"}}],
 "usages":{"limit_7d":{"used_ratio":0.1,"reset_time":"2026-12-09T15:23:14Z"},
           "limit_month_total":{"used_ratio":0.25,"reset_time":"2027-01-01T00:00:00Z"}}}
"""#

private func percents(_ usage: ProviderUsage) -> [String: Double] {
    Dictionary(uniqueKeysWithValues: usage.lines.compactMap { line in
        guard case .progress(let label, let used, _, _, _, _) = line else { return nil }
        return (label, used)
    })
}

final class KimiUsageTests: XCTestCase {
    func testMapsCountAndRatioWindowsAndTakesTheMoreUsedReading() throws {
        let usage = try KimiUsageMapper.map(Data(bothShapes.utf8))

        XCTAssertEqual(usage.plan, "Allegretto")
        XCTAssertEqual(percents(usage), ["Session": 75, "Weekly": 50, "Monthly": 25])
    }

    func testEveryMembershipLevelShowsItsPlanNameAndAnUnlistedOneShowsInWords() throws {
        func plan(_ level: String?) throws -> String? {
            let membership = level.map { #""user":{"membership":{"level":"\#($0)"}},"# } ?? ""
            let body = #"{\#(membership)"usages":{"limit_5h":{"used_ratio":0.1,"reset_time":"2026-12-04T13:33:02Z"}}}"#
            return try KimiUsageMapper.map(Data(body.utf8)).plan
        }

        XCTAssertEqual(try plan("LEVEL_FREE"), "Adagio")
        XCTAssertEqual(try plan("LEVEL_BASIC"), "Moderato")
        XCTAssertEqual(try plan("LEVEL_ADVANCED"), "Allegro")
        XCTAssertEqual(try plan("LEVEL_STANDARD"), "Vivace")
        XCTAssertEqual(try plan("LEVEL_TEAM_PLUS"), "Team Plus")
        XCTAssertNil(try plan("LEVEL_"))
        XCTAssertNil(try plan(nil))
    }

    func testAnAccountWithoutPlanLimitsSaysSoAndAMalformedWindowIsInvalid() {
        XCTAssertThrowsError(try KimiUsageMapper.map(Data(#"{"user":{}}"#.utf8))) { error in
            guard case ProviderError.unavailable = error else { return XCTFail("got \(error)") }
        }
        XCTAssertThrowsError(try KimiUsageMapper.map(Data(#"{"usages":{"limit_5h":{}}}"#.utf8))) { error in
            XCTAssertEqual(error as? ProviderError, .invalidResponse)
        }
    }

    func testEachRegionSignsInOnItsOwnDomainKeepingTheDeviceItUsed() async throws {
        let claims = Data(#"{"user_id":"u-1"}"#.utf8).base64EncodedString()
        for (kind, host) in [(ProviderKind.kimi, "auth.kimi.ai"), (.kimiCN, "auth.kimi.com")] {
            let http = RoutingHTTPClient { request in
                request.url == KimiLogin.authURL("device_authorization", for: kind)
                    ? .json(#"{"device_code":"d","user_code":"ABCD","verification_uri_complete":"https://www.kimi.com/code/authorize_device?user_code=ABCD","expires_in":60,"interval":0}"#)
                    : .json(#"{"access_token":"h.\#(claims).s","refresh_token":"r","expires_in":900}"#)
            }

            let result = try await KimiLogin(kind: kind, http: http).login(prompt: { _ in }, pastedCode: AsyncStream { $0.finish() })

            guard case .oauth(let tokens) = result.credential else { return XCTFail("expected tokens") }
            XCTAssertEqual(result.label, kind.displayName)
            XCTAssertEqual(tokens.refreshToken, "r")
            XCTAssertEqual(tokens.extras[OAuthTokens.identityKey], "\(kind.rawValue):u-1")
            XCTAssertEqual(Set(http.requests.compactMap { $0.url.host }), [host])
            let sent = Set(http.requests.map { $0.headers["X-Msh-Device-Id"] ?? "" })
            XCTAssertEqual(sent, [try XCTUnwrap(tokens.extras[KimiLogin.deviceKey])])
        }
    }

    func testARefusedRenewalIsAnExpiredSignInOfThatRegion() async {
        for kind in [ProviderKind.kimi, .kimiCN] {
            let http = RoutingHTTPClient { _ in .json(#"{"error":"unauthorized"}"#, status: 401) }

            do {
                _ = try await KimiLogin.refresh(kind, deviceID: "d")("r", http, Date())
                XCTFail("expected a refusal")
            } catch {
                XCTAssertEqual(error as? ProviderError, .signInExpired(kind))
            }
            XCTAssertEqual(http.requests.first?.url.host, "auth.\(kind.kimiDomain)")
        }
    }
}
