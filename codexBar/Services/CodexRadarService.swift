import Combine
import Foundation

@MainActor
final class CodexRadarService: ObservableObject {
    static let shared = CodexRadarService()

    @Published private(set) var intelligence: CodexRadarIntelligenceReport?
    @Published private(set) var snapshot: CodexRadarSnapshot?
    @Published private(set) var lastFetchAt: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var isRefreshing = false

    private let statusURL = URL(string: "https://codexradar.com/current.json")!
    private let websiteURL = URL(string: "https://codexradar.com/")!
    private let refreshInterval: TimeInterval = 15 * 60
    private var timer: Timer?

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    var homepageURL: URL { websiteURL }

    var needsVisibleRefresh: Bool {
        guard !isRefreshing else { return false }
        guard let lastFetchAt else { return true }
        return Date().timeIntervalSince(lastFetchAt) >= refreshInterval
    }

    func start(runImmediately: Bool = true) {
        guard timer == nil else { return }
        if runImmediately {
            Task { await refresh() }
        }
        let timer = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { await self.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        // Reset windows and intelligence scores have independent availability.
        async let reset: () = refreshResetWindow()
        async let quality: () = refreshIntelligence()
        _ = await (reset, quality)
    }

    private func refreshResetWindow() async {
        do {
            let data = try await fetch(statusURL)
            snapshot = try Self.decoder.decode(CodexRadarSnapshot.self, from: data)
        } catch {
            // A failed reset check must not prevent the quality leaderboard loading.
        }
    }

    private func refreshIntelligence() async {
        do {
            // This is the source used by the homepage's current intelligence table.
            // RadarBench remains online, but represents a separate, older benchmark.
            let data = try await fetch(URL(string: "https://codexradar.com/data/codex-four-task-results.json")!)
            intelligence = try CodexRadarFourTaskResults.decode(data).report
            lastFetchAt = Date()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw CodexRadarError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw CodexRadarError.httpStatus(http.statusCode)
        }
        let cache = http.value(forHTTPHeaderField: "X-Radar-Bench-Cache") ?? ""
        if cache.hasPrefix("STALE") || cache == "ERROR" {
            throw CodexRadarError.staleResponse
        }
        return data
    }

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            if let date = InternetTimestamp.date(from: value) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid CodexRadar date: \(value)"
            )
        }
        return decoder
    }()
}
