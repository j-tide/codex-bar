import XCTest
@testable import codexAppBar

@MainActor
final class AppUpdateAssetTests: XCTestCase {
    private let zipHash = "sha256:" + String(repeating: "a", count: 64)
    private let dmgHash = "sha256:" + String(repeating: "b", count: 64)

    private func row(_ suffix: String, digest: String?) -> String {
        """
        <li data-view-component="true" class="Box-row">
          <div><a href="/j-tide/codex-bar/releases/download/v2026.09.14/codexAppBar-v2026.09.14-release.\(suffix)"><span>Download</span></a></div>
          <div><span>\(digest ?? "")</span></div>
        </li>
        """
    }

    func testZIPDigestBelongsToZIPRegardlessOfAssetOrder() throws {
        let zip = row("zip", digest: zipHash)
        let dmg = row("dmg", digest: dmgHash)
        for html in [dmg + zip, zip + dmg] {
            let asset = try GitHubReleaseClient.installableWebAsset(in: "<ul>\(html)</ul>")
            XCTAssertEqual(asset.url.absoluteString,
                "https://github.com/j-tide/codex-bar/releases/download/v2026.09.14/codexAppBar-v2026.09.14-release.zip")
            XCTAssertEqual(asset.digest, zipHash)
        }
    }

    func testMissingZIPDigestNeverBorrowsAdjacentAssetDigest() throws {
        let zip = row("zip", digest: nil)
        let dmg = row("dmg", digest: dmgHash)
        for html in [dmg + zip, zip + dmg] {
            XCTAssertNil(try GitHubReleaseClient.installableWebAsset(in: html).digest)
        }
    }

    func testSingleZIPStillWorksAndNoZIPIsRejected() throws {
        XCTAssertEqual(try GitHubReleaseClient.installableWebAsset(in: row("zip", digest: zipHash)).digest, zipHash)
        XCTAssertThrowsError(try GitHubReleaseClient.installableWebAsset(in: row("dmg", digest: dmgHash)))
        XCTAssertThrowsError(try GitHubReleaseClient.installableWebAsset(in: "<html>invalid response</html>"))
    }

    func testReleaseDiscoveryKeepsFallbackOrderAndPairsTheDigestWithTheZIP() async throws {
        let tag = "v2026.09.14"
        let base = "https://github.com/j-tide/codex-bar/releases"
        for atomAvailable in [true, false] {
            var requests: [String] = []
            let client = ReleaseTestTransport { request in
                let url = try XCTUnwrap(request.url)
                requests.append(url.lastPathComponent)
                XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "codex-bar/123")
                let finalURL: URL
                let body: String
                if url.host == "api.github.com" { throw URLError(.notConnectedToInternet) }
                if url.path.hasSuffix("releases.atom") {
                    guard atomAvailable else { throw URLError(.badServerResponse) }
                    finalURL = url
                    body = #"<link rel="alternate" href="\#(base)/tag/\#(tag)"/>"#
                } else if url.lastPathComponent == "latest" {
                    finalURL = try XCTUnwrap(URL(string: "\(base)/tag/\(tag)"))
                    body = ""
                } else if url.path.contains("expanded_assets") {
                    finalURL = url
                    body = self.row("dmg", digest: self.dmgHash) + self.row("zip", digest: self.zipHash)
                } else {
                    XCTAssertEqual(request.httpMethod, "HEAD")
                    finalURL = url
                    body = ""
                }
                let response = try XCTUnwrap(HTTPURLResponse(url: finalURL, statusCode: 200, httpVersion: nil,
                                                             headerFields: ["Content-Length": "72"]))
                return (Data(body.utf8), response)
            }
            let release = try await GitHubReleaseClient(currentBundleVersion: "123", httpClient: client).latest()
            XCTAssertEqual(release.tagName, tag)
            XCTAssertEqual(release.assetDigest, zipHash)
            XCTAssertEqual(release.assetSize, 72)
            let lookup = atomAvailable ? ["latest", "releases.atom"] : ["latest", "releases.atom", "latest"]
            XCTAssertEqual(requests, lookup + [tag, release.assetName])
        }
    }

    func testCompletedUpdatePromptOnlyMatchesInstalledBuild() {
        XCTAssertEqual(
            AppUpdateService.pendingInstallState(build: "20260914.2", tagName: "v2026.09.14.2"),
            .completed
        )
        XCTAssertEqual(
            AppUpdateService.pendingInstallState(build: "20260914.1", tagName: "v2026.09.14.2"),
            .waiting
        )
        XCTAssertEqual(
            AppUpdateService.pendingInstallState(build: "20260914.2", tagName: "v2026.09.14.1"),
            .stale
        )
    }

    func testSignatureDowngradeFromSignedToAdHocIsBlocked() {
        XCTAssertFalse(
            AppUpdateService.allowsSignatureTransition(
                from: .signed(teamIdentifier: "TEAM1"),
                to: .adHoc
            )
        )
        XCTAssertFalse(
            AppUpdateService.allowsSignatureTransition(
                from: .signed(teamIdentifier: nil),
                to: .adHoc
            )
        )
        XCTAssertTrue(
            AppUpdateService.allowsSignatureTransition(
                from: .adHoc,
                to: .signed(teamIdentifier: "TEAM1")
            )
        )
        XCTAssertTrue(
            AppUpdateService.allowsSignatureTransition(
                from: .adHoc,
                to: .adHoc
            )
        )
        XCTAssertTrue(
            AppUpdateService.allowsSignatureTransition(
                from: .signed(teamIdentifier: "TEAM1"),
                to: .signed(teamIdentifier: "TEAM1")
            )
        )
        XCTAssertNil(AppUpdateService.signingKind(of: URL(fileURLWithPath: "/nonexistent/codexAppBar.app")))
    }
}

private struct ReleaseTestTransport: HTTPDataClient {
    let respond: (URLRequest) throws -> (Data, URLResponse)

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try respond(request)
    }
}
