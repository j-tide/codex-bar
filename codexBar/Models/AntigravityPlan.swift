import Foundation

nonisolated enum AntigravityPlan: Equatable, Codable, Sendable {
    case ultra20x, ultra5x, ultra, pro, plus, free, other(String)

    var title: String {
        switch self {
        case .ultra20x: "ULTRA 20x"
        case .ultra5x: "ULTRA 5x"
        case .ultra: "ULTRA"
        case .pro: "PRO"
        case .plus: "PLUS"
        case .free: "FREE"
        case .other(let name): name
        }
    }

    static func resolve(rawTier: String?, name: String?) -> Self? {
        let raw = rawTier.flatMap(known)
        if let raw, raw != .ultra { return raw }
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return raw }
        if raw == .ultra {
            switch known(name) { case .ultra20x: return .ultra20x; case .ultra5x: return .ultra5x; default: return .ultra }
        }
        if let tier = known(name) { return tier }
        return name.lowercased().hasPrefix("g1-") ? nil : .other(name)
    }

    private static func known(_ value: String) -> Self? {
        var key = value.lowercased().replacingOccurrences(of: "×", with: "x").filter { $0.isLetter || $0.isNumber }
        if key.hasPrefix("googleai") { key.removeFirst("googleai".count) }
        switch key {
        case "g1ultratier", "ultra20x": return .ultra20x
        case "g1ultralitetier", "ultra5x": return .ultra5x
        case "ultra": return .ultra
        case "g1protier", "pro": return .pro
        case "g1plustier", "plus": return .plus
        case "g1freetier", "freetier", "free": return .free
        default: return nil
        }
    }
}
