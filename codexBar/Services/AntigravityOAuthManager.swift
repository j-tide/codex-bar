import AppKit
import Combine
import Foundation

nonisolated struct AntigravityOAuthConfig: Codable, Equatable, Sendable {
    var clientId: String
    var clientSecret: String

    var trimmed: AntigravityOAuthConfig {
        AntigravityOAuthConfig(
            clientId: clientId.trimmingCharacters(in: .whitespacesAndNewlines),
            clientSecret: clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    var isValid: Bool {
        let normalized = trimmed
        return !normalized.clientId.isEmpty && !normalized.clientSecret.isEmpty
    }
}

nonisolated enum AntigravityOAuthConfigStore {
    static var defaultFile: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("codexAppBar/antigravity-oauth.json")
    }

    static func load(file: URL? = defaultFile,
                     environment: [String: String] = ProcessInfo.processInfo.environment) -> AntigravityOAuthConfig? {
        if let envID = environment["ANTIGRAVITY_OAUTH_CLIENT_ID"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           let envSecret = environment["ANTIGRAVITY_OAUTH_CLIENT_SECRET"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envID.isEmpty, !envSecret.isEmpty {
            return AntigravityOAuthConfig(clientId: envID, clientSecret: envSecret)
        }
        guard let file, let data = try? Data(contentsOf: file),
              let config = try? JSONDecoder().decode(AntigravityOAuthConfig.self, from: data).trimmed,
              config.isValid else {
            return nil
        }
        return config
    }

    static func save(_ config: AntigravityOAuthConfig, to file: URL? = defaultFile) throws {
        let normalized = config.trimmed
        guard normalized.isValid else { throw AntigravityOAuthError.missingClientConfiguration }
        guard let file else { return }
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(normalized).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    static func clear(file: URL? = defaultFile) throws {
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        try FileManager.default.removeItem(at: file)
    }
}

nonisolated struct AntigravityOAuthTokens: Equatable, Sendable {
    let email: String
    let accessToken: String
    let refreshToken: String
    let idToken: String
    let expiresAt: Date?
}

nonisolated enum AntigravityOAuthError: LocalizedError, Equatable {
    case missingClientConfiguration
    case invalidURL
    case noToken
    case emailUnavailable
    case accountMismatch(expected: String, actual: String)
    case cancelled
    case timedOut
    case browserUnavailable
    case callbackUnavailable
    case serverError(String)

    var errorDescription: String? {
        switch self {
        case .missingClientConfiguration:
            return L.zh
                ? "尚未配置 Antigravity Google OAuth 客户端凭证，请填写后重试或使用 JSON 导入。"
                : "Antigravity Google OAuth client credentials are not configured yet. Configure them or import an accounts JSON."
        case .invalidURL:
            return L.zh ? "无效的 Google 授权地址" : "Invalid Google authorization URL"
        case .noToken:
            return L.zh ? "未获取到 Google 授权凭据，请重试" : "No Google credentials received. Please retry."
        case .emailUnavailable:
            return L.zh ? "未能在授权响应中读取到 Google 邮箱" : "Could not read the Google email from the authorization response."
        case .accountMismatch(let expected, let actual):
            return L.zh
                ? "授权账号不匹配：当前需要 \(expected)，但登录了 \(actual)。"
                : "Account mismatch: expected \(expected), but signed in as \(actual)."
        case .cancelled:
            return L.zh ? "已取消授权" : "Authorization cancelled"
        case .timedOut:
            return L.zh ? "Google 授权等待已超时，请重新添加账号" : "Google sign-in timed out. Try adding the account again."
        case .browserUnavailable:
            return L.zh ? "无法打开 Google 授权网页，请重试" : "Could not open the Google sign-in page. Please retry."
        case .callbackUnavailable:
            return L.zh ? "授权回调端口不可用，请结束其他登录流程后重试" : "Authorization callback port unavailable. Finish other sign-in flows and retry."
        case .serverError(let message):
            return L.zh ? "Google 授权失败: \(message)" : "Google sign-in failed: \(message)"
        }
    }
}

@MainActor
final class AntigravityOAuthManager: NSObject, ObservableObject {
    typealias TokenExchanger = @Sendable (_ code: String, _ codeVerifier: String, _ redirectURI: String,
                                          _ config: AntigravityOAuthConfig) async throws -> AntigravityOAuthTokens

    static let shared = AntigravityOAuthManager()
    nonisolated private static let authURL = "https://accounts.google.com/o/oauth2/v2/auth"
    nonisolated private static let tokenURL = "https://oauth2.googleapis.com/token"
    nonisolated private static let userInfoURL = "https://www.googleapis.com/oauth2/v2/userinfo"
    nonisolated private static let callbackPath = "/oauth-callback"
    private static let scopes = [
        "openid",
        "email",
        "profile",
        "https://www.googleapis.com/auth/cloud-platform",
        "https://www.googleapis.com/auth/userinfo.email",
    ].joined(separator: " ")

    private let callbackPort: UInt16
    private let timeout: TimeInterval
    private let configProvider: @Sendable () -> AntigravityOAuthConfig?
    private let openURL: (URL) -> Bool
    private let tokenExchanger: TokenExchanger

    @Published private(set) var isAuthorizing = false
    private var attemptID: UUID?
    private var expectedEmail: String?
    private var codeVerifier = ""
    private var localServer: LocalCallbackServer?
    private var completionHandler: ((Result<AntigravityOAuthTokens, Error>) -> Void)?
    private var timeoutWork: DispatchWorkItem?
    private var exchangeTask: Task<Void, Never>?
    private var receivedCode = false
    private var redirectURI = ""

    init(
        callbackPort: UInt16 = 0,
        timeout: TimeInterval = 180,
        configProvider: @escaping @Sendable () -> AntigravityOAuthConfig? = { AntigravityOAuthConfigStore.load() },
        openURL: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) },
        tokenExchanger: TokenExchanger? = nil
    ) {
        self.callbackPort = callbackPort
        self.timeout = timeout
        self.configProvider = configProvider
        self.openURL = openURL
        self.tokenExchanger = tokenExchanger ?? { code, verifier, redirectURI, config in
            try await AntigravityOAuthManager.exchangeAuthorizationCode(
                code: code, codeVerifier: verifier, redirectURI: redirectURI, config: config
            )
        }
        super.init()
    }

    func startOAuth(replacing expectedEmail: String? = nil,
                    completion: @escaping (Result<AntigravityOAuthTokens, Error>) -> Void) {
        cancelOAuth()
        guard let config = configProvider(), config.isValid else {
            completion(.failure(AntigravityOAuthError.missingClientConfiguration))
            return
        }
        let id = UUID()
        attemptID = id
        self.expectedEmail = expectedEmail.flatMap { AntigravityLoginIdentity($0)?.email }
        completionHandler = completion
        isAuthorizing = true
        receivedCode = false
        codeVerifier = OAuthPKCE.generateCodeVerifier()
        let state = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let server = LocalCallbackServer(port: callbackPort, callbackPath: Self.callbackPath)
        localServer = server
        do {
            try server.start(expectedState: state) { [weak self] code in
                guard let self, self.attemptID == id, !self.receivedCode else { return }
                self.receivedCode = true
                self.exchangeCode(code, config: config.trimmed, id: id)
            }
        } catch {
            finish(.failure(AntigravityOAuthError.callbackUnavailable), id: id)
            return
        }
        redirectURI = "http://localhost:\(server.listeningPort)\(Self.callbackPath)"
        var components = URLComponents(string: Self.authURL)!
        var items = [
            URLQueryItem(name: "client_id", value: config.trimmed.clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "code_challenge", value: OAuthPKCE.generateCodeChallenge(from: codeVerifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
        ]
        if let hint = self.expectedEmail {
            items.append(URLQueryItem(name: "login_hint", value: hint))
        }
        components.queryItems = items
        guard let url = components.url else {
            finish(.failure(AntigravityOAuthError.invalidURL), id: id)
            return
        }
        let expiration = DispatchWorkItem { [weak self] in
            self?.finish(.failure(AntigravityOAuthError.timedOut), id: id)
        }
        timeoutWork = expiration
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: expiration)
        guard openURL(url) else {
            finish(.failure(AntigravityOAuthError.browserUnavailable), id: id)
            return
        }
    }

    func cancelOAuth() {
        guard let id = attemptID else { return }
        finish(.failure(AntigravityOAuthError.cancelled), id: id)
    }

    private func exchangeCode(_ code: String, config: AntigravityOAuthConfig, id: UUID) {
        guard attemptID == id else { return }
        let verifier = codeVerifier
        let redirect = redirectURI
        let exchanger = tokenExchanger
        let expected = expectedEmail
        exchangeTask = Task { [weak self] in
            do {
                let tokens = try await exchanger(code, verifier, redirect, config)
                try Task.checkCancellation()
                guard let self, self.attemptID == id else { return }
                guard let identity = AntigravityLoginIdentity(tokens.email) else {
                    self.finish(.failure(AntigravityOAuthError.emailUnavailable), id: id)
                    return
                }
                if let expected, expected != identity.email {
                    self.finish(.failure(AntigravityOAuthError.accountMismatch(expected: expected, actual: identity.email)), id: id)
                    return
                }
                let normalized = AntigravityOAuthTokens(
                    email: identity.email,
                    accessToken: tokens.accessToken,
                    refreshToken: tokens.refreshToken,
                    idToken: tokens.idToken,
                    expiresAt: tokens.expiresAt
                )
                self.finish(.success(normalized), id: id)
            } catch is CancellationError {
                return
            } catch {
                guard let self, self.attemptID == id else { return }
                self.finish(.failure(error), id: id)
            }
        }
    }

    private func finish(_ result: Result<AntigravityOAuthTokens, Error>, id: UUID) {
        guard attemptID == id else { return }
        attemptID = nil
        expectedEmail = nil
        timeoutWork?.cancel()
        timeoutWork = nil
        exchangeTask?.cancel()
        exchangeTask = nil
        localServer?.stop()
        localServer = nil
        codeVerifier = ""
        isAuthorizing = false
        let completion = completionHandler
        completionHandler = nil
        completion?(result)
    }

    nonisolated static func exchangeAuthorizationCode(code: String, codeVerifier: String, redirectURI: String,
                                                      config: AntigravityOAuthConfig) async throws -> AntigravityOAuthTokens {
        guard let url = URL(string: tokenURL) else { throw AntigravityOAuthError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet.alphanumerics.union(.init(charactersIn: "-._~"))
        let body = [
            "client_id": config.clientId,
            "client_secret": config.clientSecret,
            "code": code,
            "code_verifier": codeVerifier,
            "redirect_uri": redirectURI,
            "grant_type": "authorization_code",
        ]
        request.httpBody = body
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.value)" }
            .joined(separator: "&")
            .data(using: .utf8)

        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.timeoutIntervalForRequest = 30
        sessionConfig.waitsForConnectivity = false
        let session = URLSession(configuration: sessionConfig)
        defer { session.finishTasksAndInvalidate() }

        let (data, _) = try await session.data(for: request)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AntigravityOAuthError.noToken
        }
        if let error = json["error"] as? String {
            let description = (json["error_description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let message = (description?.isEmpty == false) ? "\(error): \(description!)" : error
            throw AntigravityOAuthError.serverError(message)
        }
        guard let accessToken = json["access_token"] as? String, !accessToken.isEmpty,
              let refreshToken = json["refresh_token"] as? String, !refreshToken.isEmpty else {
            throw AntigravityOAuthError.noToken
        }
        let idToken = json["id_token"] as? String ?? ""
        let expiresIn = (json["expires_in"] as? NSNumber)?.doubleValue
        let expiresAt = expiresIn.map { Date().addingTimeInterval($0) }

        var email = (AccountBuilder.decodeJWT(idToken)["email"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if email == nil || email?.isEmpty == true {
            email = try await fetchUserEmail(accessToken: accessToken, session: session)
        }
        guard let resolvedEmail = email.flatMap({ AntigravityLoginIdentity($0)?.email }) else {
            throw AntigravityOAuthError.emailUnavailable
        }
        return AntigravityOAuthTokens(
            email: resolvedEmail,
            accessToken: accessToken,
            refreshToken: refreshToken,
            idToken: idToken,
            expiresAt: expiresAt
        )
    }

    nonisolated private static func fetchUserEmail(accessToken: String, session: URLSession) async throws -> String? {
        guard let url = URL(string: userInfoURL) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return json["email"] as? String
    }
}
