import Foundation

/// 从 OAuth tokens 解析账号信息，构建 TokenAccount
struct AccountBuilder {
    static func build(from tokens: OAuthTokens) -> TokenAccount {
        let claims = decodeJWT(tokens.accessToken)
        let authClaims = claims["https://api.openai.com/auth"] as? [String: Any] ?? [:]

        let chatgptAccountId = authClaims["chatgpt_account_id"] as? String ?? ""
        // chatgpt_account_user_id = "{user_id}__{account_id}"，team workspace 内唯一标识成员
        let chatgptAccountUserId = authClaims["chatgpt_account_user_id"] as? String ?? ""
        let userId = authClaims["user_id"] as? String ?? ""
        let planType = authClaims["chatgpt_plan_type"] as? String ?? "free"

        // 取 email：优先 id_token，缺失/解析失败时从 access_token 的 profile 兜底
        // （team/SSO 账号导入时可能没有 id_token，但 access_token 一定带 profile.email）
        let idClaims = decodeJWT(tokens.idToken)
        var email = idClaims["email"] as? String ?? ""
        if email.isEmpty {
            let profile = claims["https://api.openai.com/profile"] as? [String: Any] ?? [:]
            email = profile["email"] as? String ?? ""
        }

        // accountId = 去重唯一键。优先 chatgpt_account_user_id（team workspace 内唯一标识成员，
        // 避免同一 workspace 不同成员共享 chatgpt_account_id 时互相覆盖）；
        // 否则退到 chatgpt_account_id > email > user_id。
        let accountId: String
        if !chatgptAccountUserId.isEmpty {
            accountId = chatgptAccountUserId
        } else if !chatgptAccountId.isEmpty {
            accountId = chatgptAccountId
        } else if !email.isEmpty {
            accountId = "email:\(email)"
        } else if !userId.isEmpty {
            accountId = userId
        } else {
            accountId = ""
        }

        let expiresAt = subscriptionActiveUntil(idToken: tokens.idToken)

        // access_token 自身过期
        let tokenExp = claims["exp"] as? Double
        let tokenExpiresAt = tokenExp.map { Date(timeIntervalSince1970: $0) }

        return TokenAccount(
            email: email,
            accountId: accountId,
            chatgptAccountId: chatgptAccountId,
            accessToken: tokens.accessToken,
            refreshToken: tokens.refreshToken,
            idToken: tokens.idToken,
            expiresAt: expiresAt,
            accessTokenExpiresAt: tokenExpiresAt,
            planType: planType
        )
    }

    /// Subscription validity is distinct from JWT exp and quota reset dates.
    static func subscriptionActiveUntil(idToken: String) -> Date? {
        let auth = decodeJWT(idToken)["https://api.openai.com/auth"] as? [String: Any]
        guard let value = auth?["chatgpt_subscription_active_until"] as? String else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    /// 解码 JWT payload（不验签）
    nonisolated static func decodeJWT(_ token: String) -> [String: Any] {
        let parts = token.components(separatedBy: ".")
        guard parts.count >= 2 else { return [:] }
        var base64 = parts[1]
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 { base64 += String(repeating: "=", count: 4 - remainder) }
        guard let data = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return json
    }
}
