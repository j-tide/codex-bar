import Combine
import Foundation

@MainActor
final class GeminiRadarService: ObservableObject {
    static let shared = GeminiRadarService()
    @Published private(set) var report: GeminiRadarRound?
    @Published private(set) var lastError: String?
    @Published private(set) var isRefreshing = false
    private(set) var fetchedAt: Date?
    private let fetch: () async throws -> Data
    private var activeFetch: Task<Void, Never>?
    private let cacheURL: URL?
    private struct Cache: Codable { let date: Date; let data: Data }

    init(cacheURL: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("codexAppBar/gemini-radar-v1.json"),
         fetch: (() async throws -> Data)? = nil) {
        self.cacheURL = cacheURL
        self.fetch = fetch ?? {
            var request = URLRequest(url: URL(string: "https://geminiradar.com/model-iq-data.json")!)
            request.timeoutInterval = 15
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            return data
        }
        if let cacheURL, let data = try? Data(contentsOf: cacheURL),
           let cache = try? JSONDecoder().decode(Cache.self, from: data),
           let round = try? GeminiRadarRound.decode(cache.data) {
            report = round
            fetchedAt = cache.date
        }
    }

    func refresh(force: Bool = true) async {
        if let activeFetch { await activeFetch.value; return }
        if !force, let fetchedAt, Date().timeIntervalSince(fetchedAt) < 900 { return }
        isRefreshing = true
        let task = Task { await self.fetchRound() }
        activeFetch = task
        await task.value
    }

    private func fetchRound() async {
        defer { isRefreshing = false; activeFetch = nil }
        do {
            let data = try await fetch()
            let decoded = try GeminiRadarRound.decode(data)
            try Task.checkCancellation()
            let now = Date()
            report = decoded
            fetchedAt = now
            lastError = nil
            if let cacheURL, let encoded = try? JSONEncoder().encode(Cache(date: now, data: data)) {
                try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? encoded.write(to: cacheURL, options: .atomic)
            }
        } catch {
            if !Task.isCancelled { lastError = error.localizedDescription }
        }
    }
}
