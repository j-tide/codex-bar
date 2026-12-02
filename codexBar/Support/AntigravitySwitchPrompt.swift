import AppKit

@MainActor
enum AntigravitySwitchPrompt {
    static func request(_ account: AntigravityAccount, decide: (AntigravityAccount) -> Bool = confirm,
                        perform: () -> Void) {
        guard decide(account) else { return }
        perform()
    }

    private static func confirm(_ account: AntigravityAccount) -> Bool {
        let alert = NSAlert()
        alert.messageText = L.zh ? "切换 Antigravity 桌面账号？" : "Switch the Antigravity desktop account?"
        alert.informativeText = L.zh
            ? "目标账号为 \(account.email)。系统可能要求在浏览器重新登录 Google。桌面登录变更也可能影响共享登录的本机 CLI 或 IDE。"
            : "Switch to \(account.email). Google may require browser sign-in. Local CLI or IDE sessions sharing this sign-in may also be affected."
        alert.addButton(withTitle: L.cancel)
        alert.addButton(withTitle: L.zh ? "切换桌面账号" : "Switch desktop account")
        return PopupModalPresenter.run { alert.runModal() } == .alertSecondButtonReturn
    }
}
