import Foundation

@MainActor
final class WhamService {
    static let shared = WhamService()

    private let api: WhamAPI
    private let now: () -> Date
    private let credentialRefreshService: RefreshService?
    private let unauthorizedRetryDelayNanoseconds: UInt64
    private var profileRetryAfter: [FlightKey: Date] = [:]
    private var subscriptionRetryAfter: [FlightKey: Date] = [:]
    private var flights: [FlightKey: Task<Void, Never>] = [:]
    private var unauthorizedSince: [FlightKey: Date] = [:]
    private let freshCredentialGrace: TimeInterval = 2 * 60
    private let repeatedUnauthorizedWindow: TimeInterval = 15

    private struct FlightKey: Hashable {
        let accountKey: AccountKey
        let revision: CredentialRevision
    }

    convenience init() {
        self.init(
            httpClient: URLSessionHTTPDataClient(),
            credentialRefreshService: RefreshService.shared
        )
    }

    init(
        httpClient: HTTPDataClient,
        now: @escaping () -> Date = Date.init,
        credentialRefreshService: RefreshService? = nil,
        unauthorizedRetryDelayNanoseconds: UInt64 = 900_000_000
    ) {
        api = WhamAPI(httpClient: httpClient, now: now)
        self.now = now
        self.credentialRefreshService = credentialRefreshService
        self.unauthorizedRetryDelayNanoseconds = unauthorizedRetryDelayNanoseconds
    }

    /// 刷新单个账号的用量、组织名和重置机会
    func refreshOne(key: AccountKey, store: TokenStore, forceSubscriptionRefresh: Bool = false) async {
        guard let snapshot = store.snapshot(for: key) else { return }
        let flightKey = FlightKey(accountKey: key, revision: snapshot.revision)
        if let existing = flights[flightKey] {
            await existing.value
            return
        }

        let staleKeys = flights.keys.filter {
            $0.accountKey == key && $0.revision != snapshot.revision
        }
        for staleKey in staleKeys {
            flights.removeValue(forKey: staleKey)?.cancel()
        }

        let task = Task { [self] in
            async let profile: Void = refreshProfile(snapshot: snapshot, store: store)
            async let billing: Void = refreshSubscription(snapshot: snapshot, store: store, force: forceSubscriptionRefresh)
            await performRefresh(snapshot: snapshot, store: store)
            await profile
            await billing
        }
        flights[flightKey] = task
        await task.value
        flights[flightKey] = nil
    }

    /// The billing endpoint is optional: 401/403 (including Cloudflare challenges),
    /// transport failures and malformed responses never affect account availability.
    private func refreshSubscription(snapshot: CredentialSnapshot, store: TokenStore, force: Bool) async {
        guard store.account(for: snapshot.key)?.planType.lowercased() != "free" else { return }
        let key = FlightKey(accountKey: snapshot.key, revision: snapshot.revision)
        if !force {
            if let retryAt = subscriptionRetryAfter[key], now() < retryAt { return }
            if let account = store.account(for: snapshot.key), !account.subscriptionRefreshFailed,
               let checkedAt = account.subscriptionBilling?.checkedAt,
               now().timeIntervalSince(checkedAt) < 3600 { return }
        }
        subscriptionRetryAfter = subscriptionRetryAfter.filter { $0.value > now() }
        subscriptionRetryAfter[key] = now().addingTimeInterval(300)
        let billing = try? await api.fetchSubscription(snapshot: snapshot)
        guard !Task.isCancelled else { return }
        if store.applySubscriptionBilling(billing, to: snapshot.key, ifCurrent: snapshot.revision) == .applied,
           billing != nil { subscriptionRetryAfter[key] = nil }
    }

    /// A separate, optional read: profile failure never invalidates credentials or
    /// blocks quota publication. Cache successes for an hour and retry failures slowly.
    private func refreshProfile(snapshot: CredentialSnapshot, store: TokenStore) async {
        let key = FlightKey(accountKey: snapshot.key, revision: snapshot.revision)
        if let checkedAt = store.account(for: snapshot.key)?.codexProfile?.checkedAt,
           now().timeIntervalSince(checkedAt) < 3600 { return }
        if let retryAt = profileRetryAfter[key], now() < retryAt { return }
        profileRetryAfter = profileRetryAfter.filter { $0.value > now() }
        profileRetryAfter[key] = now().addingTimeInterval(300)
        guard let profile = try? await api.fetchProfile(snapshot: snapshot),
              !Task.isCancelled else { return }
        if store.applyProfile(profile, to: snapshot.key, ifCurrent: snapshot.revision) == .applied {
            profileRetryAfter[key] = nil
        }
    }

