import AppKit
import Combine
import CryptoKit
import Foundation
import Security
import UserNotifications

struct AppUpdateCompletion: Equatable {
    let tagName: String
    let currentVersion: String
}

enum AppUpdateState: Equatable {
    case idle
    case checking
    case upToDate
    case available(AppUpdateRelease)
    case downloading(AppUpdateRelease)
    case readyToInstall(AppUpdateRelease)
    case installing(AppUpdateRelease)
    case failed(String)
}

@MainActor
final class AppUpdateService: ObservableObject {
    static let shared = AppUpdateService()

    enum PendingInstallState: Equatable {
        case waiting
        case completed
        case stale
    }

    enum BundleSigningKind: Equatable {
        case adHoc
        case signed(teamIdentifier: String?)
    }

    @Published private(set) var state: AppUpdateState = .idle
    @Published private(set) var downloadProgress: Double = 0
    @Published private(set) var completedUpdate: AppUpdateCompletion?
    private var latestRelease: AppUpdateRelease?

    private static let pendingInstallTagKey = "codexbar.pendingInstallTag"
    private static let pendingInstallNotifiedKey = "codexbar.pendingInstallNotifiedTag"
    private let defaults = UserDefaults.standard
    private var activeDownloadTask: URLSessionDownloadTask?
    private var downloadObservation: NSKeyValueObservation?
    private var clearTransientTask: Task<Void, Never>?
    private var stagedUpdate: (release: AppUpdateRelease, appURL: URL)?
    private var hasStarted = false
    private var notificationTagsInFlight: Set<String> = []

    private init() {}

    var shouldShowUpdateRow: Bool {
        switch state {
        case .idle:
            return false
        case .checking, .upToDate, .available, .downloading, .readyToInstall, .installing, .failed:
            return true
        }
    }

    var isWorking: Bool {
        switch state {
        case .checking, .downloading, .installing:
            return true
        case .idle, .upToDate, .available, .readyToInstall, .failed:
            return false
        }
    }

