import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct AntigravityPlanTests {
    @Test func resolvesBothUltraMultipliersAndProForAccountBadges() {
        let cases: [(String?, String?, AntigravityPlan)] = [
            ("g1-ultra-tier", "ULTRA", .ultra20x),
            ("g1-ultra-lite-tier", "Google AI Ultra", .ultra5x),
            ("g1-pro-tier", "ULTRA", .pro),
            (nil, "Google AI Ultra (5×)", .ultra5x),
            (nil, "Ultra 20X", .ultra20x),
            (nil, "g1-ultra-lite-tier", .ultra5x),
            (nil, "Google AI Pro", .pro),
            ("Ultra", "Google AI Ultra (5x)", .ultra5x),
            ("new-paid-id", "Google AI Ultra", .ultra),
        ]
        for (id, name, expected) in cases {
            #expect(AntigravityPlan.resolve(rawTier: id, name: name) == expected)
        }
        #expect(AntigravityPlan.resolve(rawTier: "unknown-id", name: nil) == nil)
        #expect([AntigravityPlan.ultra20x, .ultra5x, .pro].map { AccountPlanBadge(antigravity: $0).title } == ["ULTRA 20x", "ULTRA 5x", "PRO"])
    }

    @Test func quotaWithoutAPlanRetainsTheTierAndNewerExplicitChangesWin() throws {
        let identity = try #require(AntigravityLoginIdentity("account@example.test"))
        func reading(_ time: Int64, _ plan: String?, cached: Bool = false) -> AntigravityQuota {
            .init(groups: nil, models: [.init(name: "Gemini", percentage: 76, resetTime: nil)],
                  lastUpdated: time, subscriptionTier: plan, isForbidden: false, source: cached ? .imported : nil)
        }
        // Start with a pre-upgrade entry whose only plan is inside a quota snapshot.
        var account = AntigravityAccount(identity: identity, lastSeen: .now, quota: reading(100, "g1-ultra-lite-tier"))
        account.apply(reading(102, nil))
        account.apply(reading(103, "Google AI Ultra"))
        #expect(account.displayPlan == .ultra5x && account.quota?.lastUpdated == 103)
        account.apply(reading(101, "PRO", cached: true))
        #expect(account.displayPlan == .ultra5x && account.quota?.lastUpdated == 103)
        account.apply(reading(104, "PRO", cached: true))
        #expect(account.displayPlan == .pro && account.quota?.source == .imported)
        account.apply(reading(104, "ULTRA 20x"))
        account.apply(reading(104, "PRO", cached: true))
        #expect(account.displayPlan == .ultra20x && account.quota?.source == nil)
        account.apply(.init(groups: nil, models: nil, lastUpdated: 105, subscriptionTier: "PRO", isForbidden: nil))
        #expect(account.displayPlan == .pro && account.quota?.lastUpdated == 104)
    }

    @Test func anExportCanCarryDatedQuotasButCannotChooseTheCurrentAccount() throws {
        let rows: [[String: Any]] = [
            ("twenty", "g1-ultra-tier"), ("five", "g1-ultra-lite-tier"), ("pro", "g1-pro-tier")
        ].map { name, tier in
            ["email": name + "@example.test", "refresh_token": "discard-on-import", "is_active": true,
             "quota": ["last_updated": 1000, "raw_tier": tier, "subscription_tier": "ULTRA",
                       "models": [["name": "Gemini", "percentage": 68]]]]
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let store = AntigravityStore(library: AntigravityAccountLibrary(file: file), now: { Date(timeIntervalSince1970: 1200) })
        let data = try JSONSerialization.data(withJSONObject: rows)
        #expect(try store.importAccounts(data) == 3)
        #expect(try store.importAccounts(data) == 0)
        #expect(store.accounts.map(\.displayPlan) == [.ultra20x, .ultra5x, .pro])
        #expect(store.orderedAccounts == store.accounts && store.currentAccount == nil)
        #expect(store.accounts.allSatisfy { $0.quota?.source == .imported && $0.quota?.observedAt?.timeIntervalSince1970 == 1000 })
        let written = try String(contentsOf: file, encoding: .utf8)
        #expect(!written.contains("discard-on-import") && !written.contains("refresh_token"))
        let olderFormat = written.replacingOccurrences(of: "\"imported\"", with: "\"toolsCache\"")
        try Data(olderFormat.utf8).write(to: file)
        #expect(AntigravityAccountLibrary(file: file).entries == store.accounts)
    }
}
