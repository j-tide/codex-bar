import Combine
import Foundation

@MainActor
final class AntigravityStore: ObservableObject {
    typealias AccessibilityRetry = @MainActor () async -> Void
    typealias AccessibilityRequest = @MainActor (@escaping AccessibilityRetry) -> Void

    enum Intent: Equatable { case add, activate(AntigravityLoginIdentity) }
    enum Login: Equatable {
        case idle, starting(Intent), waiting(Intent, AntigravityLoginStep), switching(AntigravityLoginIdentity)
        var intent: Intent? {
            switch self {
            case .idle, .switching: nil
            case .starting(let intent), .waiting(let intent, _): intent
            }
        }
    }
    private enum DesktopProblem: Equatable {
        case native(NativeAntigravityError)
        case message(String)

        init(_ error: Error) {
            if let native = error as? NativeAntigravityError { self = .native(native) }
            else { self = .message(error.localizedDescription) }
        }

        var description: String {
            switch self {
            case .native(let error): error.localizedDescription
            case .message(let text): text
            }
        }
    }
    private enum DesktopVerification { case unobserved, pendingSwitch, confirmed }

    static let shared = AntigravityStore()
    @Published private(set) var accounts: [AntigravityAccount]
    @Published private(set) var verified: AntigravityLoginIdentity?
    @Published private(set) var verifiedAt: Date?
    @Published private(set) var login = Login.idle
    @Published private var desktopProblem: DesktopProblem?
    var problem: String? { desktopProblem?.description }
    var needsAccessibilityPermission: Bool { desktopProblem == .native(.accessibility) }
    @Published private(set) var refreshing = false
    @Published private(set) var refreshingAccounts: Set<String> = []
    @Published private(set) var quotaProblem: String?
    @Published private(set) var sendingCode = false
    @Published private(set) var verifyingLogin = false
    @Published private(set) var isImportingRefreshTokens = false
    private let library: AntigravityAccountLibrary
    private let desktop: any AntigravityAccountSurface
    private let quotaSource: any AntigravityQuotaSource
    private let cloudClient: any AntigravityAccountQuotaClient
    private let oauthConfig: @Sendable () -> AntigravityOAuthConfig?
    private let switchWithTools: @MainActor (AntigravityLoginIdentity) async throws -> Void
    private let switchConfirmationTimeout: Duration
    private let now: () -> Date
    private var desktopVerification = DesktopVerification.unobserved
    private var generation = 0
    private var readSequence = 0
    private var startingIdentity: AntigravityLoginIdentity?
    private var sawSignInScreen = false
    private var autoCheckedAfterSignIn = false
    private var lastObservation: AntigravitySessionEvidence?
    private var actionTask: Task<Void, Never>?
    private var poll: Task<Void, Never>?
    private let pollInterval: Duration
    private var lastPassiveRefresh: Date?

    init(library: AntigravityAccountLibrary? = nil,
         desktop: any AntigravityAccountSurface = AntigravityDesktopAccess.shared,
         quotaSource: any AntigravityQuotaSource = AntigravityQuotaReader.shared,
         cloudClient: any AntigravityAccountQuotaClient = AntigravityCloudQuotaClient.shared,
         oauthConfig: @escaping @Sendable () -> AntigravityOAuthConfig? = { AntigravityOAuthConfigStore.load() },
         switchWithTools: @escaping @MainActor (AntigravityLoginIdentity) async throws -> Void = AntigravityToolsSwitch.switchAccount,
         switchConfirmationTimeout: Duration = .seconds(30),
         pollInterval: Duration = .seconds(2), now: @escaping () -> Date = Date.init) {
        let library = library ?? AntigravityAccountLibrary()
        self.library = library
        self.desktop = desktop
        self.quotaSource = quotaSource
        self.cloudClient = cloudClient
        self.oauthConfig = oauthConfig
        self.switchWithTools = switchWithTools
        self.switchConfirmationTimeout = switchConfirmationTimeout
        self.pollInterval = pollInterval
        self.now = now
        accounts = library.entries
    }

    var enabled: Bool { !accounts.isEmpty || login.intent != nil }
    var currentAccount: AntigravityAccount? {
        guard login.intent == nil, let verified else { return nil }
        return accounts.first { $0.identity == verified }
    }
    var fetchedAt: Date? {
        if let current = currentAccount?.quota?.observedAt { return current }
        return accounts.compactMap { $0.quota?.observedAt }.max()
    }

