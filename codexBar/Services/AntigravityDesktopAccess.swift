import AppKit
import ApplicationServices
import Foundation
import Security

nonisolated extension AntigravityScreen {
    func button(_ names: [String]) -> Int? {
        items.firstIndex { $0.actionable && $0.matches(names) }
    }
    func accountButton(_ names: [String]) -> Int? {
        items.firstIndex { item in item.actionable && item.labels.contains { label in
            label.components(separatedBy: .newlines).contains { AntigravityAccountLabels.matches($0, names) }
        } }
    }
    func index(_ names: [String]) -> Int? { items.firstIndex { $0.matches(names) } }
    var isSettings: Bool {
        guard index(AntigravityAccountLabels.general) != nil || index(AntigravityAccountLabels.models) != nil else { return false }
        return button(AntigravityAccountLabels.account) != nil || settingsOverlayOpen
    }

    fileprivate var settingsOverlayOpen: Bool {
        items.contains { item in
            guard item.role == "AXWebArea", let url = item.url, let host = url.host,
                  ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host) else { return false }
            return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .contains { $0.name == "settingsOpen" && $0.value == "true" } == true
        }
    }

    var accountSettingsButton: Int? {
        button(AntigravityAccountLabels.account) ?? settingsProfile?.button
    }

    var observedSession: AntigravitySessionEvidence {
        let accountPage = evidence
        if accountPage == .unavailable, settingsOverlayOpen, let profile = settingsProfile {
            return .signedIn(profile.identity)
        }
        return accountPage
    }

    private var settingsProfile: (button: Int, identity: AntigravityLoginIdentity)? {
        guard isSettings else { return nil }
        let profiles = items.indices.compactMap { index -> (Int, AntigravityLoginIdentity)? in
            let item = items[index]
            guard item.actionable, item.role == "AXButton" else { return nil }
            let children = items.dropFirst(index + 1).prefix { $0.depth > item.depth }
            let emails = Set(children.filter { $0.role == "AXStaticText" }.flatMap(\.labels).compactMap(AntigravityLoginIdentity.init))
            guard emails.count == 1, let email = emails.first else { return nil }
            return (index, email)
        }
        return profiles.count == 1 ? profiles.first : nil
    }
    var isAccountPage: Bool {
        guard isSettings || index(AntigravityAccountLabels.account) != nil else { return false }
        return button(AntigravityAccountLabels.logout) != nil || items.contains {
            $0.labels.contains { AntigravityAccountLabels.labeledEmail($0) != nil }
        }
    }
    var modelQuotaVisible: Bool {
        let lines = items.flatMap(\.labels).map { $0.lowercased() }
        return lines.contains { $0.contains("limit remaining") || $0.contains("额度剩余") || $0.contains("剩余额度") }
    }

    var evidence: AntigravitySessionEvidence {
        if authorizationCodeIndex != nil { return .authorizationCode }
        guard isAccountPage else {
            return button(AntigravityAccountLabels.login) != nil ? .signedOut : .unavailable
        }
        let hasSignOut = button(AntigravityAccountLabels.logout) != nil
        let inAccountSettings = isSettings && hasSignOut
        var identities = Set<AntigravityLoginIdentity>()
        for item in items {
            for label in item.labels {
                if let id = AntigravityAccountLabels.labeledEmail(label, inAccountSettings: inAccountSettings) { identities.insert(id) }
            }
        }
        if identities.isEmpty, index(AntigravityAccountLabels.logout) != nil, button(AntigravityAccountLabels.add) == nil {
            for item in items where !item.actionable {
                for label in item.labels { if let id = AntigravityLoginIdentity(label) { identities.insert(id) } }
            }
        }
        guard identities.count == 1, let identity = identities.first else { return .unavailable }
        return .signedIn(identity)
    }

    var authorizationCodeIndex: Int? {
        items.firstIndex { ($0.role == "AXTextField" || $0.role == "AXSecureTextField") && $0.matches(AntigravityAccountLabels.codeField) }
    }
}

