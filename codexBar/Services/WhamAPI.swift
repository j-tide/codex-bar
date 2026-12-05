import Foundation

struct WhamAPI {
    private let usageURL = "https://chatgpt.com/backend-api/wham/usage"
    private let resetCreditsURL = "https://chatgpt.com/backend-api/wham/rate-limit-reset-credits"
    let httpClient: HTTPDataClient
    let now: () -> Date

    /// 查询单个账号的 wham usage
    func fetchUsage(snapshot: CredentialSnapshot) async throws -> WhamUsageResult {
        var request = accountRequest(url: URL(string: usageURL)!, snapshot: snapshot)
        request.setValue("https://chatgpt.com/codex/settings/usage", forHTTPHeaderField: "Referer")

        let data = try await quotaData(for: request)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw WhamError.parseError
        }
        return try WhamPayload.parseUsage(json)
    }

    /// 查询官方 banked reset 次数和到期时间
    func fetchResetCredits(snapshot: CredentialSnapshot) async throws -> WhamResetCreditsResult {
        var request = accountRequest(url: URL(string: resetCreditsURL)!, snapshot: snapshot)
        request.setValue("codex-1", forHTTPHeaderField: "OpenAI-Beta")
        request.setValue("Codex Desktop", forHTTPHeaderField: "originator")
        request.setValue("https://chatgpt.com/codex/settings/usage", forHTTPHeaderField: "Referer")

        let data = try await quotaData(for: request)
        return try WhamPayload.resetCredits(data)
    }

    /// 查询账号所属组织名称
    func fetchOrgName(snapshot: CredentialSnapshot) async -> String? {
        let urlStr = "https://chatgpt.com/backend-api/accounts/check/v4-2023-04-27?timezone_offset_min=-480"
        guard let url = URL(string: urlStr) else { return nil }
        let request = accountRequest(url: url, snapshot: snapshot)
        guard let (data, _) = try? await httpClient.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accounts = json["accounts"] as? [String: Any],
              let entry = accounts[snapshot.chatgptAccountId] as? [String: Any],
              let acct = entry["account"] as? [String: Any],
              let name = acct["name"] as? String else { return nil }
        return name
    }

    func fetchSubscription(snapshot: CredentialSnapshot) async throws -> SubscriptionBilling {
        var components = URLComponents(string: "https://chatgpt.com/backend-api/subscriptions")!
        components.queryItems = [URLQueryItem(name: "account_id", value: snapshot.chatgptAccountId)]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.timeoutInterval = 6
        request.setValue("Bearer \(snapshot.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(snapshot.chatgptAccountId, forHTTPHeaderField: "ChatGPT-Account-ID")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://chatgpt.com/", forHTTPHeaderField: "Referer")
        let (data, response) = try await httpClient.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw WhamError.invalidResponse }
        guard http.statusCode == 200 else { throw WhamError.httpError(http.statusCode) }
        guard let billing = SubscriptionBilling.parse(data, checkedAt: now()) else { throw WhamError.parseError }
        return billing
    }

    func fetchProfile(snapshot: CredentialSnapshot) async throws -> CodexAccountProfile? {
        var request = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/profiles/me")!)
        request.timeoutInterval = 6
        request.setValue("Bearer \(snapshot.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(snapshot.chatgptAccountId, forHTTPHeaderField: "ChatGPT-Account-ID")
        request.setValue("codex-1", forHTTPHeaderField: "OpenAI-Beta")
        request.setValue("Codex Desktop", forHTTPHeaderField: "originator")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await httpClient.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return CodexAccountProfile.parse(data, checkedAt: now())
    }

    private func quotaData(for request: URLRequest) async throws -> Data {
        let (data, response) = try await httpClient.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw WhamError.invalidResponse }
        switch http.statusCode {
        case 200: return data
        case 401: throw WhamError.unauthorized
        case 402: throw WhamError.deactivatedWorkspace
        case 403: throw WhamError.forbidden
        default: throw WhamError.httpError(http.statusCode)
        }
    }

    private func accountRequest(url: URL, snapshot: CredentialSnapshot) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("Bearer \(snapshot.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(snapshot.chatgptAccountId, forHTTPHeaderField: "chatgpt-account-id")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN", forHTTPHeaderField: "oai-language")
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36",
            forHTTPHeaderField: "User-Agent"
        )
        return request
    }
}
