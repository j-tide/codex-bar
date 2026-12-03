import AppKit
import ApplicationServices

@MainActor
enum AntigravitySwitchPrompt {
    static func openAccessibilitySettings() {
        // Register this running copy with macOS only in response to a user action.
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }

    static func promptOAuthConfiguration(
        current: AntigravityOAuthConfig? = AntigravityOAuthConfigStore.load(),
        present: ((NSAlert) -> NSApplication.ModalResponse)? = nil,
        save: (AntigravityOAuthConfig) throws -> Void = { try AntigravityOAuthConfigStore.save($0) }
    ) -> Bool {
        let alert = NSAlert()
        alert.messageText = L.zh ? "配置 Antigravity Google OAuth" : "Configure Antigravity Google OAuth"
        alert.informativeText = L.zh
            ? "添加账号会通过浏览器独立登录 Google 并保存在本地凭证池（0600），不会退出当前 Antigravity 桌面账号。请填写 Google OAuth Client ID 与 Client Secret（也可改用底部「导入」JSON）。"
            : "Adding an account signs in independently in your browser and stores credentials locally (0600) without signing out Antigravity desktop. Enter your Google OAuth Client ID and Client Secret, or use Import JSON."
        alert.addButton(withTitle: L.zh ? "保存并继续登录" : "Save & Sign In")
        alert.addButton(withTitle: L.cancel)

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 82))
        let idLabel = NSTextField(labelWithString: "Client ID")
        idLabel.font = .systemFont(ofSize: 11, weight: .medium)
        idLabel.frame = NSRect(x: 0, y: 64, width: 320, height: 16)
        let idField = NSTextField(frame: NSRect(x: 0, y: 40, width: 320, height: 22))
        idField.placeholderString = "xxxx.apps.googleusercontent.com"
        idField.stringValue = current?.clientId ?? ""

        let secretLabel = NSTextField(labelWithString: "Client Secret")
        secretLabel.font = .systemFont(ofSize: 11, weight: .medium)
        secretLabel.frame = NSRect(x: 0, y: 22, width: 320, height: 16)
        let secretField = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 22))
        secretField.placeholderString = "Client Secret"
        secretField.stringValue = current?.clientSecret ?? ""

        container.addSubview(idLabel)
        container.addSubview(idField)
        container.addSubview(secretLabel)
        container.addSubview(secretField)
        alert.accessoryView = container

        let modalResponse = present?(alert) ?? PopupModalPresenter.run { alert.runModal() }
        guard modalResponse == .alertFirstButtonReturn else { return false }
        let config = AntigravityOAuthConfig(clientId: idField.stringValue, clientSecret: secretField.stringValue).trimmed
        guard config.isValid else { return false }
        do {
            try save(config)
            return true
        } catch {
            return false
        }
    }

    static func request(_ account: AntigravityAccount, decide: (AntigravityAccount) -> Bool = confirm,
                        perform: () -> Void) {
        guard decide(account) else { return }
        perform()
    }

    private static func confirm(_ account: AntigravityAccount) -> Bool {
        let alert = NSAlert()
        alert.messageText = L.zh ? "切换 Antigravity 桌面账号？" : "Switch the Antigravity desktop account?"
        alert.informativeText = L.zh
            ? "目标账号为 \(account.email)。单账号桌面将先退出当前登录，再在浏览器登录 Google。共用登录的本机 CLI 和 IDE 可能受到影响。"
            : "Switch to \(account.email). A single-account desktop signs out before browser sign-in. Other local CLI or IDE sessions sharing this sign-in may be affected."
        alert.addButton(withTitle: L.cancel)
        alert.addButton(withTitle: L.zh ? "切换桌面账号" : "Switch desktop account")
        return PopupModalPresenter.run { alert.runModal() } == .alertSecondButtonReturn
    }
}
