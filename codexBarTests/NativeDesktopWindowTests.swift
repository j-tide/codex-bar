import AppKit
import ApplicationServices
import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct NativeDesktopWindowTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CODEXBAR_NATIVE_UAT_BUNDLE"] != nil))
    func realAccessibilityControlsDriveBothAccountChanges() async throws {
        let bundle = try #require(ProcessInfo.processInfo.environment["CODEXBAR_NATIVE_UAT_BUNDLE"])
        let statePath = try #require(ProcessInfo.processInfo.environment["CODEXBAR_NATIVE_UAT_STATE"])
        try Data().write(to: URL(fileURLWithPath: statePath).appendingPathExtension("show"))
        try await Task.sleep(for: .milliseconds(650))
        #expect(AXIsProcessTrusted())
        let desktop = AntigravityDesktopAccess(bundleIdentifier: bundle, receiverRequirement: "identifier \"\(bundle)\"")
        let source = AntigravityQuotaReader(desktop: desktop, execute: { throw AntigravityQuotaReadError.missingCLI })
        let first = try #require(AntigravityLoginIdentity("alpha@example.test"))
        let second = try #require(AntigravityLoginIdentity("beta@example.test"))
        let library = AntigravityAccountLibrary(file:nil)
        try library.remember(second,at:.now)
        let store = AntigravityStore(library:library,desktop:desktop,quotaSource:source,pollInterval:.seconds(30))
        await store.begin(.add)
        try #require(store.currentAccount?.identity == first)
        for target in [second,first] {
            await store.begin(.activate(target))
            await store.checkDesktop(interactive: false)
            try #require(store.login == .waiting(.activate(target), .authorizationCode))
            #expect(store.currentAccount == nil)
            #expect(try String(contentsOfFile:statePath,encoding:.utf8) == "code")
            await store.openAuthorizationCode()
            await store.submitAuthorizationCode("synthetic-code")
            for _ in 0..<15 {
                await store.checkDesktop(interactive:false)
                if store.currentAccount?.identity == target { break }
                try await Task.sleep(for:.milliseconds(100))
            }
            try #require(store.currentAccount?.identity == target)
            let records = try await desktop.sampleModelQuota(expected: target)
            #expect(records.contains("Weekly Limit Remaining 81%"))
            #expect(records.contains("Five Hour Limit Remaining 62%"))
            await store.refresh(force: true, desktopMode: .open)
            let groups = try #require(store.currentAccount?.quota?.groups)
            #expect(groups.first?.buckets.map(\.remaining) == [81,62])
            #expect(try String(contentsOfFile: statePath, encoding: .utf8) == "account")
        }
    }
}
