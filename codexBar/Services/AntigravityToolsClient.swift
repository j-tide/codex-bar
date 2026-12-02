import Foundation
import Security

nonisolated enum AntigravityToolsError: LocalizedError, Equatable {
    case invalidConnection, unauthorized, busy, invalidResponse, http(Int), keychain(OSStatus)

    var errorDescription: String? {
        let chinese = L.zh
        switch self {
        case .invalidConnection: return chinese ? "请输入有效的本机端口和管理密钥。" : "Enter a valid local port and admin key."
        case .unauthorized: return chinese ? "Tools 拒绝了管理密钥，请检查连接设置。" : "Tools rejected the admin key. Check connection settings."
        case .busy: return chinese ? "Tools 正在切换账号，请稍后核对。" : "Tools is switching accounts. Check again shortly."
        case .invalidResponse: return chinese ? "Tools 返回了无法识别的数据。" : "Tools returned an unrecognized response."
        case .http(let status): return chinese ? "Tools 请求失败（HTTP \(status)）。" : "Tools request failed (HTTP \(status))."
        case .keychain(let status): return chinese ? "无法访问连接密钥（\(status)）。" : "Could not access the connection key (\(status))."
        }
    }
}

nonisolated private final class LocalToolsRedirectPolicy: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

nonisolated struct AntigravityToolsClient: Sendable {
    let port: Int
    private let key: String
    private let session: URLSession
    private static let localSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.connectionProxyDictionary = ["HTTPEnable": false, "HTTPSEnable": false, "SOCKSEnable": false]
        return URLSession(configuration: config, delegate: LocalToolsRedirectPolicy(), delegateQueue: nil)
    }()

    init(port: Int, key: String, session: URLSession? = nil) throws {
        guard (1...65535).contains(port), !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              key.rangeOfCharacter(from: .controlCharacters) == nil else { throw AntigravityToolsError.invalidConnection }
        self.port = port
        self.key = key
        self.session = session ?? Self.localSession
    }

    func makeRequest(_ path: [String], body: Data? = nil, timeout: TimeInterval = 15) throws -> URLRequest {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_~."))
        let segments = try path.map { segment in
            guard !segment.isEmpty, segment != ".", segment != "..",
                  let escaped = segment.addingPercentEncoding(withAllowedCharacters: allowed) else {
                throw AntigravityToolsError.invalidConnection
            }
            return escaped
        }
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = port
        components.percentEncodedPath = "/api/" + segments.joined(separator: "/")
        guard let url = components.url else { throw AntigravityToolsError.invalidConnection }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue(key, forHTTPHeaderField: "x-admin-token")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    func data(_ path: [String], body: Data? = nil, timeout: TimeInterval = 15) async throws -> Data {
        let (data, response) = try await session.data(for: makeRequest(path, body: body, timeout: timeout))
        guard let http = response as? HTTPURLResponse else { throw AntigravityToolsError.invalidResponse }
        switch http.statusCode {
        case 200..<300: return data
        case 401, 403: throw AntigravityToolsError.unauthorized
        case 409: throw AntigravityToolsError.busy
        default: throw AntigravityToolsError.http(http.statusCode)
        }
    }
}

nonisolated enum AntigravityConnectionKey {
    private static func query(port: Int) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "codex-bar.antigravity-tools.local",
         kSecAttrAccount as String: String(port)]
    }

    static func read(port: Int) throws -> String? {
        var request = query(port: port)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data, let key = String(data: data, encoding: .utf8) else {
            throw AntigravityToolsError.keychain(status)
        }
        return key
    }

    static func set(_ key: String?, port: Int) throws {
        let request = query(port: port)
        var status: OSStatus
        if let key {
            let data = Data(key.utf8)
            status = SecItemUpdate(request as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            if status == errSecItemNotFound {
                var item = request
                item[kSecValueData as String] = data
                item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                status = SecItemAdd(item as CFDictionary, nil)
            }
        } else {
            status = SecItemDelete(request as CFDictionary)
            if status == errSecItemNotFound { return }
        }
        guard status == errSecSuccess else { throw AntigravityToolsError.keychain(status) }
    }
}
