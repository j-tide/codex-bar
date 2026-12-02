import AppKit
import SwiftUI

struct AntigravityLoginPopover: View {
    @ObservedObject var store: AntigravityStore
    let dismiss: () -> Void
    @State private var code = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            switch store.login {
            case .idle, .starting:
                HStack {
                    ProgressView().controlSize(.small)
                    Text(L.zh ? "正在打开桌面账号设置…" : "Opening desktop account settings…")
                }
            case .waiting(let intent, let step):
                waiting(intent: intent, step: step)
            case .failed(_, let needsAccessibility):
                if needsAccessibility {
                    Button(L.zh ? "打开辅助功能设置" : "Open Accessibility settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                }
            }
            if let issue = store.problem { Text(issue).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            HStack {
                switch store.login {
                case .failed(_, let needsAccessibility):
                    Button(L.zh ? "重试" : "Retry") { Task { await store.retryLogin() } }
                    if !needsAccessibility {
                        Button(L.zh ? "核对桌面" : "Check desktop") { Task { await store.checkDesktop(interactive: true) } }
                    }
                case .waiting:
                    Button(L.zh ? "核对桌面" : "Check desktop") { Task { await store.checkDesktop(interactive: true) } }
                case .idle, .starting: EmptyView()
                }
                Spacer()
                Button(L.cancel) {
                    code = ""
                    store.cancel()
                    dismiss()
                }
            }
        }
        .font(.caption)
        .frame(width: 265, alignment: .leading)
        .padding(14)
        .accessibilityIdentifier("antigravity-login-flow")
        .onChange(of: store.login) { _, next in
            if case .waiting(_, .authorizationCode) = next { return }
            code = ""
        }
        .onDisappear { code = "" }
    }

    private var title: String {
        if case .activate(let identity) = store.login.intent {
            return L.zh ? "切换到 \(identity.email)" : "Switch to \(identity.email)"
        }
        return L.zh ? "添加 Antigravity 账号" : "Add Antigravity account"
    }

    @ViewBuilder private func waiting(intent: AntigravityStore.Intent, step: AntigravityLoginStep) -> some View {
        let target = switch intent { case .add: (L.zh ? "新账号" : "the new account"); case .activate(let identity): identity.email }
        switch step {
        case .authorizationCode:
            Text(L.zh ? "请回填这次 Google 登录返回的一次性授权码。" : "Enter the authorization code from this Google sign-in.")
            HStack {
                SecureField(L.zh ? "一次性授权码" : "Authorization code", text: $code)
                    .onSubmit(submitCode)
                Button(L.zh ? "提交授权码" : "Submit code", action: submitCode)
                    .disabled(code.isEmpty || store.sendingCode)
            }
        case .browser:
            Text(L.zh ? "请在 Google 页面登录 \(target)，等待桌面确认。" : "Sign in to \(target) on Google and wait for desktop confirmation.")
        case .needsDesktop, .selected:
            Text(L.zh ? "等待 Antigravity 桌面核对 \(target)。" : "Waiting for the desktop to confirm \(target).")
        }
        if step != .selected {
            Button(L.zh ? "回官方窗口填写授权码" : "Enter code in official window") { Task { await store.openAuthorizationCode() } }
                .buttonStyle(.borderless)
        }
    }

    private func submitCode() {
        guard !code.isEmpty, !store.sendingCode else { return }
        let submission = code
        code = ""
        Task { await store.submitAuthorizationCode(submission) }
    }
}
