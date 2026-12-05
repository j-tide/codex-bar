import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct AccountCardTests {
    @Test func codexSuppliesPlanWindowsAndAvailableActions() {
        var invoked: [String] = []
        func card(_ account: TokenAccount) -> AccountCard {
            .codex(account: account, isActive: account.isActive, now: .now, isRefreshing: false,
                   onActivate: { invoked.append("switch") }, onRefresh: { invoked.append("refresh") },
                   onReauth: { invoked.append("reauth") }, onDelete: { invoked.append("delete") })
        }
        var plusAccount = TokenAccount(email: "plus@example.test", accountId: "plus", planType: "plus", fiveHourUsedPercent: 34)
        let plus = card(plusAccount)
        #expect(plus.quotas.flatMap(\.readings).compactMap(\.label) == ["5h", "7d"])
        #expect(plus.validity == nil)
        let now = Date.now
        plusAccount.subscriptionBilling = .init(activeUntil: nil, willRenew: true, checkedAt: now)
        #expect(card(plusAccount).validity == nil)
        plusAccount.subscriptionBilling = .init(activeUntil: now.addingTimeInterval(86_400), willRenew: true, checkedAt: now)
        let validity = card(plusAccount).validity
        #expect(validity != nil && validity?.edit == nil)
        plus.actions.activate?()
        plus.actions.refresh?()
        let pro = card(.init(email: "pro@example.test", accountId: "pro", planType: "pro", tokenExpired: true))
        #expect(pro.quotas.flatMap(\.readings).compactMap(\.label) == ["7d"])
        #expect(pro.issue == .expired && pro.actions.activate == nil)
        pro.actions.reauthorize?()
        pro.actions.delete()
        #expect(invoked == ["switch", "refresh", "reauth", "delete"])
    }

    @Test func antigravityMapsGroupedAndLegacyQuotasToTheSameCardReadings() throws {
        let group = AntigravityQuota.Group(displayName: "Gemini", buckets: [
            .init(id: "gemini-weekly", window: "weekly", remainingFraction: 0.25, resetTime: nil),
            .init(id: "gemini-5h", window: "5h", remainingFraction: 0.5, resetTime: "2026-12-05T08:00:00Z")
        ])
        var pinned: String?
        let sections = AntigravityQuota.DisplayRows.groups([group]).cardSections(pinnedGroup: "3p") { pinned = $0 }
        let section = try #require(sections.first)
        #expect(section.readings.compactMap(\.label) == ["5h", "7d"])
        #expect(section.readings.compactMap(\.usedPercent) == [50, 75])
        #expect(section.readings.first?.resetAt == group.buckets.last?.resetDate)
        let pin = try #require(section.pin)
        #expect(!pin.isSelected)
        pin.select()
        #expect(pinned == "gemini")
        let models = AntigravityQuota.DisplayRows.models([.init(name: "Model", percentage: 80, resetTime: nil)])
        let legacy = try #require(models.cardSections(pinnedGroup: "") { _ in }.first)
        #expect(legacy.pin == nil && legacy.readings.first?.usedPercent == 20)
    }
}