    private func performRefresh(
        snapshot: CredentialSnapshot,
        store: TokenStore,
        remainingGenerationRetries: Int = 1
    ) async {
        do {
            async let usageResult = self.fetchUsageConfirmingUnauthorized(
                snapshot: snapshot,
                store: store
            )
            async let orgName = api.fetchOrgName(snapshot: snapshot)
            async let resetCredits = try? api.fetchResetCredits(snapshot: snapshot)
            let (result, name, credits) = try await (usageResult, orgName, resetCredits)
            let merged = result.merging(resetCredits: credits)
            let checkedAt = now()
            let liveSnapshot: CodexLiveQuotaSnapshot?
            if snapshot.isActive, let weeklyResetAt = merged.weeklyResetAt {
                liveSnapshot = await CodexLiveQuotaStore.shared.latestSnapshot(
                    matchingResetAt: weeklyResetAt,
                    planType: merged.planType,
                    now: checkedAt
                )
            } else {
                liveSnapshot = nil
            }
            let weeklyUsedPercent = CodexLiveQuotaResolver.resolvedUsedPercent(
                whamUsedPercent: merged.weeklyUsedPercent,
                whamResetAt: merged.weeklyResetAt,
                whamPlanType: merged.planType,
                liveSnapshot: liveSnapshot,
                now: checkedAt
            )
            let fiveHourUsedPercent: Double?
            if let whamFiveHourUsedPercent = merged.fiveHourUsedPercent {
                let fiveHourLiveSnapshot: CodexLiveQuotaSnapshot?
                if snapshot.isActive, let fiveHourResetAt = merged.fiveHourResetAt {
                    fiveHourLiveSnapshot = await CodexLiveQuotaStore.shared.latestSnapshot(
                        matchingResetAt: fiveHourResetAt,
                        planType: merged.planType,
                        now: checkedAt
                    )
                } else {
                    fiveHourLiveSnapshot = nil
                }
                fiveHourUsedPercent = CodexLiveQuotaResolver.resolvedUsedPercent(
                    whamUsedPercent: whamFiveHourUsedPercent,
                    whamResetAt: merged.fiveHourResetAt,
                    whamPlanType: merged.planType,
                    liveSnapshot: fiveHourLiveSnapshot,
                    now: checkedAt
                )
            } else {
                fiveHourUsedPercent = nil
            }
            let patch = AccountUsagePatch(
                planType: merged.planType,
                fiveHourUsedPercent: fiveHourUsedPercent,
                fiveHourResetAt: merged.fiveHourResetAt,
                weeklyUsedPercent: weeklyUsedPercent,
                weeklyResetAt: merged.weeklyResetAt,
                resetCreditsAvailableCount: merged.rateLimitResetCreditsAvailableCount,
                resetCreditsExpiresAt: merged.rateLimitResetCreditsExpiresAt,
                organizationName: name,
                checkedAt: checkedAt
            )
            clearUnauthorizedConfirmations(for: snapshot.key)
            _ = store.applyUsagePatch(patch, to: snapshot.key, ifCurrent: snapshot.revision)
        } catch WhamError.deactivatedWorkspace {
            // 402 is a workspace-level state. Preserve the last known account/quota state.
        } catch WhamError.forbidden {
            _ = store.markSuspended(snapshot.key, ifCurrent: snapshot.revision)
        } catch WhamError.superseded {
            await retryCurrentGeneration(
                after: snapshot,
                store: store,
                remainingRetries: remainingGenerationRetries
            )
        } catch WhamError.unauthorized {
            // Codex may have atomically rotated auth.json while this request was in flight.
            // Reconcile the active authority first; if it is a newer generation, the CAS below
            // becomes stale and cannot persist a false "expired" state over valid credentials.
            if snapshot.isActive {
                _ = store.syncActiveCredentialsFromAuthFile()
            }
            guard let current = store.snapshot(for: snapshot.key) else { return }
            guard current.revision == snapshot.revision else {
                await retryCurrentGeneration(
                    after: snapshot,
                    store: store,
                    remainingRetries: remainingGenerationRetries
                )
                return
            }

            if !current.isActive,
               let account = store.account(for: snapshot.key),
               let credentialRefreshService,
               credentialRefreshService.canRefreshWithoutUserInteraction(account) {
                switch await credentialRefreshService.refreshAndPersist(
                    key: snapshot.key,
                    store: store
                ) {
                case .refreshed, .superseded:
                    await retryCurrentGeneration(
                        after: snapshot,
                        store: store,
                        remainingRetries: remainingGenerationRetries
                    )
                case .needsReauthorization:
                    // The token endpoint definitively rejected the refresh credential and the
                    // refresh service already persisted that state.
                    clearUnauthorizedConfirmations(for: snapshot.key)
                case .transientFailure, .missing:
                    // WHAM alone is not authoritative enough to discard a refresh credential.
                    break
                }
                return
            }

            if shouldPersistUnauthorized(snapshot) {
                _ = store.markTokenExpired(snapshot.key, ifCurrent: snapshot.revision)
            } else if let account = store.account(for: snapshot.key),
                      account.isActive,
                      account.tokenExpired,
                      !account.authorizationInvalidConfirmed {
                // Older releases persisted the first WHAM 401. Treat that legacy flag as
                // unconfirmed once, while keeping invalid states confirmed by this release
                // stable across app restarts and auth-directory noise.
                _ = store.clearTokenExpired(snapshot.key, ifCurrent: snapshot.revision)
            }
        } catch {
            // 静默失败，保留上次数据
        }
    }

