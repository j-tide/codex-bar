import Foundation

struct CodexRadarSnapshot: Decodable {
    let monitoredAt: Date?
    let windowOpen: Bool?
    let status: String?
    let window: CodexRadarResetWindow?
    var modelIQ: CodexRadarModelIQ?

    enum CodingKeys: String, CodingKey {
        case monitoredAt = "monitored_at"
        case windowOpen = "window_open"
        case status
        case window
        case modelIQ = "model_iq"
    }
}

struct CodexRadarResetWindow: Decodable {
    let open: Bool?
    let status: String?
    let message: String?
    let openedAt: Date?
    let closedAt: Date?
    let sourceURL: URL?

    enum CodingKeys: String, CodingKey {
        case open
        case status
        case message
        case openedAt = "opened_at"
        case closedAt = "closed_at"
        case sourceURL = "source_url"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        open = try container.decodeIfPresent(Bool.self, forKey: .open)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        message = try container.decodeIfPresent(String.self, forKey: .message)
        openedAt = try container.decodeIfPresent(Date.self, forKey: .openedAt)
        closedAt = try container.decodeIfPresent(Date.self, forKey: .closedAt)

        if let rawSourceURL = try container.decodeIfPresent(String.self, forKey: .sourceURL) {
            sourceURL = URL(string: rawSourceURL)
        } else {
            sourceURL = nil
        }
    }

    var isOpen: Bool {
        if let open { return open }
        return status?.lowercased() == "open"
    }

    var expectedResetAt: Date? {
        if let closedAt { return closedAt }
        return openedAt?.addingTimeInterval(24 * 60 * 60)
    }
}
