import Foundation
import Testing
@testable import codexAppBar

private actor StubCloudQuotaClient: AntigravityAccountQuotaClient {
    enum Behavior {
        case quota(remaining: Double, tier: String)
        case invalidGrant
    }

    private var behaviors: [String: Behavior] = [:]
    private(set) var fetchedEmails: [String] = []

    func set(_ behavior: Behavior, for email: String) {
        behaviors[email] = behavior
    }

    func fetchQuota(credentials: AntigravityCredentials, config: AntigravityOAuthConfig,
                    sampled: Date) async throws -> AntigravityCloudQuotaResponse {
        fetchedEmails.append(credentials.email)
        switch behaviors[credentials.email] ?? .quota(remaining: 0.75, tier: "g1-pro-tier") {
        case .invalidGrant:
            throw AntigravityCloudQuotaError.invalidRefreshToken
        case .quota(let remaining, let tier):
            let quota = AntigravityQuota(
                groups: [
                    .init(displayName: "Gemini", buckets: [.init(id: "gemini-5h", window: "5h", remainingFraction: remaining, resetTime: sampled.addingTimeInterval(3600).ISO8601Format())]),
                ],
                models: nil,
                lastUpdated: Int64(sampled.timeIntervalSince1970),
                subscriptionTier: "PRO",
                isForbidden: false,
                rawTier: tier
            )
            return AntigravityCloudQuotaResponse(
                observation: AntigravityQuotaObservation(email: credentials.email, sampled: sampled, quota: quota),
                accessToken: "fresh-access-\(credentials.email)",
                accessTokenExpiresAt: sampled.addingTimeInterval(3600),
                projectId: "proj-\(credentials.email)"
            )
        }
    }
}

private struct FailingNativeQuotaSource: AntigravityQuotaSource {
    func read(expected: AntigravityLoginIdentity?, openDesktop: Bool) async throws -> AntigravityQuotaObservation {
        throw AntigravityQuotaReadError.missingCLI
    }
}

@MainActor
struct AntigravityCloudQuotaTests {
    @Test func parsesCloudCodeModelsAndHandlesProto3OmittedZeroFraction() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let fiveHourReset = now.addingTimeInterval(3600).ISO8601Format()
        let weeklyReset = now.addingTimeInterval(5 * 86400).ISO8601Format()
        let payload: [String: Any] = [
            "models": [
                "gemini-4-neon": [
                    "displayName": "Gemini 4 Neon",
                    "quotaInfo": ["remainingFraction": 0.62, "resetTime": fiveHourReset],
                ],
                "gemini-4-argon": [
                    "displayName": "Gemini 4 Argon",
                    // Proto3 omits remainingFraction when 0.
                    "quotaInfo": ["resetTime": weeklyReset],
                ],
                "claude-sonnet-4": [
                    "displayName": "Claude Sonnet 4",
                    "quotaInfo": ["remainingFraction": 0.85, "resetTime": fiveHourReset],
                ],
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let quota = try AntigravityCloudQuotaClient.parseAvailableModels(
            data, sampled: now, rawTier: "g1-ultra-tier", subscriptionTier: "ULTRA"
        )
        #expect(quota.plan == .ultra20x)
        #expect(quota.groups?.count == 2)
        let gemini = try #require(quota.groups?.first(where: { $0.id == "gemini" }))
        #expect(gemini.buckets.first(where: { $0.window == "5h" })?.remaining == 62)
        #expect(gemini.buckets.first(where: { $0.window == "weekly" })?.remaining == 0)
        let thirdParty = try #require(quota.groups?.first(where: { $0.id == "3p" }))
        #expect(thirdParty.buckets.first?.remaining == 85)
    }

    @Test func storeRefreshesBackupAccountWithoutMismatchedAccountAndMarksInvalidGrantExpired() async throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let alpha = try #require(AntigravityLoginIdentity("alpha@example.test"))
        let beta = try #require(AntigravityLoginIdentity("beta@example.test"))
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(alpha, at: now)
        let _ = try library.commitOAuthAccount(
            AntigravityOAuthTokens(email: beta.email, accessToken: "acc-b", refreshToken: "ref-b", idToken: "", expiresAt: nil),
            at: now
        )

        let cloud = StubCloudQuotaClient()
        await cloud.set(.quota(remaining: 0.42, tier: "g1-ultra-lite-tier"), for: beta.email)
        let store = AntigravityStore(
            library: library,
            desktop: TestAntigravityDesktop(.signedIn(alpha)),
            quotaSource: FailingNativeQuotaSource(),
            cloudClient: cloud,
            oauthConfig: { AntigravityOAuthConfig(clientId: "cid", clientSecret: "csec") },
            now: { now }
        )

        await store.checkDesktop(interactive: false)
        #expect(store.currentAccount?.identity == alpha)
        await store.refreshAccount(beta)
        #expect(store.quotaProblem == nil)
        #expect(store.currentAccount?.identity == alpha)
        #expect(store.accounts.first(where: { $0.identity == beta })?.quota?.minimumRemaining == 42)
        #expect(store.accounts.first(where: { $0.identity == beta })?.displayPlan == .ultra5x)
        #expect(library.credentials(for: beta)?.projectId == "proj-beta@example.test")

        await cloud.set(.invalidGrant, for: beta.email)
        await store.refreshAccount(beta)
        #expect(store.isTokenExpired(for: beta))
        #expect(store.quotaProblem != nil)
    }

    @Test func globalRefreshConcurrentlyUpdatesAllCredentialedAccounts() async throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let library = AntigravityAccountLibrary(file: nil)
        let one = try library.commitOAuthAccount(
            AntigravityOAuthTokens(email: "one@example.test", accessToken: "a1", refreshToken: "r1", idToken: "", expiresAt: nil),
            at: now
        )
        let two = try library.commitOAuthAccount(
            AntigravityOAuthTokens(email: "two@example.test", accessToken: "a2", refreshToken: "r2", idToken: "", expiresAt: nil),
            at: now
        )
        let cloud = StubCloudQuotaClient()
        await cloud.set(.quota(remaining: 0.9, tier: "g1-pro-tier"), for: one.email)
        await cloud.set(.quota(remaining: 0.25, tier: "g1-plus-tier"), for: two.email)
        let store = AntigravityStore(
            library: library,
            desktop: TestAntigravityDesktop(.signedOut),
            quotaSource: FailingNativeQuotaSource(),
            cloudClient: cloud,
            oauthConfig: { AntigravityOAuthConfig(clientId: "cid", clientSecret: "csec") },
            now: { now }
        )

        await store.refresh(force: true)
        #expect(store.accounts.first(where: { $0.identity == one })?.quota?.minimumRemaining == 90)
        #expect(store.accounts.first(where: { $0.identity == two })?.quota?.minimumRemaining == 25)
        #expect(store.backupAccounts.map(\.identity) == [one, two])
    }
}