    var currentVersionDisplay: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return AppVersion.display(marketingVersion: version, bundleVersion: currentBundleVersion)
    }

    func startPeriodicChecks() {
        guard !hasStarted else { return }
        hasStarted = true

        detectCompletedInstallIfNeeded()
        Task { await checkForUpdates(silent: true) }
    }

    func checkForUpdates(silent: Bool) async {
        guard !isWorking else { return }
        if case .readyToInstall = state { return }
        clearTransientTask?.cancel()
        if !silent {
            state = .checking
        }

        do {
            let release = try await GitHubReleaseClient(currentBundleVersion: currentBundleVersion).latest()
            latestRelease = release
            if Self.isRelease(release.tagName, newerThanBundleBuild: currentBundleVersion) {
                if let stagedUpdate, stagedUpdate.release.tagName == release.tagName {
                    state = .readyToInstall(release)
                    return
                }
                state = .available(release)
                notifyIfNeeded(for: release)
            } else if silent {
                switch state {
                case .available, .failed, .upToDate:
                    stagedUpdate = nil
                    state = .idle
                case .idle, .checking, .downloading, .readyToInstall, .installing:
                    break
                }
            } else {
                stagedUpdate = nil
                state = .upToDate
                clearTransientStatusLater()
            }
        } catch {
            guard !silent else { return }
            state = .failed(error.localizedDescription)
        }
    }

    func downloadLatest() async {
        guard !isWorking else { return }

        let release: AppUpdateRelease
        if let available = availableRelease {
            release = available
        } else {
            await checkForUpdates(silent: false)
            guard let available = availableRelease else { return }
            release = available
        }

        do {
            clearTransientTask?.cancel()
            downloadProgress = 0
            stagedUpdate = nil
            state = .downloading(release)

            let archiveURL = try await downloadArchive(for: release)
            try verifyDigestIfPresent(for: archiveURL, expectedDigest: release.assetDigest)

            let stagedAppURL = try stageApp(from: archiveURL)
            try verifyStagedApp(stagedAppURL, expectedRelease: release)

            downloadProgress = 1
            stagedUpdate = (release: release, appURL: stagedAppURL)
            state = .readyToInstall(release)
        } catch {
            activeDownloadTask?.cancel()
            activeDownloadTask = nil
            downloadObservation?.invalidate()
            downloadObservation = nil
            stagedUpdate = nil
            state = .failed(error.localizedDescription)
        }
    }

    func installDownloadedUpdate() async {
        guard !isWorking else { return }
        guard let stagedUpdate else {
            await downloadLatest()
            return
        }

        do {
            clearTransientTask?.cancel()
            state = .installing(stagedUpdate.release)
            try launchInstaller(for: stagedUpdate.appURL)
            rememberPendingInstall(for: stagedUpdate.release)
            NSApplication.shared.terminate(nil)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func dismissCompletedUpdate() {
        completedUpdate = nil
        defaults.removeObject(forKey: Self.pendingInstallTagKey)
        defaults.removeObject(forKey: Self.pendingInstallNotifiedKey)
    }

    private var availableRelease: AppUpdateRelease? {
        switch state {
        case .available(let release), .downloading(let release), .readyToInstall(let release), .installing(let release):
            return release
        case .idle, .checking, .upToDate, .failed:
            return latestRelease
        }
    }

    private var currentBundleVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    private func rememberPendingInstall(for release: AppUpdateRelease) {
        defaults.set(release.tagName, forKey: Self.pendingInstallTagKey)
        defaults.removeObject(forKey: Self.pendingInstallNotifiedKey)
        defaults.synchronize()
    }

    private func detectCompletedInstallIfNeeded() {
        guard let tagName = defaults.string(forKey: Self.pendingInstallTagKey),
              !tagName.isEmpty else { return }
        switch Self.pendingInstallState(build: currentBundleVersion, tagName: tagName) {
        case .waiting:
            return
        case .stale:
            // A later build must not keep announcing an earlier update.
            dismissCompletedUpdate()
            return
        case .completed:
            break
        }

        let completion = AppUpdateCompletion(
            tagName: tagName,
            currentVersion: currentVersionDisplay
        )
        completedUpdate = completion
        notifyCompletedInstallIfNeeded(completion)
    }

    private func downloadArchive(for release: AppUpdateRelease) async throws -> URL {
        let downloadDirectory = try makeUpdateDirectory(named: "download")
        let destinationURL = downloadDirectory.appendingPathComponent(release.assetName)
        var request = URLRequest(url: release.assetURL)
        request.setValue("codex-bar/\(currentBundleVersion)", forHTTPHeaderField: "User-Agent")

        return try await withCheckedThrowingContinuation { continuation in
            let task = URLSession.shared.downloadTask(with: request) { [weak self] temporaryURL, response, error in
                defer {
                    Task { @MainActor in
                        self?.downloadObservation?.invalidate()
                        self?.downloadObservation = nil
                        self?.activeDownloadTask = nil
                    }
                }

                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let httpResponse = response as? HTTPURLResponse else {
                    continuation.resume(throwing: AppUpdateError.invalidReleaseResponse)
                    return
                }
                guard (200..<300).contains(httpResponse.statusCode) else {
                    continuation.resume(throwing: AppUpdateError.badServerStatus(httpResponse.statusCode))
                    return
                }
                guard let temporaryURL else {
                    continuation.resume(throwing: AppUpdateError.downloadMissingFile)
                    return
                }

                do {
                    let fileManager = FileManager.default
                    if fileManager.fileExists(atPath: destinationURL.path) {
                        try fileManager.removeItem(at: destinationURL)
                    }
                    try fileManager.moveItem(at: temporaryURL, to: destinationURL)
                    continuation.resume(returning: destinationURL)
                } catch {
                    continuation.resume(throwing: error)
                }
            }

            downloadObservation = task.progress.observe(\.fractionCompleted, options: [.new]) { [weak self] progress, _ in
                Task { @MainActor in
                    guard let self else { return }
                    let fraction = progress.fractionCompleted
                    if fraction.isFinite {
                        self.downloadProgress = min(max(fraction, 0), 1)
                    }
                }
            }
            activeDownloadTask = task
            task.resume()
        }
    }

    private func verifyDigestIfPresent(for archiveURL: URL, expectedDigest: String?) throws {
        guard let expectedDigest, expectedDigest.hasPrefix("sha256:") else { return }
        let expectedHash = String(expectedDigest.dropFirst("sha256:".count)).lowercased()
        let data = try Data(contentsOf: archiveURL)
        let actualHash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard actualHash == expectedHash else {
            throw AppUpdateError.digestMismatch
        }
    }

    private func stageApp(from archiveURL: URL) throws -> URL {
        let stageDirectory = try makeUpdateDirectory(named: "stage")
        let extractDirectory = stageDirectory.appendingPathComponent("expanded", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDirectory, withIntermediateDirectories: true)
        try runTool("/usr/bin/ditto", arguments: ["-x", "-k", archiveURL.path, extractDirectory.path])

        guard let appURL = findFirstApp(in: extractDirectory) else {
            throw AppUpdateError.appNotFoundInArchive
        }
        return appURL
    }

    private func verifyStagedApp(_ appURL: URL, expectedRelease release: AppUpdateRelease) throws {
        try runTool("/usr/bin/codesign", arguments: ["--verify", "--deep", "--strict", appURL.path])

        guard let stagedBundle = Bundle(url: appURL),
              let stagedBundleID = stagedBundle.bundleIdentifier,
              stagedBundleID == Bundle.main.bundleIdentifier else {
            throw AppUpdateError.bundleIdentifierMismatch
        }

        let stagedBuild = stagedBundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        guard Self.isBuild(stagedBuild, atLeastReleaseTag: release.tagName) else {
            throw AppUpdateError.stagedVersionMismatch
        }

        if let currentSigning = Self.signingKind(of: Bundle.main.bundleURL),
           let stagedSigning = Self.signingKind(of: appURL),
           !Self.allowsSignatureTransition(from: currentSigning, to: stagedSigning) {
            throw AppUpdateError.adHocDowngrade
        }
    }

    static func signingKind(of appURL: URL) -> BundleSigningKind? {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(appURL as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode else {
            return nil
        }
        var infoRef: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, flags, &infoRef) == errSecSuccess,
              let info = infoRef as? [String: Any] else {
            return nil
        }
        let codeFlags = (info[kSecCodeInfoFlags as String] as? UInt32) ?? 0
        let isAdHoc = (codeFlags & SecCodeSignatureFlags.adhoc.rawValue) != 0
        if isAdHoc {
            return .adHoc
        }
        let teamID = info[kSecCodeInfoTeamIdentifier as String] as? String
        return .signed(teamIdentifier: teamID)
    }

    static func allowsSignatureTransition(from current: BundleSigningKind, to staged: BundleSigningKind) -> Bool {
        switch (current, staged) {
        case (.signed, .adHoc):
            return false
        default:
            return true
        }
    }

    private func launchInstaller(for stagedAppURL: URL) throws {
        let currentAppURL = Bundle.main.bundleURL
        if currentAppURL.path.contains("/AppTranslocation/") {
            throw AppUpdateError.translocatedApp
        }

        let parentURL = currentAppURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parentURL.path) else {
            throw AppUpdateError.installLocationNotWritable(parentURL.path)
        }

        let installerDirectory = try makeUpdateDirectory(named: "installer")
        let scriptURL = installerDirectory.appendingPathComponent("install-codexbar-update.sh")
        let logURL = installerDirectory.appendingPathComponent("install.log")
        let script = """
        #!/bin/sh
        set -eu

        current_app="$1"
        new_app="$2"
        app_pid="$3"
        log_file="$4"

        {
          echo "codex-bar updater started: $(date)"

          i=0
          while kill -0 "$app_pid" 2>/dev/null; do
            i=$((i + 1))
            if [ "$i" -gt 120 ]; then
              echo "Timed out waiting for old app to quit"
              exit 1
            fi
            sleep 0.25
          done

          parent_dir="$(dirname "$current_app")"
          app_name="$(basename "$current_app")"
          backup_app="${parent_dir}/.${app_name}.codexbar-update-backup.$$"
          rm -rf "$backup_app"

          if [ -d "$current_app" ]; then
            mv "$current_app" "$backup_app"
          fi

          if /usr/bin/ditto "$new_app" "$current_app"; then
            /usr/bin/xattr -dr com.apple.quarantine "$current_app" 2>/dev/null || true
            /usr/bin/open "$current_app"
            rm -rf "$backup_app"
            rm -rf "$(dirname "$new_app")"
            echo "codex-bar updater finished: $(date)"
          else
            echo "Copy failed; restoring previous app"
            rm -rf "$current_app"
            if [ -d "$backup_app" ]; then
              mv "$backup_app" "$current_app"
              /usr/bin/open "$current_app"
            fi
            exit 1
          fi
        } >> "$log_file" 2>&1
        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            scriptURL.path,
            currentAppURL.path,
            stagedAppURL.path,
            "\(ProcessInfo.processInfo.processIdentifier)",
            logURL.path
        ]
        do {
            try process.run()
        } catch {
            throw AppUpdateError.installerLaunchFailed(error.localizedDescription)
        }
    }

    private func makeUpdateDirectory(named name: String) throws -> URL {
        let cacheRoot = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CodexAppBar", isDirectory: true)
            .appendingPathComponent("Updates", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)

        let directory = cacheRoot.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func findFirstApp(in directory: URL) -> URL? {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        for case let url as URL in enumerator where url.pathExtension == "app" {
            return url
        }
        return nil
    }

    private func runTool(_ launchPath: String, arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments

        let output = Pipe()
        process.standardOutput = output
        process.standardError = output

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw AppUpdateError.toolFailed((message?.isEmpty == false ? message : nil) ?? "\(launchPath) exited \(process.terminationStatus)")
        }
    }

    private func notifyIfNeeded(for release: AppUpdateRelease) {
        let key = "codexbar.lastNotifiedUpdateTag"
        let requestID = "codexbar-update-\(release.tagName)"
        guard defaults.string(forKey: key) != release.tagName,
              notificationTagsInFlight.insert(requestID).inserted else { return }

        let content = UNMutableNotificationContent()
        content.title = L.updateNotificationTitle
        content.body = L.updateNotificationBody(release.displayName)
        content.sound = .default

        let request = UNNotificationRequest(identifier: requestID, content: content, trigger: nil)
        NotificationBridge.shared.add(request, route: "app") { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                self.notificationTagsInFlight.remove(requestID)
                if error == nil { self.defaults.set(release.tagName, forKey: key) }
            }
        }
    }

    private func notifyCompletedInstallIfNeeded(_ completion: AppUpdateCompletion) {
        let requestID = "codexbar-update-installed-\(completion.tagName)"
        guard defaults.string(forKey: Self.pendingInstallNotifiedKey) != completion.tagName,
              notificationTagsInFlight.insert(requestID).inserted else { return }

        let content = UNMutableNotificationContent()
        content.title = L.updateInstalledNotificationTitle
        content.body = L.updateInstalledNotificationBody(completion.tagName)
        content.sound = .default

        let request = UNNotificationRequest(identifier: requestID, content: content, trigger: nil)
        NotificationBridge.shared.add(request, route: "app") { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                self.notificationTagsInFlight.remove(requestID)
                if error == nil {
                    self.defaults.set(completion.tagName, forKey: Self.pendingInstallNotifiedKey)
                }
            }
        }
    }

    private func clearTransientStatusLater() {
        clearTransientTask?.cancel()
        clearTransientTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, case .upToDate = self.state else { return }
                self.state = .idle
            }
        }
    }

    private static func isRelease(_ tagName: String, newerThanBundleBuild bundleBuild: String) -> Bool {
        compareVersionComponents(releaseComponents(from: tagName), releaseComponents(from: bundleBuild)) == .orderedDescending
    }

    private static func isBuild(_ build: String, atLeastReleaseTag tagName: String) -> Bool {
        compareVersionComponents(releaseComponents(from: build), releaseComponents(from: tagName)) != .orderedAscending
    }

    static func pendingInstallState(build: String, tagName: String) -> PendingInstallState {
        switch compareVersionComponents(releaseComponents(from: build), releaseComponents(from: tagName)) {
        case .orderedAscending: return .waiting
        case .orderedSame: return .completed
        case .orderedDescending: return .stale
        }
    }

    private static func releaseComponents(from value: String) -> [Int] {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)

        if let dateMatch = normalized.firstMatch(of: /(?:^v)?(\d{4})\.(\d{1,2})\.(\d{1,2})(?:\.(\d+))?$/) {
            let year = Int(dateMatch.1) ?? 0
            let month = Int(dateMatch.2) ?? 0
            let day = Int(dateMatch.3) ?? 0
            let suffix = dateMatch.4.flatMap { Int($0) } ?? 0
            return [year * 10_000 + month * 100 + day, suffix]
        }

        if let compactDateMatch = normalized.firstMatch(of: /^(\d{8})(?:\.(\d+))?$/) {
            let date = Int(compactDateMatch.1) ?? 0
            let suffix = compactDateMatch.2.flatMap { Int($0) } ?? 0
            return [date, suffix]
        }

        let components = normalized
            .split { !$0.isNumber }
            .compactMap { Int($0) }
        return components.isEmpty ? [0] : components
    }

    private static func compareVersionComponents(_ lhs: [Int], _ rhs: [Int]) -> ComparisonResult {
        let count = max(lhs.count, rhs.count)
        for index in 0..<count {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left > right { return .orderedDescending }
            if left < right { return .orderedAscending }
        }
        return .orderedSame
    }
}