    private func retryCurrentGeneration(
        after snapshot: CredentialSnapshot,
        store: TokenStore,
        remainingRetries: Int
    ) async {
        guard remainingRetries > 0,
              let current = store.snapshot(for: snapshot.key),
              current.revision != snapshot.revision else { return }
        await performRefresh(
            snapshot: current,
            store: store,
            remainingGenerationRetries: remainingRetries - 1
        )
    }

    private func shouldPersistUnauthorized(_ snapshot: CredentialSnapshot) -> Bool {
        let currentTime = now()
        if let expiresAt = tokenDateClaim("exp", in: snapshot.accessToken),
           expiresAt <= currentTime {
            clearUnauthorizedConfirmations(for: snapshot.key)
            return true
        }

        let flightKey = FlightKey(accountKey: snapshot.key, revision: snapshot.revision)
        if unauthorizedSince[flightKey] == nil {
            unauthorizedSince[flightKey] = currentTime
        }
        if isFreshCredential(snapshot, at: currentTime) {
            return false
        }
        guard let firstFailure = unauthorizedSince[flightKey] else { return false }
        return currentTime.timeIntervalSince(firstFailure) >= repeatedUnauthorizedWindow
    }

    private func clearUnauthorizedConfirmations(for key: AccountKey) {
        unauthorizedSince = unauthorizedSince.filter { $0.key.accountKey != key }
    }

    private func isFreshCredential(_ snapshot: CredentialSnapshot, at date: Date? = nil) -> Bool {
        guard let issuedAt = tokenDateClaim("iat", in: snapshot.accessToken)
            ?? tokenDateClaim("nbf", in: snapshot.accessToken) else { return false }
        return (date ?? now()).timeIntervalSince(issuedAt) < freshCredentialGrace
    }

    private func tokenDateClaim(_ name: String, in token: String) -> Date? {
        let value = AccountBuilder.decodeJWT(token)[name]
        let seconds: Double?
        if let double = value as? Double {
            seconds = double
        } else if let number = value as? NSNumber {
            seconds = number.doubleValue
        } else if let string = value as? String {
            seconds = Double(string)
        } else {
            seconds = nil
        }
        return seconds.map { Date(timeIntervalSince1970: $0) }
    }

    /// A single usage 401 is not enough to persist a reauthorization state. Fresh OAuth
    /// credentials and auth.json rotations can briefly race the usage service. Reconcile the
    /// active authority, then confirm once after a short delay using the same generation.
    private func fetchUsageConfirmingUnauthorized(
        snapshot: CredentialSnapshot,
        store: TokenStore
    ) async throws -> WhamUsageResult {
        do {
            return try await api.fetchUsage(snapshot: snapshot)
        } catch WhamError.unauthorized {
            if snapshot.isActive {
                _ = store.syncActiveCredentialsFromAuthFile()
            }
            guard store.snapshot(for: snapshot.key)?.revision == snapshot.revision else {
                throw WhamError.superseded
            }

            if unauthorizedRetryDelayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: unauthorizedRetryDelayNanoseconds)
            }
            guard !Task.isCancelled else { throw WhamError.superseded }
            if snapshot.isActive {
                _ = store.syncActiveCredentialsFromAuthFile()
            }
            guard store.snapshot(for: snapshot.key)?.revision == snapshot.revision else {
                throw WhamError.superseded
            }
            return try await api.fetchUsage(snapshot: snapshot)
        }
    }

    /// 批量刷新 store 中所有账号的用量、组织名和重置机会
    func refreshAll(store: TokenStore, forceSubscriptionRefresh: Bool = false) async {
        await withTaskGroup(of: Void.self) { group in
            for key in store.accountKeys() {
                group.addTask {
                    await self.refreshOne(key: key, store: store, forceSubscriptionRefresh: forceSubscriptionRefresh)
                }
            }
        }
    }
}