actor AntigravityDesktopAccess: AntigravityAccountSurface {
    static let shared = AntigravityDesktopAccess()

    private let identifier: String
    private let receiverRequirement: String
    private var activityIndex = AntigravityActivityIndex()
    private var loginProcess: pid_t?
    init() {
        identifier = "com.google.antigravity"
        receiverRequirement = "anchor apple generic and identifier \"com.google.antigravity\" and certificate leaf[subject.OU] = \"EQHXZ8M8AV\""
    }
    init(bundleIdentifier: String, receiverRequirement: String) {
        self.identifier = bundleIdentifier
        self.receiverRequirement = receiverRequirement
    }
    private struct Frame {
        let view: AntigravityScreen
        let elements: [AXUIElement]
        let codeScopes: [Int?]
    }

    func observe(_ mode: AntigravityDesktopObservationMode) async throws -> AntigravitySessionEvidence {
        guard let application = try await desktop(open: mode == .interactive) else { return .unavailable }
        if mode == .runningSettings {
            return try await observeRunningSettings(application)
        }
        return try await accountFrame(application, navigate: mode == .interactive, allowSettingsProfile: true).view.observedSession
    }

    private func observeRunningSettings(_ app: NSRunningApplication) async throws -> AntigravitySessionEvidence {
        let initial = try read(app)
        let evidence = initial.view.observedSession
        guard evidence == .unavailable, !initial.view.settingsOverlayOpen, !initial.view.isSettings,
              verifiedReceiver(app.processIdentifier),
              let settings = initial.view.button(AntigravityAccountLabels.settings) else { return evidence }

        try press(initial.elements[settings])
        defer {
            if let current = try? read(app), current.view.settingsOverlayOpen {
                let closeButtons = current.view.items.indices.filter { index in
                    let item = current.view.items[index]
                    return item.actionable && item.role == "AXButton" && item.matches(AntigravityAccountLabels.closeSettings)
                }
                if closeButtons.count == 1, let close = closeButtons.first {
                    AXUIElementPerformAction(current.elements[close], kAXPressAction as CFString)
                }
            }
        }
        let settingsFrame = try await wait(app) { $0.settingsOverlayOpen && $0.observedSession != .unavailable }
        return settingsFrame.view.observedSession
    }

    func runningConversations(for account: AntigravityLoginIdentity) async throws -> [AntigravityConversationActivity]? {
        try await activitySnapshot(for: account)?.items
    }

    func activitySnapshot(for account: AntigravityLoginIdentity) async throws -> AntigravityActivitySnapshot? {
        let target = identifier
        let apps = await MainActor.run { NSRunningApplication.runningApplications(withBundleIdentifier: target) }
        guard let app = apps.first else { throw NativeAntigravityError.missingDesktop }
        guard apps.count == 1 else { return nil }
        guard verifiedReceiver(app.processIdentifier) else { return nil }
        if target == "com.google.antigravity", let bundle = app.bundleURL {
            let pid = app.processIdentifier
            let root = DesktopDataPaths.current.antigravity
            do {
                return try activityIndex.snapshot(in: root, for: account, desktop: pid, viewedConversation: {
                    focusedConversationID(in: app)
                }) { file in
                    AntigravityActivityIndex.holdsPresence(file, desktopPID: pid, bundle: bundle)
                }
            } catch AntigravityActivityIndex.ReadError.unsupported {
                // Older desktop versions can still expose running conversations in their sidebar.
            } catch {
                if !AXIsProcessTrusted() { throw NativeAntigravityError.activityUnavailable }
            }
        }
        guard AXIsProcessTrusted() else { throw NativeAntigravityError.accessibility }
        return try read(app, activityOnly: true).view.runningConversations.map {
            AntigravityActivitySnapshot(items: $0, completedEvents: [:])
        }
    }

    private func focusedConversationID(in app: NSRunningApplication) -> UUID? {
        guard app.isActive, !app.isHidden, AXIsProcessTrusted() else { return nil }
        let root = accessibilityRoot(for: app)
        func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
            var object: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, attribute as CFString, &object) == .success ? object : nil
        }
        guard let focused = value(root, kAXFocusedWindowAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let window = unsafeBitCast(focused, to: AXUIElement.self)
        guard (value(window, kAXMinimizedAttribute) as? NSNumber)?.boolValue != true else { return nil }

        var pending = [window]
        for _ in 0..<32 {
            guard let element = pending.popLast() else { break }
            if value(element, kAXRoleAttribute) as? String == "AXWebArea" {
                if let url = value(element, kAXURLAttribute) as? URL, AntigravityScreen.isDesktopURL(url) {
                    return app.isActive ? AntigravityScreen.focusedConversationID(at: url) : nil
                }
            } else if let children = value(element, kAXChildrenAttribute) as? [AXUIElement] {
                pending.append(contentsOf: children.reversed())
            }
        }
        return nil
    }

    func markActivityRead(_ id: UUID) {
        activityIndex.markRead(id)
    }

    func markAllActivitiesRead(for account: AntigravityLoginIdentity? = nil) {
        activityIndex.markAllRead(for: account)
    }

    func beginLogin(target: AntigravityLoginIdentity?, replacing: AntigravityLoginIdentity?) async throws -> AntigravityLoginStep {
        guard let application = try await desktop(open: true) else { throw NativeAntigravityError.missingDesktop }
        loginProcess = application.processIdentifier
        var frame = try await accountFrame(application, navigate: true)
        if frame.view.evidence == .authorizationCode { return .authorizationCode }
        if let target, frame.view.evidence == .signedIn(target) { return .selected }
        if case .signedIn(let observed) = frame.view.evidence, let replacing, observed != replacing {
            throw NativeAntigravityError.identityChanged
        }
        if frame.view.isAccountPage, let chooser = frame.view.button(AntigravityAccountLabels.chooser) {
            try press(frame.elements[chooser])
            frame = try await wait(application) { screen in
                screen.button(AntigravityAccountLabels.add) != nil || target.flatMap { screen.accountButton([$0.email]) } != nil
            }
            if let target, let choice = frame.view.accountButton([target.email]) { try press(frame.elements[choice]); return .selected }
            if let add = frame.view.button(AntigravityAccountLabels.add) { try press(frame.elements[add]); return .browser }
            return .needsDesktop
        }
        if frame.view.evidence == .signedOut, let login = frame.view.button(AntigravityAccountLabels.login) {
            try press(frame.elements[login])
            return .browser
        }
        if frame.view.isAccountPage, let add = frame.view.button(AntigravityAccountLabels.add) {
            try press(frame.elements[add])
            return .browser
        }
        guard case .signedIn(let observed) = frame.view.evidence, observed == replacing,
              let out = frame.view.button(AntigravityAccountLabels.logout) else { return .needsDesktop }
        try press(frame.elements[out])
        frame = try await wait(application) { $0.button(AntigravityAccountLabels.login) != nil }
        if let login = frame.view.button(AntigravityAccountLabels.login) {
            try press(frame.elements[login])
            return .browser
        }
        return .needsDesktop
    }

    func focusAuthorizationCode() async throws -> Bool {
        guard let app = try await desktop(open: true) else { throw NativeAntigravityError.missingDesktop }
        let frame = try read(app)
        guard let index = frame.view.authorizationCodeIndex else { return false }
        AXUIElementSetAttributeValue(frame.elements[index], kAXFocusedAttribute as CFString, kCFBooleanTrue)
        return true
    }

    func submitAuthorizationCode(_ code: String) async throws {
        guard let app = try await desktop(open: false), loginProcess == app.processIdentifier,
              verifiedReceiver(app.processIdentifier) else { throw NativeAntigravityError.accountView }
        let frame = try read(app)
        let fields = frame.view.items.indices.filter { index in
            let item = frame.view.items[index]
            return frame.codeScopes[index] != nil && ["AXTextField", "AXSecureTextField"].contains(item.role) && item.matches(AntigravityAccountLabels.codeField)
        }
        guard fields.count == 1, let index = fields.first, let scope = frame.codeScopes[index] else { throw NativeAntigravityError.needsLogin }
        let buttons = frame.view.items.indices.filter { idx in
            let item = frame.view.items[idx]
            return frame.codeScopes[idx] == scope && item.actionable && item.matches(["Submit authorization code","Submit code","Verify code","Submit","Continue","提交授权码","提交","继续"])
        }
        guard buttons.count == 1, let submit = buttons.first else {
            throw NativeAntigravityError.needsLogin
        }
        try Task.checkCancellation()
        let field = frame.elements[index]
        guard AXUIElementSetAttributeValue(field,kAXValueAttribute as CFString,code as CFString) == .success else { throw NativeAntigravityError.needsLogin }
        do { try press(frame.elements[submit]) }
        catch {
            AXUIElementSetAttributeValue(field,kAXValueAttribute as CFString,"" as CFString)
            throw error
        }
    }

    private func verifiedReceiver(_ pid: pid_t) -> Bool {
        var guest: SecCode?
        var requirement: SecRequirement?
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess, let guest,
              SecRequirementCreateWithString(receiverRequirement as CFString, [], &requirement) == errSecSuccess, let requirement else { return false }
        return SecCodeCheckValidity(guest, [], requirement) == errSecSuccess
    }

    func visibleModels(open: Bool) async throws -> AntigravityScreen {
        guard let application = try await desktop(open: open) else { throw NativeAntigravityError.missingDesktop }
        var frame = try read(application)
        if frame.view.items.contains(where: { $0.selected && $0.matches(AntigravityAccountLabels.models) }) { return frame.view }
        guard open else { return frame.view }
        if !frame.view.isSettings { try openSettings(application); frame = try await wait(application) { $0.isSettings } }
        if frame.view.isSettings, let m = frame.view.button(AntigravityAccountLabels.models) {
            try press(frame.elements[m])
            frame = try await wait(application) { view in
                view.items.contains { $0.selected && $0.matches(AntigravityAccountLabels.models) } ||
                view.items.contains { $0.labels.contains { $0.contains("%") } }
            }
        }
        return frame.view
    }

    func sampleModelQuota(expected: AntigravityLoginIdentity) async throws -> [String] {
        guard try await observe(.interactive) == .signedIn(expected) else { throw NativeAntigravityError.identityChanged }
        let page = try await visibleModels(open: true)
        guard page.modelQuotaVisible else { throw NativeAntigravityError.unavailableQuota }
        let text = page.items.flatMap { item in
            var seen = Set<String>()
            return item.labels.filter { seen.insert($0).inserted }
        }
        guard try await observe(.interactive) == .signedIn(expected) else { throw NativeAntigravityError.identityChanged }
        return text
    }

    private func accountFrame(_ application: NSRunningApplication, navigate: Bool, allowSettingsProfile: Bool = false) async throws -> Frame {
        func needsNavigation(_ screen: AntigravityScreen) -> Bool {
            (allowSettingsProfile ? screen.observedSession : screen.evidence) == .unavailable
        }
        var frame = try read(application)
        if navigate, needsNavigation(frame.view), !frame.view.isSettings, frame.view.items.count <= 2 {
            frame = try await wait(application) { $0.items.count > 2 || $0.isSettings || !needsNavigation($0) }
        }
        if !needsNavigation(frame.view) || !navigate { return frame }
        if !frame.view.isSettings {
            if let settings = frame.view.button(AntigravityAccountLabels.settings) {
                try press(frame.elements[settings])
                frame = try await wait(application) { $0.isSettings || !needsNavigation($0) }
            }
            if !frame.view.isSettings, needsNavigation(frame.view) {
                try openSettings(application)
                frame = try await wait(application) { $0.isSettings || !needsNavigation($0) }
            }
        }
        if needsNavigation(frame.view), frame.view.isSettings,
           let tab = frame.view.accountSettingsButton {
            try press(frame.elements[tab])
            frame = try await wait(application) { !needsNavigation($0) }
        }
        return frame
    }

    private func desktop(open: Bool) async throws -> NSRunningApplication? {
        guard AXIsProcessTrusted() else { throw NativeAntigravityError.accessibility }
        let target = identifier
        let app = await MainActor.run {
            NSRunningApplication.runningApplications(withBundleIdentifier: target).first { !$0.isTerminated }
        }
        if let app {
            if open {
                let (wasActive, appURL) = await MainActor.run { () -> (Bool, URL?) in
                    if app.isHidden { app.unhide() }
                    _ = app.activate(options: [.activateAllWindows])
                    return (app.isActive, app.bundleURL)
                }
                if !wasActive, let appURL {
                    let config = NSWorkspace.OpenConfiguration()
                    config.activates = true
                    _ = try? await NSWorkspace.shared.openApplication(at: appURL, configuration: config)
                }
                for _ in 0..<10 {
                    let active = await MainActor.run { app.isActive }
                    if active { break }
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
            return app
        }
        guard open else { return nil }
        return try await Self.launch(target)
    }

    @MainActor private static func launch(_ identifier: String) async throws -> NSRunningApplication {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) else { throw NativeAntigravityError.missingDesktop }
        return try await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func wait(_ application: NSRunningApplication, until predicate: (AntigravityScreen) -> Bool) async throws -> Frame {
        var frame = try read(application)
        for _ in 0..<12 where !predicate(frame.view) {
            try await Task.sleep(for: .milliseconds(150))
            frame = try read(application)
        }
        return frame
    }

    private func press(_ element: AXUIElement) throws {
        try Task.checkCancellation()
        guard AXUIElementPerformAction(element, kAXPressAction as CFString) == .success else { throw NativeAntigravityError.accountView }
    }

    private func openSettings(_ app: NSRunningApplication) throws {
        try Task.checkCancellation()
        if pressSettingsMenuItem(in: app) { return }
        guard !app.isTerminated, let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 43, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 43, keyDown: false) else { throw NativeAntigravityError.accountView }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(app.processIdentifier)
        up.postToPid(app.processIdentifier)
    }

    private func pressSettingsMenuItem(in app: NSRunningApplication) -> Bool {
        guard !app.isTerminated else { return false }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.35)
        var menuBarObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(root, kAXMenuBarAttribute as CFString, &menuBarObj) == .success,
              let menuBarObj, CFGetTypeID(menuBarObj) == AXUIElementGetTypeID() else { return false }
        let menuBar = unsafeBitCast(menuBarObj, to: AXUIElement.self)
        var topItemsObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &topItemsObj) == .success,
              let topItems = topItemsObj as? [AXUIElement] else { return false }

        func children(of element: AXUIElement) -> [AXUIElement] {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
            return value as? [AXUIElement] ?? []
        }

        for barItem in topItems {
            for menu in children(of: barItem) {
                for item in children(of: menu) {
                    var titleObj: CFTypeRef?
                    guard AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &titleObj) == .success,
                          let title = titleObj as? String,
                          AntigravityAccountLabels.matches(title, AntigravityAccountLabels.settings) else { continue }
                    var enabledObj: CFTypeRef?
                    if AXUIElementCopyAttributeValue(item, kAXEnabledAttribute as CFString, &enabledObj) == .success,
                       (enabledObj as? NSNumber)?.boolValue == false {
                        continue
                    }
                    if AXUIElementPerformAction(item, kAXPressAction as CFString) == .success {
                        return true
                    }
                }
            }
        }
        return false
    }

    private func accessibilityRoot(for app: NSRunningApplication) -> AXUIElement {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.35)
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        return root
    }

    private func read(_ app: NSRunningApplication, activityOnly: Bool = false) throws -> Frame {
        guard !app.isTerminated else { throw NativeAntigravityError.missingDesktop }
        let root = accessibilityRoot(for: app)
        func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
            var object: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, attribute as CFString, &object) == .success ? object : nil
        }
        var window = value(root, kAXFocusedWindowAttribute)
        if window == nil { window = (value(root,kAXWindowsAttribute) as? [AXUIElement])?.first }
        guard let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return Frame(view: .init(items: []), elements: [], codeScopes: []) }
        var rows: [AntigravityScreenItem] = []
        var elements: [AXUIElement] = []
        var scopes: [Int?] = []
        var visited = Set<AXUIElement>()
        let pressableRoles = ["AXButton","AXRadioButton","AXLink","AXMenuItem","AXPopUpButton","AXCheckBox","AXTab"]
        func walk(_ element: AXUIElement, _ depth: Int, _ inheritedScope: Int?, _ web: Bool) {
            guard depth < 48, rows.count < 2200, visited.insert(element).inserted else { return }
            let role = value(element,kAXRoleAttribute) as? String ?? ""
            if activityOnly, ["AXStaticText", "AXLog", "AXTable", "AXOutline"].contains(role) { return }
            let title = value(element,kAXTitleAttribute) as? String
            var scope = inheritedScope
            var insideWeb = web
            var itemURL: URL?
            if role == "AXWebArea" {
                guard !web else { return }
                insideWeb = true
                let url = value(element,kAXURLAttribute) as? URL
                if let url, !url.isFileURL && !["localhost","127.0.0.1","::1"].contains(url.host ?? "") { return }
                itemURL = url
                scope = nil
                if let url, url.isFileURL, let folder = app.bundleURL,
                   url.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path+"/") { scope = rows.count }
            } else if !web && ["AXWindow","AXSheet","AXDialog"].contains(role), let title,
                      AntigravityAccountLabels.matches(title,["Antigravity","Sign in to Antigravity","Antigravity sign in","Antigravity 登录","授权码","Authorization code"]) {
                scope = rows.count
            }
            if activityOnly, role == "AXTextArea" || role == "AXTextField" {
                let labels = [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute]
                    .compactMap { value(element, $0) as? String }
                rows.append(.init(role: role, labels: labels, actionable: false, selected: false, depth: depth))
                elements.append(element)
                scopes.append(scope)
                return
            }
            if role == "AXTextField" || role == "AXSecureTextField" {
                let labels = [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute].compactMap { value(element,$0) as? String }
                if labels.contains(where: { AntigravityAccountLabels.matches($0, AntigravityAccountLabels.codeField) }) {
                    rows.append(.init(role: role, labels: labels, actionable: false, selected: false)); elements.append(element); scopes.append(scope)
                }
                return
            }
            guard !["AXTextArea","AXTable","AXOutline"].contains(role) else { return }
            let desc = value(element,kAXDescriptionAttribute) as? String
            let help = pressableRoles.contains(role) ? value(element,kAXHelpAttribute) as? String : nil
            let text = role == "AXStaticText" ? value(element,kAXValueAttribute) as? String : nil
            let labels = [title,desc,help,text].compactMap { $0 }.filter { !$0.isEmpty && $0.count <= 180 }
            if activityOnly, role == "AXLink" { itemURL = value(element, kAXURLAttribute) as? URL }
            var actions: CFArray?
            if !activityOnly, pressableRoles.contains(role) || role == "AXGroup" && !labels.isEmpty {
                AXUIElementCopyActionNames(element,&actions)
            }
            let pressable = (actions as? [String])?.contains(kAXPressAction) == true
            let selected = !activityOnly && ((value(element,kAXSelectedAttribute) as? NSNumber)?.boolValue == true ||
                role == "AXRadioButton" && (value(element,kAXValueAttribute) as? NSNumber)?.boolValue == true)
            rows.append(.init(role: role, labels: labels, actionable: pressable, selected: selected, depth: depth, url: itemURL))
            elements.append(element)
            scopes.append(scope)
            for child in value(element,kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(child,depth+1,scope,insideWeb) }
        }
        walk(unsafeBitCast(window,to:AXUIElement.self),0,nil,false)
        return Frame(view: .init(items: rows), elements: elements, codeScopes: scopes)
    }
}
