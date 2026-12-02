import AppKit
import ApplicationServices
import Foundation

nonisolated struct AntigravityScreenItem: Sendable {
    let role: String
    let labels: [String]
    let actionable: Bool
    let selected: Bool
    func matches(_ options: [String]) -> Bool { labels.contains { AntigravityAccountLabels.matches($0, options) } }
}

nonisolated struct AntigravityScreen: Sendable {
    let items: [AntigravityScreenItem]

    func button(_ names: [String]) -> Int? {
        items.firstIndex { $0.actionable && $0.matches(names) }
    }
    func index(_ names: [String]) -> Int? { items.firstIndex { $0.matches(names) } }
    var isSettings: Bool {
        index(AntigravityAccountLabels.account) != nil &&
            (index(AntigravityAccountLabels.general) != nil || index(AntigravityAccountLabels.models) != nil)
    }
    var modelQuotaVisible: Bool {
        items.flatMap(\.labels).contains { label in
            let lower = label.lowercased()
            return lower.contains("limit remaining") || lower.contains("额度剩余") || lower.contains("剩余额度")
        }
    }
    var isAccountPage: Bool {
        guard isSettings || index(AntigravityAccountLabels.account) != nil else { return false }
        return button(AntigravityAccountLabels.logout) != nil || items.contains {
            $0.labels.contains { AntigravityAccountLabels.labeledEmail($0) != nil }
        }
    }

    var evidence: AntigravitySessionEvidence {
        guard isAccountPage else {
            return button(AntigravityAccountLabels.login) != nil ? .signedOut : .unavailable
        }
        var identities = Set<AntigravityLoginIdentity>()
        for item in items {
            for label in item.labels {
                if let id = AntigravityAccountLabels.labeledEmail(label) { identities.insert(id) }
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
}

actor AntigravityDesktopAccess: AntigravityAccountSurface {
    static let shared = AntigravityDesktopAccess()
    private static let identifier = "com.google.antigravity"
    private struct Frame {
        let view: AntigravityScreen
        let elements: [AXUIElement]
    }

    func observe(interactive: Bool) async throws -> AntigravitySessionEvidence {
        guard let application = try await desktop(open: interactive) else { return .unavailable }
        let frame = try await accountFrame(application, navigate: interactive)
        return frame.view.evidence
    }

    func beginLogin(target: AntigravityLoginIdentity?, replacing: AntigravityLoginIdentity?) async throws -> AntigravityLoginStep {
        guard let application = try await desktop(open: true) else { throw NativeAntigravityError.missingDesktop }
        var frame = try await accountFrame(application, navigate: true)
        if let target, frame.view.evidence == .signedIn(target) { return .selected }
        if case .signedIn(let observed) = frame.view.evidence, let replacing, observed != replacing {
            throw NativeAntigravityError.identityChanged
        }
        if frame.view.isAccountPage, let chooser = frame.view.button(AntigravityAccountLabels.chooser) {
            try press(frame.elements[chooser])
            frame = try await wait(application) { screen in
                screen.button(AntigravityAccountLabels.add) != nil || target.flatMap { screen.button([$0.email]) } != nil
            }
            if let target, let choice = frame.view.button([target.email]) { try press(frame.elements[choice]); return .selected }
            if let add = frame.view.button(AntigravityAccountLabels.add) { try press(frame.elements[add]); return .browser }
            return .needsDesktop
        }
        if let login = frame.view.button(AntigravityAccountLabels.login) {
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

    private func accountFrame(_ application: NSRunningApplication, navigate: Bool) async throws -> Frame {
        var frame = try read(application)
        if frame.view.evidence != .unavailable || !navigate { return frame }
        if !frame.view.isSettings {
            if let settings = frame.view.button(AntigravityAccountLabels.settings) { try press(frame.elements[settings]) }
            else { try openSettings(application) }
            frame = try await wait(application) { $0.isSettings || $0.evidence != .unavailable }
        }
        if frame.view.evidence == .unavailable, frame.view.isSettings,
           let tab = frame.view.button(AntigravityAccountLabels.account) {
            try press(frame.elements[tab])
            frame = try await wait(application) { $0.evidence != .unavailable || $0.isAccountPage }
        }
        return frame
    }

    private func desktop(open: Bool) async throws -> NSRunningApplication? {
        guard AXIsProcessTrusted() else { throw NativeAntigravityError.accessibility }
        let app = await MainActor.run { NSRunningApplication.runningApplications(withBundleIdentifier: Self.identifier).first }
        if let app {
            if open { _ = await MainActor.run { app.activate(options: []) } }
            return app
        }
        guard open else { return nil }
        return try await Self.launch()
    }

    @MainActor private static func launch() async throws -> NSRunningApplication {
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
        guard !app.isTerminated, let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 43, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 43, keyDown: false) else { throw NativeAntigravityError.accountView }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(app.processIdentifier)
        up.postToPid(app.processIdentifier)
    }

    private func read(_ app: NSRunningApplication) throws -> Frame {
        guard !app.isTerminated else { throw NativeAntigravityError.missingDesktop }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.35)
        func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
            var object: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, attribute as CFString, &object) == .success ? object : nil
        }
        var window = value(root, kAXFocusedWindowAttribute)
        if window == nil { window = (value(root,kAXWindowsAttribute) as? [AXUIElement])?.first }
        guard let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return Frame(view: .init(items: []), elements: []) }
        var rows: [AntigravityScreenItem] = []
        var elements: [AXUIElement] = []
        var visited = Set<AXUIElement>()
        let pressableRoles = ["AXButton","AXRadioButton","AXLink","AXMenuItem","AXPopUpButton","AXCheckBox","AXTab"]
        func walk(_ element: AXUIElement, _ depth: Int) {
            guard depth < 48, rows.count < 2200, visited.insert(element).inserted else { return }
            let role = value(element,kAXRoleAttribute) as? String ?? ""
            guard !["AXTextArea","AXTextField","AXSecureTextField","AXDocument","AXTable","AXOutline"].contains(role) else { return }
            let title = value(element,kAXTitleAttribute) as? String
            let desc = value(element,kAXDescriptionAttribute) as? String
            let help = pressableRoles.contains(role) ? value(element,kAXHelpAttribute) as? String : nil
            let text = role == "AXStaticText" ? value(element,kAXValueAttribute) as? String : nil
            let labels = [title,desc,help,text].compactMap { $0 }.filter { !$0.isEmpty && $0.count <= 180 }
            var actions: CFArray?
            if pressableRoles.contains(role) || role == "AXGroup" && !labels.isEmpty {
                AXUIElementCopyActionNames(element,&actions)
            }
            let pressable = (actions as? [String])?.contains(kAXPressAction) == true
            let selected = (value(element,kAXSelectedAttribute) as? NSNumber)?.boolValue == true ||
                (role == "AXRadioButton" && (value(element,kAXValueAttribute) as? NSNumber)?.boolValue == true)
            rows.append(.init(role: role, labels: labels, actionable: pressable, selected: selected))
            elements.append(element)
            for child in value(element,kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(child,depth+1) }
        }
        walk(unsafeBitCast(window,to:AXUIElement.self),0)
        return Frame(view: .init(items: rows), elements: elements)
    }
}
