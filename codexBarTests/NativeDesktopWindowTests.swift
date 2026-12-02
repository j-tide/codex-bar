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
        let desktop = AntigravityDesktopAccess(bundleIdentifier: bundle)
        let first = try #require(AntigravityLoginIdentity("alpha@example.test"))
        let second = try #require(AntigravityLoginIdentity("beta@example.test"))
        let library = AntigravityAccountLibrary(file:nil)
        try library.remember(second,at:.now)
        let store = AntigravityStore(library:library,desktop:desktop,pollInterval:.seconds(30))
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
            #expect(store.currentAccount == nil)
            let app = try #require(NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first)
            let root = AXUIElementCreateApplication(app.processIdentifier)
            var windows: CFTypeRef?
            AXUIElementCopyAttributeValue(root,kAXWindowsAttribute as CFString,&windows)
            let window = try #require((windows as? [AXUIElement])?.first)
            let button = try #require(submitButton(in:window))
            #expect(AXUIElementPerformAction(button,kAXPressAction as CFString) == .success)
            for _ in 0..<15 {
                await store.checkDesktop(interactive:false)
                if store.currentAccount?.identity == target { break }
                try await Task.sleep(for:.milliseconds(100))
            }
            try #require(store.currentAccount?.identity == target)
        }
    }
    private func submitButton(in item: AXUIElement, depth: Int = 0) -> AXUIElement? {
        guard depth < 10 else { return nil }
        func attr(_ name: String)->CFTypeRef? {
            var value:CFTypeRef?; AXUIElementCopyAttributeValue(item,name as CFString,&value);return value
        }
        if attr(kAXTitleAttribute) as? String == "Submit code" { return item }
        for child in attr(kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            if let button=submitButton(in:child,depth:depth+1) { return button }
        }
        return nil
    }
}
