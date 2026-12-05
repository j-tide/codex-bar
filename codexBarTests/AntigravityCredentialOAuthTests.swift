import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct AntigravityCredentialOAuthTests {
    @Test func extractsRefreshTokensFromTextAndJSONWithoutDuplicates() {
        let first = "1//" + "unit_first"
        let second = "1//" + "unit-second"
        #expect(AntigravityRefreshTokenInput.tokens(in: first) == [first])
        #expect(AntigravityRefreshTokenInput.tokens(in: "First: \(first)\n<\(second)> \(first)") == [first, second])
        let json = #"[{"refresh_token": "1\u002f\/unit_first"}, {"token": {"refresh_token": "\#(second)"}}]"#
        #expect(AntigravityRefreshTokenInput.tokens(in: json) == [first, second])
        #expect(AntigravityRefreshTokenInput.tokens(in: "1//… https://example.test/path1//example").isEmpty)
    }

    @Test func refreshTokenImportUsesAnIsolatedToolsLibraryAndSavesVerifiedAccounts() async throws {
        let first = "1//" + "unit_verified"
        let second = "1//" + "unit_rejected"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let executable = folder.appendingPathComponent("tools")
        let script = #"""
        #!/bin/sh
        set -eu
        script_dir=$(/usr/bin/dirname "$0")
        stage=arguments
        trap 'printf "%s" "$stage" > "$script_dir/tools-checkpoint"' EXIT
        test "$1" = import
        stage=environment
        test "$PWD" -ef "$ABV_DATA_DIR"
        test "$ABV_DATA_DIR_POINTER_FILE" = "$ABV_DATA_DIR/data-location"
        test "$ABV_SILENT_MODE" = 1
        stage=permissions
        test "$(/usr/bin/stat -f %Lp "$ABV_DATA_DIR")" = 700
        test "$(/usr/bin/stat -f %Lp "$2")" = 600
        stage=input
        /usr/bin/grep -Fq '\#(first)' "$2"
        /usr/bin/grep -Fq '\#(second)' "$2"
        stage=output
        printf '%s' "$ABV_DATA_DIR" > "$script_dir/scratch-path"
        /bin/mkdir accounts
        /bin/cat > accounts.json <<'JSON'
        {"accounts":[{"id":"12345678-1234-1234-1234-123456789abc","email":"verified@example.test"},{"id":"12345678-1234-1234-1234-123456789abd","email":"other@example.test"}]}
        JSON
        /bin/cat > accounts/12345678-1234-1234-1234-123456789abc.json <<'JSON'
        {"email":"Verified@Example.Test","token":{"refresh_token":"\#(first)","access_token":"unit_access","expiry_timestamp":1800000000},"quota":{"last_updated":1700000000,"models":[{"name":"Gemini","percentage":60}]}}
        JSON
        /bin/cat > accounts/12345678-1234-1234-1234-123456789abd.json <<'JSON'
        {"email":"other@example.test","token":{"refresh_token":"unrequested","access_token":"other_access"}}
        JSON
        stage=done
        """#
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)

        let file = folder.appendingPathComponent("antigravity-accounts.json")
        let library = AntigravityAccountLibrary(file: file)
        let identity = try #require(AntigravityLoginIdentity("verified@example.test"))
        let store = AntigravityStore(library: library, now: { Date(timeIntervalSince1970: 1_700_001_000) })
        let result = try await store.importRefreshTokens("\(first)\n\(second)\n\(first)") { tokens in
            #expect(store.isImportingRefreshTokens)
            #expect(tokens == [first, second])
            do {
                return try await AntigravityToolsSwitch.importRefreshTokens(tokens, executable: executable)
            } catch {
                let checkpoint = folder.appendingPathComponent("tools-checkpoint")
                let stage = try? String(contentsOf: checkpoint, encoding: .utf8)
                Issue.record("Tools fixture stage: \(stage ?? "not started")")
                throw error
            }
        }

        #expect(result.verified == 1)
        #expect(result.failed == 1)
        #expect(!store.isImportingRefreshTokens)
        #expect(store.currentAccount == nil)
        #expect(store.accounts.map(\.identity) == [identity])
        #expect(store.accounts.first?.quota?.minimumRemaining == 60)
        let reloaded = AntigravityAccountLibrary(file: file)
        #expect(reloaded.credentials(for: identity)?.refreshToken == first)
        #expect(reloaded.credentials(for: identity)?.accessTokenExpiresAt == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(try !String(contentsOf: file, encoding: .utf8).contains(first))
        let scratchPath = try String(contentsOf: folder.appendingPathComponent("scratch-path"), encoding: .utf8)
        #expect(!FileManager.default.fileExists(atPath: scratchPath))
    }

    @Test func importingAccountsPreservesRefreshTokensInPrivateStoreWithoutLeakingIntoAccountsFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let accountsFile = folder.appendingPathComponent("antigravity-accounts.json")
        let credentialsFile = folder.appendingPathComponent("antigravity-credentials.json")
        let library = AntigravityAccountLibrary(file: accountsFile)

        let wrapped = Data(#"{"accounts":[{"email":"Alpha@Example.Test","refresh_token":"tok-alpha","access_token":"acc-alpha"},{"email":"beta@example.test","credentials":{"refresh_token":"tok-beta"}}]}"#.utf8)
        #expect(try library.importAccounts(wrapped, at: Date(timeIntervalSince1970: 1000)) == 2)
        #expect(try library.importAccounts(wrapped, at: Date(timeIntervalSince1970: 1000)) == 0)

        let alpha = try #require(AntigravityLoginIdentity("alpha@example.test"))
        let beta = try #require(AntigravityLoginIdentity("beta@example.test"))
        #expect(library.hasCredentials(for: alpha))
        #expect(library.credentials(for: alpha)?.refreshToken == "tok-alpha")
        #expect(library.credentials(for: alpha)?.accessToken == "acc-alpha")
        #expect(library.credentials(for: beta)?.refreshToken == "tok-beta")

        let accountsText = try String(contentsOf: accountsFile, encoding: .utf8)
        #expect(!accountsText.contains("tok-alpha") && !accountsText.contains("tok-beta") && !accountsText.contains("refresh_token"))

        let attrs = try FileManager.default.attributesOfItem(atPath: credentialsFile.path)
        let posix = (attrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(posix == 0o600)

        try library.forget(alpha)
        let reloaded = AntigravityAccountLibrary(file: accountsFile)
        #expect(!reloaded.hasCredentials(for: alpha))
        #expect(reloaded.hasCredentials(for: beta))
    }

    @Test func importingAntigravityToolsExportsSupportsArraySingleTokenAndCamelCase() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let accountsFile = folder.appendingPathComponent("antigravity-accounts.json")
        let credentialsFile = folder.appendingPathComponent("antigravity-credentials.json")
        let library = AntigravityAccountLibrary(file: accountsFile)

        // 1. Antigravity Tools array export: [{"email": ..., "refresh_token": ...}]
        let arrayExport = Data(#"[{"email":"one@example.test","refresh_token":"1//dummy-refresh-1"},{"email":"two@example.test","refresh_token":"1//dummy-refresh-2"}]"#.utf8)
        #expect(try library.importAccounts(arrayExport, at: Date(timeIntervalSince1970: 2000)) == 2)

        // 2. Single-account Antigravity Tools object with nested `token` and Unix expiry_timestamp
        let singleExport = Data(#"{"email":"three@example.test","token":{"refresh_token":"1//dummy-refresh-3","access_token":"ya29.dummy-3","project_id":"proj-3","expiry_timestamp":1800000000}}"#.utf8)
        #expect(try library.importAccounts(singleExport, at: Date(timeIntervalSince1970: 2000)) == 1)

        // 3. UTF-8 BOM + camelCase fields + millisecond epoch expiry
        let bom = Data([0xEF, 0xBB, 0xBF])
        let camelPayload = Data(#"{"email":"four@example.test","refreshToken":"1//dummy-refresh-4","accessToken":"ya29.dummy-4","expiresAt":1800000000000}"#.utf8)
        #expect(try library.importAccounts(bom + camelPayload, at: Date(timeIntervalSince1970: 2000)) == 1)

        let one = try #require(AntigravityLoginIdentity("one@example.test"))
        let three = try #require(AntigravityLoginIdentity("three@example.test"))
        let four = try #require(AntigravityLoginIdentity("four@example.test"))
        #expect(library.credentials(for: one)?.refreshToken == "1//dummy-refresh-1")
        #expect(library.credentials(for: three)?.projectId == "proj-3")
        #expect(library.credentials(for: three)?.accessTokenExpiresAt == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(library.credentials(for: four)?.refreshToken == "1//dummy-refresh-4")
        #expect(library.credentials(for: four)?.accessTokenExpiresAt == Date(timeIntervalSince1970: 1_800_000_000))

        // Invalid payload without refresh_token is rejected cleanly
        #expect(throws: AntigravityAccountImportError.invalidExport) {
            try library.importAccounts(Data(#"[{"email":"missing@example.test"}]"#.utf8), at: .now)
        }

        let accountsText = try String(contentsOf: accountsFile, encoding: .utf8)
        #expect(!accountsText.contains("1//dummy-refresh") && !accountsText.contains("ya29.dummy"))
        let attrs = try FileManager.default.attributesOfItem(atPath: credentialsFile.path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func commitOAuthAccountValidatesExpectedIdentityAndPreservesPool() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = AntigravityAccountLibrary(file: folder.appendingPathComponent("accounts.json"))
        let tokens = AntigravityOAuthTokens(
            email: "User@Example.Test",
            accessToken: "acc-1",
            refreshToken: "ref-1",
            idToken: "id-1",
            expiresAt: Date().addingTimeInterval(3600)
        )
        let identity = try library.commitOAuthAccount(tokens, at: .now)
        #expect(identity.email == "user@example.test")
        #expect(library.credentials(for: identity)?.refreshToken == "ref-1")

        let other = try #require(AntigravityLoginIdentity("other@example.test"))
        #expect(throws: AntigravityOAuthError.accountMismatch(expected: "other@example.test", actual: "user@example.test")) {
            try library.commitOAuthAccount(tokens, replacing: other, at: .now)
        }
    }

    @Test func oauthManagerRequiresConfigAndCompletesLoopbackWithoutTouchingDesktop() async throws {
        var missingError: Error?
        let unconfigured = AntigravityOAuthManager(
            callbackPort: 0,
            configProvider: { nil },
            openURL: { _ in Issue.record("Browser must not open without config"); return true }
        )
        unconfigured.startOAuth { result in
            if case .failure(let error) = result { missingError = error }
        }
        #expect(missingError as? AntigravityOAuthError == .missingClientConfiguration)
        #expect(!unconfigured.isAuthorizing)

        var openedURL: URL?
        let manager = AntigravityOAuthManager(
            callbackPort: 0,
            configProvider: { AntigravityOAuthConfig(clientId: "test-client", clientSecret: "test-secret") },
            openURL: { url in openedURL = url; return true },
            tokenExchanger: { code, _, _, _ in
                AntigravityOAuthTokens(
                    email: "fresh@example.test",
                    accessToken: "acc-\(code)",
                    refreshToken: "ref-\(code)",
                    idToken: "",
                    expiresAt: nil
                )
            }
        )
        var capturedResult: Result<AntigravityOAuthTokens, Error>?
        manager.startOAuth { result in capturedResult = result }
        #expect(manager.isAuthorizing)
        let authURL = try #require(openedURL)
        let components = try #require(URLComponents(url: authURL, resolvingAgainstBaseURL: false))
        let state = try #require(components.queryItems?.first(where: { $0.name == "state" })?.value)
        let redirect = try #require(components.queryItems?.first(where: { $0.name == "redirect_uri" })?.value)
        #expect(components.queryItems?.first(where: { $0.name == "access_type" })?.value == "offline")

        let callbackURL = try #require(URL(string: "\(redirect)?code=authcode42&state=\(state)"))
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let (_, response) = try await session.data(from: callbackURL)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)

        let deadline = ContinuousClock.now + .seconds(3)
        while capturedResult == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(!manager.isAuthorizing)
        guard case .success(let received) = capturedResult else {
            Issue.record("Expected OAuth success, got \(String(describing: capturedResult))")
            return
        }
        #expect(received.email == "fresh@example.test" && received.refreshToken == "ref-authcode42")
    }
}
