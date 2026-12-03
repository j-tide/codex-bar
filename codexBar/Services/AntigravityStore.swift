import Combine
import Foundation

@MainActor
final class AntigravityStore: ObservableObject {
    enum Intent: Equatable { case add, activate(AntigravityLoginIdentity) }
    enum Login: Equatable {
        case idle, starting(Intent), waiting(Intent, AntigravityLoginStep)
        var intent: Intent? {
            switch self { case .idle: nil; case .starting(let intent), .waiting(let intent, _): intent }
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

    static let shared = AntigravityStore()
    @Published private(set) var accounts: [AntigravityAccount]
    @Published private(set) var verified: AntigravityLoginIdentity?
    @Published private(set) var verifiedAt: Date?
    @Published private(set) var login = Login.idle
    @Published private var desktopProblem: DesktopProblem?
    var problem: String? { desktopProblem?.description }
    var needsAccessibilityPermission: Bool { desktopProblem == .native(.accessibility) }
    @Published private(set) var refreshing = false
    @Published private(set) var quotaProblem: String?
    @Published private(set) var sendingCode = false
    private let library: AntigravityAccountLibrary
    private let desktop: any AntigravityAccountSurface
    private let quotaSource: any AntigravityQuotaSource
    private let now: () -> Date
    private var generation = 0
    private var readSequence = 0
    private var startingIdentity: AntigravityLoginIdentity?
    private var actionTask: Task<Void, Never>?
    private var poll: Task<Void, Never>?
    private let pollInterval: Duration
    private var lastPassiveRefresh: Date?

    init(library: AntigravityAccountLibrary? = nil,
         desktop: any AntigravityAccountSurface = AntigravityDesktopAccess.shared,
         quotaSource: any AntigravityQuotaSource = AntigravityQuotaReader.shared,
         pollInterval: Duration = .seconds(2), now: @escaping () -> Date = Date.init) {
        let library = library ?? AntigravityAccountLibrary()
        self.library = library
        self.desktop = desktop
        self.quotaSource = quotaSource
        self.pollInterval = pollInterval
        self.now = now
        accounts = library.entries
    }

    var enabled: Bool { !accounts.isEmpty || login.intent != nil }
    var currentAccount: AntigravityAccount? {
        guard login.intent == nil, let verified else { return nil }
        return accounts.first { $0.identity == verified }
    }
    var fetchedAt: Date? { currentAccount?.quota?.observedAt }

    var orderedAccounts: [AntigravityAccount] {
        guard let currentAccount else { return accounts }
        return [currentAccount] + accounts.filter { $0.identity != currentAccount.identity }
    }

    func begin(_ intent: Intent, onAccessibilityRequired: (@MainActor () -> Void)? = nil) async {
        guard login == .idle else { return }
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

    private func perform(_ intent: Intent, sequence: Int, onAccessibilityRequired: (@MainActor () -> Void)?) async {
        do {
            let observation = try await desktop.observe(interactive: true)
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
            if error as? NativeAntigravityError == .accessibility { onAccessibilityRequired?() }
        }
    }

    func checkDesktop(interactive: Bool) async {
        if case .starting = login { return }
        let sequence = generation
        readSequence &+= 1
        let read = readSequence
        do {
            let observation = try await desktop.observe(interactive: interactive)
            guard sequence == generation, readSequence == read, !Task.isCancelled else { return }
            if needsAccessibilityPermission { desktopProblem = nil }
            switch observation {
            case .authorizationCode:
                if let intent = login.intent { login = .waiting(intent, .authorizationCode) }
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
        desktopProblem = nil
        login = .idle
        startingIdentity = nil
        poll?.cancel()
        poll = nil
    }

    func openAuthorizationCode() async {
        guard let intent = login.intent else { return }
        let sequence = generation
        do {
            let found = try await desktop.focusAuthorizationCode()
            if generation == sequence, found { login = .waiting(intent, .authorizationCode) }
        } catch { if generation == sequence { desktopProblem = DesktopProblem(error) } }
    }

    func submitAuthorizationCode(_ input: String) async {
        guard case .waiting(let intent, .authorizationCode) = login, !sendingCode else { return }
        let code = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty, code.utf8.count <= 4096, code.rangeOfCharacter(from: .controlCharacters) == nil else { return }
        let sequence = generation
        sendingCode = true
        defer { if sequence == generation { sendingCode = false } }
        do {
            try await desktop.submitAuthorizationCode(code)
            guard sequence == generation, login.intent == intent else { return }
            login = .waiting(intent, .selected)
            await checkDesktop(interactive: false)
        } catch {
            if sequence == generation { desktopProblem = .message(L.zh ? "未能在原登录窗口提交授权码，请在官方窗口中填写。" : "Enter the code in the original sign-in window to complete authorization.") }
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

    func importAccounts(_ data: Data) throws -> Int {
        guard login == .idle else { throw AntigravityAccountImportError.loginInProgress }
        let added = try library.importAccounts(data, at: now())
        if accounts != library.entries { accounts = library.entries }
        return added
    }

    enum DesktopRefreshMode { case passive, onCLIFailure, open }

    func refresh(force: Bool = false, desktopMode: DesktopRefreshMode = .passive, expectedAccount: AntigravityLoginIdentity? = nil,
                 discoverIfEmpty: Bool = false) async {
        guard !refreshing, login == .idle, enabled || desktopMode != .passive || discoverIfEmpty else { return }
        let interval: TimeInterval = discoverIfEmpty ? 30 : 300
        if !force, desktopMode == .passive, let lastPassiveRefresh, (0..<interval).contains(now().timeIntervalSince(lastPassiveRefresh)) { return }
        lastPassiveRefresh = now()
        refreshing = true
        let token = generation
        readSequence &+= 1
        let read = readSequence
        func stillValid() -> Bool { token == generation && read == readSequence && login == .idle && !Task.isCancelled }
        defer { if token == generation { refreshing = false } }
        var cliFailure: Error?
        while stillValid() {
            let openDesktop = desktopMode == .open || cliFailure != nil
            let evidence: AntigravitySessionEvidence
            var desktopFailure: Error?
            do { evidence = try await desktop.observe(interactive: openDesktop) }
            catch { evidence = .unavailable; desktopFailure = error }
            guard stillValid() else { return }
            let desktopIdentity: AntigravityLoginIdentity?
            switch evidence {
            case .signedOut, .authorizationCode:
                verified = nil
                verifiedAt = nil
                quotaProblem = nil
                desktopProblem = .native(.needsLogin)
                return
            case .signedIn(let id): desktopIdentity = id
            case .unavailable: desktopIdentity = nil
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
                    continue
                }
                guard stillValid() else { return }
                guard let identity = AntigravityLoginIdentity(snapshot.email),
                      desktopIdentity == nil || desktopIdentity == identity else { throw AntigravityQuotaReadError.mismatchedAccount }
                try accept(identity)
                if let expectedAccount, expectedAccount != identity {
                    quotaProblem = AntigravityQuotaReadError.mismatchedAccount.localizedDescription
                    return
                }
                try library.setQuota(snapshot.quota, for: identity)
                if accounts != library.entries { accounts = library.entries }
                quotaProblem = nil
            } catch {
                guard stillValid() else { return }
                if desktopIdentity == nil {
                    verified = nil
                    verifiedAt = nil
                    if error as? AntigravityQuotaReadError == .needsLogin { desktopProblem = .native(.needsLogin) }
                    else { desktopProblem = desktopFailure.map(DesktopProblem.init) }
                }
                quotaProblem = desktopProblem == nil ? error.localizedDescription : nil
            }
            return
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
        startingIdentity = nil
    }

    private func startPolling(_ sequence: Int) {
        poll?.cancel()
        poll = Task { [weak self, pollInterval] in
            let deadline = ContinuousClock.now.advanced(by: .seconds(180))
            while !Task.isCancelled, ContinuousClock.now < deadline {
                do { try await Task.sleep(for: pollInterval) } catch { return }
                guard let self, generation == sequence, login.intent != nil else { return }
                await checkDesktop(interactive: false)
            }
            guard let self, generation == sequence, !Task.isCancelled, login.intent != nil else { return }
            login = .idle
            desktopProblem = .message(L.zh ? "等待 Antigravity 登录超时。完成登录后可点击面板右上角的刷新按钮。" : "Antigravity sign-in timed out. After signing in, use Refresh at the top right of the panel.")
        }
    }
}
