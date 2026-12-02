import AppKit
import Foundation

@MainActor
final class LoginWindow: NSObject, NSApplicationDelegate {
    let window = NSWindow(contentRect: NSRect(x: 20, y: 32, width: 350, height: 230), styleMask: [.titled],
                          backing: .buffered, defer: false)
    let stateFile = URL(fileURLWithPath: CommandLine.arguments[1])
    var account = "alpha@example.test"
    var mode = "account"
    private weak var codeField: NSSecureTextField?

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Antigravity"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.level = .floating
        window.setFrameOrigin(NSPoint(x: 15,y: 24))
        render()
        let menu = NSMenu()
        menu.addItem(withTitle: "Acceptance", action: nil, keyEquivalent: "")
        menu.items[0].submenu = NSMenu(title: "Acceptance")
        NSApp.mainMenu = menu
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let show = self.stateFile.appendingPathExtension("show")
                if FileManager.default.fileExists(atPath: show.path) {
                    try? FileManager.default.removeItem(at: show)
                    self.window.makeKeyAndOrderFront(nil)
                    self.window.orderFrontRegardless()
                }
            }
        }
    }
    func control(_ name: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: name, target: self, action: action)
        button.setAccessibilityLabel(name)
        return button
    }
    func render() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        stack.edgeInsets = NSEdgeInsets(top: 12,left: 14,bottom: 12,right: 14)
        stack.addArrangedSubview(NSTextField(labelWithString: "General"))
        stack.addArrangedSubview(control("Account",#selector(accounts)))
        stack.addArrangedSubview(control("Models",#selector(models)))
        switch mode {
        case "account":
            stack.addArrangedSubview(NSTextField(labelWithString: "Signed in as: "+account))
            stack.addArrangedSubview(control("Sign out",#selector(logout)))
        case "signedOut": stack.addArrangedSubview(control("Sign in with Google",#selector(signin)))
        case "code":
            let field = NSSecureTextField()
            field.placeholderString = "Authorization code"
            field.setAccessibilityLabel("Authorization code")
            stack.addArrangedSubview(field)
            codeField = field
            stack.addArrangedSubview(control("Submit code",#selector(complete)))
        case "models":
            let title = NSTextField(labelWithString: "GEMINI MODELS")
            stack.addArrangedSubview(title)
            stack.addArrangedSubview(NSTextField(labelWithString: "Weekly Limit Remaining 81%"))
            stack.addArrangedSubview(NSTextField(labelWithString: "Five Hour Limit Remaining 62%"))
        default: break
        }
        window.contentView = stack
        try? Data(mode.utf8).write(to: stateFile,options:.atomic)
    }
    @objc func accounts() { if mode == "models" { mode = "account"; render() } }
    @objc func models() { if mode == "account" {mode = "models";render()} }
    @objc func logout() { mode="signedOut";render() }
    @objc func signin() { mode="code";render() }
    @objc func complete() {
        guard codeField?.stringValue == "synthetic-code" else { return }
        codeField?.stringValue = ""
        account = account == "alpha@example.test" ? "beta@example.test" : "alpha@example.test"
        mode="account";render()
    }
}

@main struct NativeLoginFixture {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate=LoginWindow()
        app.setActivationPolicy(.regular)
        app.delegate=delegate
        if CommandLine.arguments.contains("--simulate-browser-return") { exit(2) }
        withExtendedLifetime(delegate){app.run()}
    }
}
