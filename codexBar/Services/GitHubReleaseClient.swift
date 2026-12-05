import Foundation

struct GitHubReleaseClient {
    let currentBundleVersion: String
    var httpClient: HTTPDataClient = URLSessionHTTPDataClient()

    private static let latestReleaseURL = URL(string: "https://api.github.com/repos/j-tide/codex-bar/releases/latest")!
    private static let releasesAtomURL = URL(string: "https://github.com/j-tide/codex-bar/releases.atom")!
    private static let latestReleasePageURL = URL(string: "https://github.com/j-tide/codex-bar/releases/latest")!
    private static let githubBaseURL = URL(string: "https://github.com")!

    func latest() async throws -> AppUpdateRelease {
        let response: GitHubReleaseResponse
        do {
            response = try await fetchLatestReleaseFromAPI()
        } catch {
            do { response = try await fetchLatestReleaseFromAtom() }
            catch { response = try await fetchLatestReleaseFromLatestPage() }
        }
        guard let release = response.installableRelease else { throw AppUpdateError.noInstallableAsset }
        return release
    }

    private func fetchLatestReleaseFromAPI() async throws -> GitHubReleaseResponse {
        var request = URLRequest(url: Self.latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("codex-bar/\(currentBundleVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await httpClient.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AppUpdateError.invalidReleaseResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw AppUpdateError.badServerStatus(httpResponse.statusCode)
        }

        return try JSONDecoder().decode(GitHubReleaseResponse.self, from: data)
    }

    private func fetchLatestReleaseFromAtom() async throws -> GitHubReleaseResponse {
        var request = URLRequest(url: Self.releasesAtomURL)
        request.timeoutInterval = 20
        request.setValue("codex-bar/\(currentBundleVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await httpClient.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode),
              let xml = String(data: data, encoding: .utf8),
              let href = Self.firstMatch(
                in: xml,
                pattern: #"<link rel="alternate"[^>]+href="([^"]+/releases/tag/[^"]+)""#
              ),
              let htmlURL = URL(string: href),
              let tagName = Self.releaseTagName(from: htmlURL) else {
            throw AppUpdateError.invalidReleaseResponse
        }

        let asset = try await fetchInstallableAssetFromWeb(tagName: tagName)
        return GitHubReleaseResponse(
            tagName: tagName,
            name: "codex-bar \(tagName)",
            assets: [asset]
        )
    }

    private func fetchLatestReleaseFromLatestPage() async throws -> GitHubReleaseResponse {
        var latestRequest = URLRequest(url: Self.latestReleasePageURL)
        latestRequest.timeoutInterval = 20
        latestRequest.setValue("codex-bar/\(currentBundleVersion)", forHTTPHeaderField: "User-Agent")

        let (_, latestResponse) = try await httpClient.data(for: latestRequest)
        guard let httpResponse = latestResponse as? HTTPURLResponse,
              (200..<400).contains(httpResponse.statusCode),
              let finalURL = httpResponse.url,
              let tagName = Self.releaseTagName(from: finalURL) else {
            throw AppUpdateError.invalidReleaseResponse
        }

        let asset = try await fetchInstallableAssetFromWeb(tagName: tagName)
        return GitHubReleaseResponse(
            tagName: tagName,
            name: "codex-bar \(tagName)",
            assets: [asset]
        )
    }

    private func fetchInstallableAssetFromWeb(tagName: String) async throws -> GitHubReleaseAsset {
        let escapedTag = tagName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? tagName
        guard let assetsURL = URL(string: "https://github.com/j-tide/codex-bar/releases/expanded_assets/\(escapedTag)") else {
            throw AppUpdateError.invalidReleaseResponse
        }

        var request = URLRequest(url: assetsURL)
        request.timeoutInterval = 20
        request.setValue("codex-bar/\(currentBundleVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await httpClient.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            throw AppUpdateError.invalidReleaseResponse
        }

        let (assetURL, digest) = try Self.installableWebAsset(in: html)
        let size = await fetchAssetSize(at: assetURL)
        return GitHubReleaseAsset(
            name: assetURL.lastPathComponent,
            size: size,
            browserDownloadURL: assetURL,
            digest: digest
        )
    }

    /// GitHub renders one list item per asset. Never pair a ZIP URL with
    /// a page-wide digest: another asset (such as the DMG) may appear first.
    static func installableWebAsset(in html: String) throws -> (url: URL, digest: String?) {
        let rows = try NSRegularExpression(pattern: #"(?is)<li\b[^>]*>.*?</li\s*>"#)
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        for match in rows.matches(in: html, range: range) {
            guard let rowRange = Range(match.range, in: html) else { continue }
            let row = String(html[rowRange])
            guard let href = firstMatch(in: row,
                pattern: #"href="([^"]*/releases/download/[^"]*/codexAppBar-[^"]+\.zip)""#) else { continue }
            guard let url = URL(string: href, relativeTo: githubBaseURL)?.absoluteURL else {
                throw AppUpdateError.invalidReleaseResponse
            }
            let digest = firstMatch(in: row, pattern: #"(sha256:[a-fA-F0-9]{64})"#)
            return (url, digest)
        }
        throw AppUpdateError.noInstallableAsset
    }

    private func fetchAssetSize(at url: URL) async -> Int64 {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 20
        request.setValue("codex-bar/\(currentBundleVersion)", forHTTPHeaderField: "User-Agent")

        guard let (_, response) = try? await httpClient.data(for: request),
              let httpResponse = response as? HTTPURLResponse,
              (200..<400).contains(httpResponse.statusCode),
              httpResponse.expectedContentLength > 0 else {
            return 0
        }
        return httpResponse.expectedContentLength
    }

    private static func releaseTagName(from url: URL) -> String? {
        let components = url.pathComponents
        guard let tagIndex = components.firstIndex(of: "tag"),
              components.indices.contains(tagIndex + 1) else {
            return nil
        }
        let tagName = components[tagIndex + 1]
        return tagName.isEmpty ? nil : tagName
    }

    private static func firstMatch(in text: String, pattern: String) -> String? {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = expression.firstMatch(in: text, range: range) else { return nil }
        let captureIndex = match.numberOfRanges > 1 ? 1 : 0
        guard let captureRange = Range(match.range(at: captureIndex), in: text) else { return nil }
        return String(text[captureRange])
    }
}

private struct GitHubReleaseResponse: Decodable {
    let tagName: String
    let name: String?
    let assets: [GitHubReleaseAsset]

    var installableRelease: AppUpdateRelease? {
        let selectedAsset = assets.first { asset in
            asset.name.hasPrefix("codexAppBar-") && asset.name.hasSuffix(".zip")
        } ?? assets.first { $0.name.hasSuffix(".zip") }

        guard let asset = selectedAsset else { return nil }
        return AppUpdateRelease(
            tagName: tagName,
            title: name ?? tagName,
            assetName: asset.name,
            assetURL: asset.browserDownloadURL,
            assetSize: asset.size,
            assetDigest: asset.digest
        )
    }

    private enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case assets
    }
}

private struct GitHubReleaseAsset: Decodable {
    let name: String
    let size: Int64
    let browserDownloadURL: URL
    let digest: String?

    private enum CodingKeys: String, CodingKey {
        case name
        case size
        case browserDownloadURL = "browser_download_url"
        case digest
    }
}
