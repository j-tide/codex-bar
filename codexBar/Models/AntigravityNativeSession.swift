import Foundation

nonisolated struct AntigravityLoginIdentity: Hashable, Codable, Sendable {
    let email: String

    init?(_ text: String) {
        let candidate = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard candidate.utf8.count <= 254, candidate.range(of: #"^[a-z0-9.!#$%&'*+/=?^_{|}~-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)+$"#, options: .regularExpression) != nil else { return nil }
        email = candidate
    }
}

nonisolated enum AntigravitySessionEvidence: Equatable, Sendable {
    case signedIn(AntigravityLoginIdentity)
    case signedOut
    case authorizationCode
    case unavailable
}

nonisolated enum AntigravityLoginStep: Equatable, Sendable {
    case selected
    case browser
    case needsDesktop
    case authorizationCode
}

nonisolated enum AntigravityDesktopObservationMode: Sendable {
    case visibleOnly, runningSettings, interactive
}

nonisolated protocol AntigravityAccountSurface: Sendable {
    func observe(_ mode: AntigravityDesktopObservationMode) async throws -> AntigravitySessionEvidence
    func beginLogin(target: AntigravityLoginIdentity?, replacing: AntigravityLoginIdentity?) async throws -> AntigravityLoginStep
    func focusAuthorizationCode() async throws -> Bool
    func submitAuthorizationCode(_ code: String) async throws
}

nonisolated enum NativeAntigravityError: Error, Equatable {
    case missingDesktop, accessibility, accountView, needsLogin, identityChanged, unavailableQuota, commandTimedOut, activityUnavailable
}

nonisolated enum AntigravityAccountLabels {
    static let settings = ["Settings","Settings…","Preferences","Preferences…","Open settings","User settings","设置","偏好设置","打开设置"]
    static let closeSettings = ["Close","Close settings","关闭","关闭设置"]
    static let account = ["Account","Account settings","Accounts","账户","账号","帐号","账户设置","账号设置"]
    static let models = ["Models","Models & Usage","Models and Usage","Models & Quota","Model quotas","模型","模型与用量","模型和用量","模型与额度","模型配置"]
    static let general = ["General","Appearance","Keyboard Shortcuts","常规","通用","外观","键盘快捷键"]
    static let chooser = ["Switch account","Switch accounts","Change account","Choose an account","切换账号","切换帐号","切换账户","选择账号","选择帐号","选择账户"]
    static let add = ["Add account","Add another account","Use another account","添加账号","添加帐号","添加账户","使用其他账号","使用其他帐号"]
    static let login = ["Sign in","Sign in with Google","Continue with Google","Google OAuth","Log in","登录","登入","使用 Google 登录","通过 Google 继续","使用 Google 账号登录"]
    static let codeField = ["Authorization code", "Paste authorization code", "Enter authorization code", "Paste the authorization code here", "Enter the code from your browser", "授权码", "粘贴授权码", "输入授权码", "粘贴浏览器中的授权码"]
    static let logout = ["Sign out","Log out","Sign out of Antigravity","退出登录","登出","注销账号"]
    static let identity = ["Signed in as","Logged in as","Account email","Email address","当前账号","当前账户","登录邮箱","电子邮件地址","电子邮箱"]

    static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "...", with: "").replacingOccurrences(of: "…", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: ":：")).lowercased()
    }

    static func matches(_ text: String, _ names: [String]) -> Bool {
        let value = normalized(text)
        return names.contains { normalized($0) == value }
    }

    static func labeledEmail(_ text: String, inAccountSettings: Bool = false) -> AntigravityLoginIdentity? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let labels = inAccountSettings ? identity + ["Email"] : identity
        for label in labels {
            guard trimmed.lowercased().hasPrefix(label.lowercased()) else { continue }
            let suffix = trimmed.dropFirst(label.count)
            guard let first = suffix.first, first.isWhitespace || first == ":" || first == "：" else { continue }
            if let email = AntigravityLoginIdentity(String(suffix).trimmingCharacters(in: CharacterSet(charactersIn: ":： \n\t"))) { return email }
        }
        return nil
    }
}
