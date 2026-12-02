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
                  lastUpdated: time, subscriptionTier: plan, isForbidden: false, source: cached ? .toolsCache : nil)
        }
        // Start with a pre-upgrade entry whose only plan is inside a quota snapshot.
        var account = AntigravityAccount(identity: identity, lastSeen: .now, quota: reading(100, "g1-ultra-lite-tier"))
        account.apply(reading(102, nil))
        account.apply(reading(103, "Google AI Ultra"))
        #expect(account.displayPlan == .ultra5x && account.quota?.lastUpdated == 103)
        account.apply(reading(101, "PRO", cached: true))
        #expect(account.displayPlan == .ultra5x && account.quota?.lastUpdated == 103)
        account.apply(reading(104, "PRO", cached: true))
        #expect(account.displayPlan == .pro && account.quota?.source == .toolsCache)
        account.apply(reading(104, "ULTRA 20x"))
        account.apply(reading(104, "PRO", cached: true))
        #expect(account.displayPlan == .ultra20x && account.quota?.source == nil)
        account.apply(.init(groups: nil, models: nil, lastUpdated: 105, subscriptionTier: "PRO", isForbidden: nil))
        #expect(account.displayPlan == .pro && account.quota?.lastUpdated == 104)
    }

    @Test func importsAndEnrichesExistingAccountsWithoutDesktopAccess() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("accounts")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let libraryFile = root.appendingPathComponent("library.json")
        let library = AntigravityAccountLibrary(file: libraryFile)
        let saved = try #require(AntigravityLoginIdentity("twenty@example.test"))
        try library.remember(saved, at: .now)
        let names = ["twenty", "five", "pro", "mismatch", "unlisted", "duplicate", "badpath", "future"]
        let tiers = ["g1-ultra-tier", "g1-ultra-lite-tier", "g1-pro-tier"]
        var index: [[String: String]] = []
        for (i, name) in names.enumerated() {
            let id = UUID().uuidString.lowercased()
            let address = name + "@example.test"
            index.append(["id": name == "badpath" ? "../" + id : id, "email": address])
            if name == "duplicate" { index.append(["id": UUID().uuidString, "email": address]) }
            let record: [String: Any] = [
                "id": id, "email": name == "mismatch" ? "wrong@example.test" : address.uppercased(),
                "token": ["refresh_token": "fixture-private"],
                "quota": ["raw_tier": tiers[i % tiers.count], "subscription_tier": "ULTRA",
                          "last_updated": name == "future" ? 1800 : 1000,
                          "quota_groups": [["display_name": "Gemini", "buckets": [
                            ["bucket_id": "gemini-5h", "window": "5h", "remaining_fraction": Double(i) / 10]
                          ]]]]
            ]
            try JSONSerialization.data(withJSONObject: record).write(to: directory.appendingPathComponent(id + ".json"))
        }
        let indexURL = root.appendingPathComponent("accounts.json")
        let toolsCurrentID = try #require(index[2]["id"])
        try JSONSerialization.data(withJSONObject: ["accounts": index, "current_account_id": toolsCurrentID]).write(to: indexURL)
        let cache = AntigravityToolsQuotaCache(root: root)
        let desktop = TestAntigravityDesktop(.unavailable)
        await desktop.setObservationError(.accessibility)
        let store = AntigravityStore(library: library, desktop: desktop, toolsCache: cache, now: { Date(timeIntervalSince1970: 1200) })
        await store.refresh()
        #expect(store.accounts.map(\.displayPlan) == [.ultra20x])
        #expect(store.verified == nil && store.needsAccessibilityPermission && store.toolsSelection == nil)
        #expect(store.accountForInspection()?.identity == saved)

        let exported = names.filter { $0 != "unlisted" }.map { ["email": $0 + "@example.test", "refresh_token": "fixture-private"] }
        let data = try JSONSerialization.data(withJSONObject: exported)
        #expect(try await store.importToolsAccounts(data) == exported.count - 1)
        #expect(try await store.importToolsAccounts(data) == 0)
        #expect(store.accounts.map(\.displayPlan) == [.ultra20x, .ultra5x, .pro, nil, nil, nil, nil])
        #expect(store.accounts.prefix(3).compactMap { $0.quota?.groups?.first?.buckets.first?.remaining } == [0, 10, 20])
        #expect(store.accounts.prefix(3).allSatisfy { $0.quota?.source == .toolsCache && $0.quota?.lastUpdated == 1000 })
        #expect(store.verified == nil && store.toolsSelection?.email == "pro@example.test")
        #expect(store.accountForInspection()?.email == "pro@example.test")
        #expect(store.accountForInspection("missing@example.test")?.email == "pro@example.test")
        #expect(store.accountForInspection("five@example.test")?.email == "five@example.test")
        await desktop.setObservationError(nil)
        await desktop.show(.signedIn(saved))
        await store.checkDesktop(interactive: false)
        #expect(store.currentAccount?.identity == saved && store.accountForInspection()?.identity == saved)
        #expect(store.accountForInspection("five@example.test")?.email == "five@example.test")
        await desktop.setObservationError(.accessibility)
        try FileManager.default.removeItem(at: indexURL)
        await store.refresh(force: true)
        #expect(store.toolsSelection == nil && store.currentAccount == nil && store.accountForInspection()?.identity == saved)
        #expect(AntigravityAccountLibrary(file: libraryFile).entries == store.accounts)
        let persisted = try String(contentsOf: libraryFile, encoding: .utf8)
        #expect(!persisted.contains("fixture-private") && !persisted.contains("refresh_token"))
    }
}
