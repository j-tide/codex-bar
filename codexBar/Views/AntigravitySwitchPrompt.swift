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
