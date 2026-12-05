import Foundation

/// Local metadata decoded from a JWT payload. A claim is not proof of authentication.
nonisolated struct TokenClaims {
    private let fields: [String: Any]

    init(_ token: String) {
        let parts = token.split(separator: ".", maxSplits: 2, omittingEmptySubsequences: false)
        self.init(encodedPayload: parts.dropFirst().first ?? "")
    }

    init(encodedPayload: Substring) {
        var base64 = encodedPayload.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        if let data = Data(base64Encoded: base64),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            fields = object
        } else {
            fields = [:]
        }
    }

    var auth: [String: Any] { fields["https://api.openai.com/auth"] as? [String: Any] ?? [:] }
    var email: String? { fields["email"] as? String }
    var profileEmail: String? { (fields["https://api.openai.com/profile"] as? [String: Any])?["email"] as? String }

    var subscriptionActiveUntil: Date? {
        (auth["chatgpt_subscription_active_until"] as? String).flatMap(InternetTimestamp.date(from:))
    }

    var issuedAt: Date? {
        date(for: "iat", acceptingNumericStrings: true) ?? date(for: "nbf", acceptingNumericStrings: true)
    }

    func date(for name: String, acceptingNumericStrings: Bool = false) -> Date? {
        let value = fields[name]
        if let seconds = value as? Double { return Date(timeIntervalSince1970: seconds) }
        if acceptingNumericStrings, let number = value as? NSNumber { return Date(timeIntervalSince1970: number.doubleValue) }
        if acceptingNumericStrings, let text = value as? String, let seconds = Double(text) {
            return Date(timeIntervalSince1970: seconds)
        }
        return nil
    }
}