    var orderedAccounts: [AntigravityAccount] {
        guard let currentAccount else { return accounts }
        return [currentAccount] + accounts.filter { $0.identity != currentAccount.identity }
    }

    var backupAccounts: [AntigravityAccount] {
        let activeID = currentAccount?.identity
        return accounts.filter { $0.identity != activeID }.sorted { lhs, rhs in
            let lhsRank = Self.availabilityRank(lhs.quota?.availability ?? .unread)
            let rhsRank = Self.availabilityRank(rhs.quota?.availability ?? .unread)
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            let lhsExpired = isTokenExpired(for: lhs.identity)
            let rhsExpired = isTokenExpired(for: rhs.identity)
            if lhsExpired != rhsExpired { return !lhsExpired }
            let lhsMin = lhs.quota?.minimumRemaining ?? -1
            let rhsMin = rhs.quota?.minimumRemaining ?? -1
            if lhsMin != rhsMin { return lhsMin > rhsMin }
            return lhs.email < rhs.email
        }
    }

    private static func availabilityRank(_ availability: AccountQuotaAvailability) -> Int {
        switch availability {
        case .available: 0
        case .partial: 1
        case .unread: 2
        case .unavailable: 3
        }
    }

    var hasOAuthConfiguration: Bool { oauthConfig() != nil }

    func hasCredentials(for identity: AntigravityLoginIdentity) -> Bool {
        library.hasCredentials(for: identity)
    }

    func isTokenExpired(for identity: AntigravityLoginIdentity) -> Bool {
        library.isTokenExpired(for: identity)
    }

    func switchAccount(to identity: AntigravityLoginIdentity) async {
        guard login == .idle, !isImportingRefreshTokens, identity != verified,
              accounts.contains(where: { $0.identity == identity }) else { return }
        invalidate()
        login = .switching(identity)
        desktopProblem = nil
        do {
            try await switchWithTools(identity)
            desktopVerification = .pendingSwitch
            try await confirmDesktopSwitch(to: identity)
            try Task.checkCancellation()
            try accept(identity)
        } catch {
            let switchError = error as? AntigravityToolsSwitchError
            if desktopVerification == .pendingSwitch || switchError == .switchUnconfirmed || switchError == .serviceReloadFailed {
                verified = nil
                verifiedAt = nil
                desktopVerification = .pendingSwitch
            }
            recordDesktopError(error)
            login = .idle
        }
    }

