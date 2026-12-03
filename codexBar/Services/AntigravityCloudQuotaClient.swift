import Foundation

nonisolated struct AntigravityCloudQuotaResponse: Sendable {
    let observation: AntigravityQuotaObservation
    let accessToken: String
    let accessTokenExpiresAt: Date?
    let projectId: String?
}

nonisolated enum AntigravityCloudQuotaError: LocalizedError, Equatable {
    case invalidRefreshToken
    case unauthorized
    case network(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .invalidRefreshToken:
            return L.zh ? "Antigravity 登录凭证已过期或被撤销，请重新授权。" : "Antigravity credentials expired or were revoked. Please reauthorize."
        case .unauthorized:
            return L.zh ? "Antigravity 授权无效，请重新授权。" : "Antigravity authorization is invalid. Please reauthorize."
        case .network(let message):
            return message
        case .invalidResponse:
            return L.zh ? "Antigravity 额度接口返回格式异常。" : "Unexpected response from Antigravity quota API."
        }
    }
}

nonisolated protocol AntigravityAccountQuotaClient: Sendable {
    func fetchQuota(credentials: AntigravityCredentials, config: AntigravityOAuthConfig, sampled: Date) async throws -> AntigravityCloudQuotaResponse
}

nonisolated final class AntigravityCloudQuotaClient: AntigravityAccountQuotaClient, @unchecked Sendable {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    static let shared = AntigravityCloudQuotaClient()
    private static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!
    private static let loadCodeAssistURL = URL(string: "https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist")!
    private static let fetchModelsURL = URL(string: "https://cloudcode-pa.googleapis.com/v1internal:fetchAvailableModels")!

    private let transport: Transport

    init(transport: Transport? = nil) {
        self.transport = transport ?? { request in
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 20
            config.waitsForConnectivity = false
            let session = URLSession(configuration: config)
            defer { session.finishTasksAndInvalidate() }
            return try await session.data(for: request)
        }
    }

    func fetchQuota(credentials: AntigravityCredentials, config: AntigravityOAuthConfig,
                    sampled: Date = Date()) async throws -> AntigravityCloudQuotaResponse {
        var accessToken = credentials.accessToken
        var expiresAt = credentials.accessTokenExpiresAt

        if !credentials.isAccessTokenUsable(at: sampled) {
            let refreshed = try await refreshAccessToken(refreshToken: credentials.refreshToken, config: config, now: sampled)
            accessToken = refreshed.accessToken
            expiresAt = refreshed.expiresAt
        }

        do {
            return try await queryQuota(
                email: credentials.email,
                accessToken: accessToken,
                expiresAt: expiresAt,
                knownProjectId: credentials.projectId,
                sampled: sampled
            )
        } catch AntigravityCloudQuotaError.unauthorized where credentials.hasRefreshToken {
            let refreshed = try await refreshAccessToken(refreshToken: credentials.refreshToken, config: config, now: sampled)
            return try await queryQuota(
                email: credentials.email,
                accessToken: refreshed.accessToken,
                expiresAt: refreshed.expiresAt,
                knownProjectId: credentials.projectId,
                sampled: sampled
            )
        }
    }

    private func queryQuota(email: String, accessToken: String, expiresAt: Date?,
                            knownProjectId: String?, sampled: Date) async throws -> AntigravityCloudQuotaResponse {
        let assist = try await loadCodeAssist(accessToken: accessToken)
        let projectId = assist.projectId ?? knownProjectId
        if assist.isForbidden {
            let quota = AntigravityQuota(
                groups: nil,
                models: nil,
                lastUpdated: Int64(sampled.timeIntervalSince1970),
                subscriptionTier: assist.subscriptionTier,
                isForbidden: true,
                rawTier: assist.rawTier
            )
            return AntigravityCloudQuotaResponse(
                observation: AntigravityQuotaObservation(email: email, sampled: sampled, quota: quota),
                accessToken: accessToken,
                accessTokenExpiresAt: expiresAt,
                projectId: projectId
            )
        }

        let modelsData = try await fetchAvailableModels(accessToken: accessToken, projectId: projectId)
        let quota = try Self.parseAvailableModels(
            modelsData,
            sampled: sampled,
            rawTier: assist.rawTier,
            subscriptionTier: assist.subscriptionTier
        )
        return AntigravityCloudQuotaResponse(
            observation: AntigravityQuotaObservation(email: email, sampled: sampled, quota: quota),
            accessToken: accessToken,
            accessTokenExpiresAt: expiresAt,
            projectId: projectId
        )
    }

    func refreshAccessToken(refreshToken: String, config: AntigravityOAuthConfig,
                            now: Date = Date()) async throws -> (accessToken: String, expiresAt: Date?) {
        let trimmed = refreshToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AntigravityCloudQuotaError.invalidRefreshToken }

        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet.alphanumerics.union(.init(charactersIn: "-._~"))
        let body = [
            "client_id": config.trimmed.clientId,
            "client_secret": config.trimmed.clientSecret,
            "refresh_token": trimmed,
            "grant_type": "refresh_token",
        ]
        request.httpBody = body
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.value)" }
            .joined(separator: "&")
            .data(using: .utf8)

        let (data, response) = try await transport(request)
        guard let http = response as? HTTPURLResponse else {
            throw AntigravityCloudQuotaError.invalidResponse
        }
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if let error = json["error"] as? String {
            if error == "invalid_grant" || error == "unauthorized_client" {
                throw AntigravityCloudQuotaError.invalidRefreshToken
            }
            if http.statusCode == 400 || http.statusCode == 401 {
                throw AntigravityCloudQuotaError.invalidRefreshToken
            }
            let detail = (json["error_description"] as? String) ?? error
            throw AntigravityCloudQuotaError.network(detail)
        }
        if http.statusCode == 401 {
            throw AntigravityCloudQuotaError.invalidRefreshToken
        }
        guard (200..<300).contains(http.statusCode),
              let accessToken = json["access_token"] as? String,
              !accessToken.isEmpty else {
            throw AntigravityCloudQuotaError.invalidResponse
        }
        let expiresIn = (json["expires_in"] as? NSNumber)?.doubleValue
        return (accessToken, expiresIn.map { now.addingTimeInterval($0) })
    }

    private struct CodeAssistInfo {
        let projectId: String?
        let rawTier: String?
        let subscriptionTier: String?
        let isForbidden: Bool
    }

    private func loadCodeAssist(accessToken: String) async throws -> CodeAssistInfo {
        var request = URLRequest(url: Self.loadCodeAssistURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["metadata": ["ideType": "ANTIGRAVITY"]])

        let (data, response) = try await transport(request)
        guard let http = response as? HTTPURLResponse else {
            throw AntigravityCloudQuotaError.invalidResponse
        }
        if http.statusCode == 401 { throw AntigravityCloudQuotaError.unauthorized }
        if http.statusCode == 403 {
            return CodeAssistInfo(projectId: nil, rawTier: nil, subscriptionTier: nil, isForbidden: true)
        }
        guard (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AntigravityCloudQuotaError.invalidResponse
        }

        let projectId: String?
        if let text = json["cloudaicompanionProject"] as? String, !text.isEmpty {
            projectId = text
        } else if let obj = json["cloudaicompanionProject"] as? [String: Any],
                  let id = obj["id"] as? String, !id.isEmpty {
            projectId = id
        } else {
            projectId = nil
        }

        let paidTier = json["paidTier"] as? [String: Any]
        let currentTier = json["currentTier"] as? [String: Any]
        let rawTier = (paidTier?["id"] as? String) ?? (currentTier?["id"] as? String)
        let subscriptionTier = (paidTier?["name"] as? String) ?? (currentTier?["name"] as? String)
        return CodeAssistInfo(projectId: projectId, rawTier: rawTier, subscriptionTier: subscriptionTier, isForbidden: false)
    }

    private func fetchAvailableModels(accessToken: String, projectId: String?) async throws -> Data {
        var request = URLRequest(url: Self.fetchModelsURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var payload: [String: Any] = [:]
        if let projectId, !projectId.isEmpty {
            payload["project"] = projectId
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await transport(request)
        guard let http = response as? HTTPURLResponse else {
            throw AntigravityCloudQuotaError.invalidResponse
        }
        if http.statusCode == 401 { throw AntigravityCloudQuotaError.unauthorized }
        guard (200..<300).contains(http.statusCode) else {
            throw AntigravityCloudQuotaError.invalidResponse
        }
        return data
    }

    static func parseAvailableModels(_ data: Data, sampled: Date, rawTier: String?,
                                     subscriptionTier: String?) throws -> AntigravityQuota {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let modelsMap = json["models"] as? [String: Any] else {
            throw AntigravityCloudQuotaError.invalidResponse
        }

        var parsedModels: [AntigravityQuota.Model] = []
        var bucketMap: [String: [String: (fraction: Double, reset: String?)]] = [:]

        for modelID in modelsMap.keys.sorted() {
            guard let info = modelsMap[modelID] as? [String: Any],
                  let quotaInfo = info["quotaInfo"] as? [String: Any] else {
                continue
            }
            let resetTime = quotaInfo["resetTime"] as? String
            let rawFraction = (quotaInfo["remainingFraction"] as? NSNumber)?.doubleValue
            // Proto3 omits zero-valued fields on the wire; a quotaInfo with resetTime but no remainingFraction means 0%.
            let fraction: Double?
            if let rawFraction, (0...1).contains(rawFraction) {
                fraction = rawFraction
            } else if resetTime != nil {
                fraction = 0
            } else {
                fraction = nil
            }
            guard let fraction else { continue }

            let displayName = (info["displayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (displayName?.isEmpty == false) ? displayName! : modelID
            parsedModels.append(AntigravityQuota.Model(name: name, percentage: fraction * 100, resetTime: resetTime))

            guard let groupKey = classifyGroup(modelID: modelID, displayName: name) else { continue }
            let window: String
            if let resetTime, let resetDate = try? Date(resetTime, strategy: .iso8601),
               resetDate.timeIntervalSince(sampled) > 24 * 3600 {
                window = "weekly"
            } else {
                window = "5h"
            }

            if let existing = bucketMap[groupKey]?[window] {
                if fraction < existing.fraction || (fraction == existing.fraction && existing.reset == nil) {
                    bucketMap[groupKey, default: [:]][window] = (fraction, resetTime)
                }
            } else {
                bucketMap[groupKey, default: [:]][window] = (fraction, resetTime)
            }
        }

        let groups = ["gemini", "3p"].compactMap { key -> AntigravityQuota.Group? in
            guard let windows = bucketMap[key], !windows.isEmpty else { return nil }
            let buckets = windows.keys.sorted().map { window in
                let value = windows[window]!
                return AntigravityQuota.Bucket(
                    id: "\(key)-\(window)",
                    window: window,
                    remainingFraction: value.fraction,
                    resetTime: value.reset
                )
            }
            return AntigravityQuota.Group(
                displayName: key == "gemini" ? "Gemini" : "Claude / GPT",
                buckets: buckets
            )
        }

        return AntigravityQuota(
            groups: groups.isEmpty ? nil : groups,
            models: parsedModels.isEmpty ? nil : parsedModels,
            lastUpdated: Int64(sampled.timeIntervalSince1970),
            subscriptionTier: subscriptionTier,
            isForbidden: false,
            rawTier: rawTier
        )
    }

    private static func classifyGroup(modelID: String, displayName: String) -> String? {
        let text = (modelID + " " + displayName).lowercased()
        if text.contains("gemini") { return "gemini" }
        if text.contains("claude") || text.contains("gpt") || text.contains("opus")
            || text.contains("sonnet") || text.contains("haiku") || text.contains("o1")
            || text.contains("o3") || text.contains("o4") {
            return "3p"
        }
        return nil
    }
}
