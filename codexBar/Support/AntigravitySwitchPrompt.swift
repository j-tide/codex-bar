import AppKit

@MainActor
enum AntigravitySwitchPrompt {
    static func request(_ account: AntigravityAccount, decide: (AntigravityAccount) -> Bool = confirm,
                        perform: (String) -> Void) {
        guard account.canSelect, decide(account) else { return }
        perform(account.id)
    }

    private static func confirm(_ account: AntigravityAccount) -> Bool {
        let alert = NSAlert()
        alert.messageText = L.zh ? "切换 Antigravity 桌面账号？" : "Switch the Antigravity desktop account?"
        alert.informativeText = L.zh
            ? "目标账号为 \(account.email)。Tools 可能重启 Antigravity 或其后台进程，同机共享 Google 登录的 CLI 和 IDE 也可能受影响。请先保存正在进行的工作。"
            : "Switch to \(account.email). Tools may restart Antigravity or its background processes. Local CLI and IDE sessions sharing Google sign-in may be affected. Save your work first."
        alert.addButton(withTitle: L.cancel)
        alert.addButton(withTitle: L.zh ? "切换桌面账号" : "Switch desktop account")
        return PopupModalPresenter.run { alert.runModal() } == .alertSecondButtonReturn
    }
}