    private func confirmDesktopSwitch(to identity: AntigravityLoginIdentity) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: switchConfirmationTimeout)
        repeat {
            do {
                let evidence = try await desktop.observe(.interactive)
                try Task.checkCancellation()
                if evidence == .signedIn(identity) { return }
            } catch let error as NativeAntigravityError where error == .accountView || error == .missingDesktop {
                // The desktop and its settings may be briefly unavailable between processes.
            }
            if clock.now < deadline {
                try await clock.sleep(until: min(deadline, clock.now.advanced(by: .milliseconds(350))))
            }
        } while clock.now < deadline
        throw AntigravityToolsSwitchError.desktopConfirmationTimedOut
    }

    func begin(_ intent: Intent, onAccessibilityRequired: AccessibilityRequest? = nil) async {
        guard login == .idle, !isImportingRefreshTokens else { return }
        if case .activate(let target) = intent, !accounts.contains(where: { $0.identity == target }) { return }
        invalidate()
        let sequence = generation
        login = .starting(intent)
        desktopProblem = nil
        let task = Task { [weak self] in
            guard let self else { return }
            await perform(intent, sequence: sequence, onAccessibilityRequired: onAccessibilityRequired)
        }
        actionTask = task
        await task.value
        if generation == sequence { actionTask = nil }
    }

    private func perform(_ intent: Intent, sequence: Int, onAccessibilityRequired: AccessibilityRequest?) async {
        do {
            let observation = try await desktop.observe(.interactive)
            guard generation == sequence, !Task.isCancelled else { return }
            startingIdentity = nil
            if case .signedIn(let current) = observation {
                startingIdentity = current
                if intent == .activate(current) || intent == .add && !accounts.contains(where: { $0.identity == current }) {
                    try accept(current)
                    return
                }
            }
            let target: AntigravityLoginIdentity?
            switch intent { case .add: target = nil; case .activate(let id): target = id }
            verified = nil
            verifiedAt = nil
            let step = try await desktop.beginLogin(target: target, replacing: startingIdentity)
            guard generation == sequence, !Task.isCancelled else { return }
            login = .waiting(intent, step)
            await checkDesktop(interactive: false)
            if generation == sequence, login.intent != nil { startPolling(sequence) }
        } catch {
            guard generation == sequence, !Task.isCancelled else { return }
            login = .idle
            recordDesktopError(error)
            if error as? NativeAntigravityError == .accessibility {
                onAccessibilityRequired? { [weak self] in
                    guard let self, generation == sequence else { return }
                    await begin(intent)
                }
            }
        }
    }

    func checkDesktop(interactive: Bool) async {
        switch login {
        case .starting, .switching: return
        case .idle, .waiting: break
        }
        let sequence = generation
        readSequence &+= 1
        let read = readSequence
        do {
            let observation = try await desktop.observe(interactive ? .interactive : .visibleOnly)
            guard sequence == generation, readSequence == read, !Task.isCancelled else { return }
            lastObservation = observation
            if needsAccessibilityPermission { desktopProblem = nil }
            switch observation {
            case .authorizationCode:
                if let intent = login.intent {
                    sawSignInScreen = true
                    autoCheckedAfterSignIn = false
                    login = .waiting(intent, .authorizationCode)
                }
                verified = nil
                verifiedAt = nil
            case .signedIn(let identity):
                if case .activate(let wanted) = login.intent, wanted != identity {
                    if interactive { desktopProblem = .message(L.zh ? "桌面仍显示 \(identity.email)，目标账号尚未生效。" : "Desktop still shows \(identity.email). The target account is pending.") }
                    return
                }
                if login.intent == .add, startingIdentity == identity { return }
                try accept(identity)
            case .signedOut:
                if login.intent != nil {
                    sawSignInScreen = true
                    autoCheckedAfterSignIn = false
                }
                verified = nil
                verifiedAt = nil
                if login == .idle { desktopProblem = .native(.needsLogin) }
            case .unavailable:
                if interactive { desktopProblem = .native(.accountView) }
                if let last = verifiedAt, now().timeIntervalSince(last) >= 300 {
                    verified = nil; verifiedAt = nil
                }
            }
        } catch {
            if sequence == generation, readSequence == read, !Task.isCancelled {
                recordDesktopError(error)
                if let last = verifiedAt, now().timeIntervalSince(last) >= 300 { verified = nil; verifiedAt = nil }
            }
        }
    }

    private func recordDesktopError(_ error: Error) {
        desktopProblem = DesktopProblem(error)
        if needsAccessibilityPermission {
            verified = nil
            verifiedAt = nil
            quotaProblem = nil
        }
    }

    private func accept(_ identity: AntigravityLoginIdentity) throws {
        try library.remember(identity, at: now())
        if accounts != library.entries { accounts = library.entries }
        if verified != identity { quotaProblem = nil }
        verified = identity
        verifiedAt = now()
        desktopVerification = .confirmed
        desktopProblem = nil
        login = .idle
        startingIdentity = nil
        verifyingLogin = false
        sawSignInScreen = false
        autoCheckedAfterSignIn = false
        lastObservation = nil
        poll?.cancel()
        poll = nil
    }

    func verifyPendingLogin() async {
        guard login.intent != nil, !verifyingLogin else { return }
        let sequence = generation
        verifyingLogin = true
        defer { if sequence == generation { verifyingLogin = false } }
        await checkDesktop(interactive: true)
    }

    func openAuthorizationCode() async {
        guard let intent = login.intent else { return }
        let sequence = generation
        do {
            let found = try await desktop.focusAuthorizationCode()
            if generation == sequence, found { login = .waiting(intent, .authorizationCode) }
        } catch { if generation == sequence { desktopProblem = DesktopProblem(error) } }
    }

    @discardableResult
    func submitAuthorizationCode(_ input: String) async -> Bool {
        guard case .waiting(let intent, let step) = login,
              step == .authorizationCode || step == .browser || step == .needsDesktop,
              !sendingCode else { return false }
        let code = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty, code.utf8.count <= 4096, code.rangeOfCharacter(from: .controlCharacters) == nil else { return false }
        let sequence = generation
        sendingCode = true
        defer { if sequence == generation { sendingCode = false } }
        do {
            try await desktop.submitAuthorizationCode(code)
            guard sequence == generation, login.intent == intent else { return false }
            desktopProblem = nil
            login = .waiting(intent, .selected)
            await checkDesktop(interactive: false)
            return true
        } catch {
            if sequence == generation {
                desktopProblem = .message(
                    L.zh
                        ? "未检测到官方授权码输入框，请点击「切回 Antigravity 窗口」在原窗口粘贴。"
                        : "Could not find the authorization code input. Click 'Open Antigravity window' to paste it in the official window."
                )
            }
            return false
        }
    }

    func cancel() {
        guard login.intent != nil else { return }
        invalidate()
        login = .idle
        verified = nil
        verifiedAt = nil
        desktopProblem = nil
    }

    func forget(_ identity: AntigravityLoginIdentity) {
        guard login == .idle else { return }
        do {
            try library.forget(identity)
            readSequence &+= 1
            accounts = library.entries
            if verified == identity { verified = nil; verifiedAt = nil }
        } catch { desktopProblem = DesktopProblem(error) }
    }

    func setSubscriptionValidThrough(_ date: Date?, for identity: AntigravityLoginIdentity) {
        do {
            try library.setSubscriptionValidThrough(date, for: identity)
            if accounts != library.entries { accounts = library.entries }
        } catch { desktopProblem = DesktopProblem(error) }
    }

    @discardableResult
    func commitOAuthAccount(_ tokens: AntigravityOAuthTokens, replacing expected: AntigravityLoginIdentity? = nil) throws -> AntigravityLoginIdentity {
        let identity = try library.commitOAuthAccount(tokens, replacing: expected, at: now())
        if accounts != library.entries { accounts = library.entries }
        quotaProblem = nil
        objectWillChange.send()
        return identity
    }

    func importAccounts(_ data: Data) throws -> Int {
        guard login == .idle else { throw AntigravityAccountImportError.loginInProgress }
        let added = try library.importAccounts(data, at: now())
        if accounts != library.entries { accounts = library.entries }
        else { objectWillChange.send() }
        return added
    }

    func importRefreshTokens(
        _ text: String,
        verify: ([String]) async throws -> (accounts: Data, verifiedCount: Int) = AntigravityToolsSwitch.importRefreshTokens
    ) async throws -> (verified: Int, failed: Int) {
        guard login == .idle else { throw AntigravityAccountImportError.loginInProgress }
        guard !isImportingRefreshTokens else { throw AntigravityRefreshTokenImportError.inProgress }
        let tokens = AntigravityRefreshTokenInput.tokens(in: text)
        guard !tokens.isEmpty else { throw AntigravityRefreshTokenImportError.noTokens }
        isImportingRefreshTokens = true
        defer { isImportingRefreshTokens = false }

        let result = try await verify(tokens)
        try Task.checkCancellation()
        _ = try importAccounts(result.accounts)
        quotaProblem = nil
        return (result.verifiedCount, tokens.count - result.verifiedCount)
    }

    enum DesktopRefreshMode { case passive, onCLIFailure, open }

    func refreshAccount(_ identity: AntigravityLoginIdentity) async {
        guard !refreshingAccounts.contains(identity.email) else { return }
        if let creds = library.credentials(for: identity), creds.hasRefreshToken, let config = oauthConfig() {
            await refreshCredentialedAccount(identity, config: config)
            return
        }
        if identity == verified {
            await refresh(force: true, desktopMode: .open, expectedAccount: identity)
            return
        }
        if hasOAuthConfiguration {
            quotaProblem = L.zh
                ? "该账号尚未保存本地登录凭证，请点击「重新授权」或「切换」后再刷新。"
                : "This account has no local sign-in credentials yet. Reauthorize or switch to it to refresh."
        } else {
            quotaProblem = L.zh
                ? "请先点击「切换」在 Antigravity 中登录该账号后再刷新额度。"
                : "Switch to this account in Antigravity before refreshing its quota."
        }
    }

    @discardableResult
    private func refreshCredentialedAccount(_ identity: AntigravityLoginIdentity, config: AntigravityOAuthConfig) async -> Bool {
        guard !refreshingAccounts.contains(identity.email),
              let creds = library.credentials(for: identity),
              creds.hasRefreshToken else {
            return false
        }
        refreshingAccounts.insert(identity.email)
        defer { refreshingAccounts.remove(identity.email) }
        do {
            let response = try await cloudClient.fetchQuota(credentials: creds, config: config, sampled: now())
            guard accounts.contains(where: { $0.identity == identity }),
                  library.credentials(for: identity) == creds, !Task.isCancelled else { return false }
            if response.accessToken != creds.accessToken
                || response.projectId != creds.projectId
                || response.accessTokenExpiresAt != creds.accessTokenExpiresAt
                || creds.tokenExpired {
                try? library.updateAccessToken(
                    response.accessToken,
                    expiresAt: response.accessTokenExpiresAt,
                    projectId: response.projectId,
                    for: identity
                )
            }
            try library.setQuota(response.observation.quota, for: identity)
            if accounts != library.entries { accounts = library.entries }
            quotaProblem = nil
            return true
        } catch AntigravityCloudQuotaError.invalidRefreshToken, AntigravityCloudQuotaError.unauthorized {
            guard library.credentials(for: identity) == creds, !Task.isCancelled else { return false }
            try? library.markTokenExpired(for: identity)
            objectWillChange.send()
            quotaProblem = AntigravityCloudQuotaError.invalidRefreshToken.localizedDescription
            return false
        } catch {
            if library.credentials(for: identity) == creds, !Task.isCancelled { quotaProblem = error.localizedDescription }
            return false
        }
    }

    func refresh(force: Bool = false, desktopMode: DesktopRefreshMode = .passive, expectedAccount: AntigravityLoginIdentity? = nil,
                 discoverIfEmpty: Bool = false, minimumInterval: TimeInterval? = nil, confirmDesktopIfNeeded: Bool = false) async {
        guard !refreshing, login == .idle, enabled || desktopMode != .passive || discoverIfEmpty else { return }
        let interval: TimeInterval = minimumInterval ?? (discoverIfEmpty ? 30 : 300)
        if !force, desktopMode == .passive {
            if let lastPassiveRefresh, (0..<interval).contains(now().timeIntervalSince(lastPassiveRefresh)) { return }
            if lastPassiveRefresh == nil, minimumInterval != nil, let latest = fetchedAt,
               (0..<interval).contains(now().timeIntervalSince(latest)) {
                lastPassiveRefresh = latest
                return
            }
        }
        lastPassiveRefresh = now()
        refreshing = true
        let token = generation
        readSequence &+= 1
        let read = readSequence
        func stillValid() -> Bool { token == generation && read == readSequence && login == .idle && !Task.isCancelled }
        defer { if token == generation { refreshing = false } }
        var cliFailure: Error?
        var refreshedViaDesktop: AntigravityLoginIdentity?
        var shouldRunDesktopStep = true

        while stillValid() && shouldRunDesktopStep {
            shouldRunDesktopStep = false
            let openDesktop = desktopMode == .open || cliFailure != nil
                || (desktopMode == .onCLIFailure && desktopVerification == .pendingSwitch)
            let evidence: AntigravitySessionEvidence
            var desktopFailure: Error?
            let observationMode: AntigravityDesktopObservationMode = if openDesktop {
                .interactive
            } else if confirmDesktopIfNeeded && verified == nil && desktopVerification != .pendingSwitch {
                .runningSettings
            } else {
                .visibleOnly
            }
            do { evidence = try await desktop.observe(observationMode) }
            catch { evidence = .unavailable; desktopFailure = error }
            guard stillValid() else { return }
            let desktopIdentity: AntigravityLoginIdentity?
            switch evidence {
            case .signedOut, .authorizationCode:
                verified = nil
                verifiedAt = nil
                quotaProblem = nil
                if desktopVerification != .pendingSwitch { desktopProblem = .native(.needsLogin) }
                desktopIdentity = nil
            case .signedIn(let id): desktopIdentity = id
            case .unavailable: desktopIdentity = nil
            }
            if evidence == .signedOut || evidence == .authorizationCode {
                break
            }
            do {
                if let desktopIdentity {
                    try accept(desktopIdentity)
                    if let expectedAccount, expectedAccount != desktopIdentity { throw AntigravityQuotaReadError.mismatchedAccount }
                } else if let cliFailure {
                    throw cliFailure
                }
                let snapshot: AntigravityQuotaObservation
                do {
                    snapshot = try await quotaSource.read(expected: desktopIdentity, openDesktop: openDesktop && desktopIdentity != nil)
                } catch where desktopMode == .onCLIFailure && !openDesktop && desktopFailure == nil && !(error is CancellationError) {
                    // Retry once from the official window within the same account read.
                    cliFailure = error
                    shouldRunDesktopStep = true
                    continue
                }
                guard stillValid() else { return }
                let confirmedIdentity = desktopIdentity ?? (desktopVerification == .confirmed ? verified : nil)
                guard let identity = AntigravityLoginIdentity(snapshot.email),
                      confirmedIdentity == nil || confirmedIdentity == identity else { throw AntigravityQuotaReadError.mismatchedAccount }
                if confirmedIdentity == nil, desktopVerification != .pendingSwitch {
                    try library.remember(identity, at: now())
                }
                if let expectedAccount, expectedAccount != identity {
                    quotaProblem = AntigravityQuotaReadError.mismatchedAccount.localizedDescription
                    return
                }
                try library.setQuota(snapshot.quota, for: identity)
                if accounts != library.entries { accounts = library.entries }
                quotaProblem = nil
                refreshedViaDesktop = identity
            } catch {
                guard stillValid() else { return }
                let hasConfirmedDesktop = desktopVerification == .confirmed && verified != nil
                if desktopIdentity == nil, !hasConfirmedDesktop, desktopVerification != .pendingSwitch {
                    verified = nil
                    verifiedAt = nil
                    desktopProblem = desktopFailure.map(DesktopProblem.init)
                }
                let quotaError = error as? AntigravityQuotaReadError == .needsLogin && hasConfirmedDesktop
                    ? AntigravityQuotaReadError.unavailable : error
                quotaProblem = desktopProblem == nil ? quotaError.localizedDescription : nil
            }
        }

        guard expectedAccount == nil, stillValid(), let config = oauthConfig() else { return }
        let targets = accounts.map(\.identity).filter { identity in
            identity != refreshedViaDesktop
                && library.hasCredentials(for: identity)
                && !library.isTokenExpired(for: identity)
        }
        guard !targets.isEmpty else { return }
        await withTaskGroup(of: Void.self) { group in
            for identity in targets {
                group.addTask { @MainActor in
                    _ = await self.refreshCredentialedAccount(identity, config: config)
                }
            }
        }
    }

    private func invalidate() {
        generation &+= 1
        readSequence &+= 1
        actionTask?.cancel()
        actionTask = nil
        poll?.cancel()
        poll = nil
        refreshing = false
        lastPassiveRefresh = nil
        sendingCode = false
        verifyingLogin = false
        startingIdentity = nil
        sawSignInScreen = false
        autoCheckedAfterSignIn = false
        lastObservation = nil
    }

    private func startPolling(_ sequence: Int) {
        poll?.cancel()
        poll = Task { [weak self, pollInterval] in
            let deadline = ContinuousClock.now.advanced(by: .seconds(180))
            while !Task.isCancelled, ContinuousClock.now < deadline {
                do { try await Task.sleep(for: pollInterval) } catch { return }
                guard let self, generation == sequence, login.intent != nil else { return }
                await checkDesktop(interactive: false)
                if generation == sequence, login.intent != nil, sawSignInScreen, !autoCheckedAfterSignIn,
                   lastObservation == .unavailable {
                    autoCheckedAfterSignIn = true
                    do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                    guard generation == sequence, login.intent != nil else { return }
                    await checkDesktop(interactive: true)
                }
            }
            guard let self, generation == sequence, !Task.isCancelled, login.intent != nil else { return }
            login = .idle
            desktopProblem = .message(L.zh ? "等待 Antigravity 登录超时。完成登录后可点击面板右上角的刷新按钮。" : "Antigravity sign-in timed out. After signing in, use Refresh at the top right of the panel.")
        }
    }
}
