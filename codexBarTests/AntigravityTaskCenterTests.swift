import Foundation
import Testing
import UserNotifications
@testable import codexAppBar

@MainActor
struct AntigravityTaskCenterTests {
    @Test func aPendingSwitchClearsTheOldActivityAndRejectsLateResults() async throws {
        let first = try #require(AntigravityLoginIdentity("first@example.test"))
        let second = try #require(AntigravityLoginIdentity("second@example.test"))
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(second, at: .now)
        let desktop = TestAntigravityDesktop(.signedIn(first))
        let switchGate = AsyncStream<Void>.makeStream()
        let readGate = AsyncStream<Void>.makeStream()
        defer {
            switchGate.continuation.finish()
            readGate.continuation.finish()
        }
        let store = AntigravityStore(library: library, desktop: desktop, switchWithTools: { _ in
            for await _ in switchGate.stream { break }
        })
        await store.checkDesktop(interactive: false)

        let previous = AntigravityConversationActivity(id: UUID(), title: "Previous account")
        let current = AntigravityConversationActivity(id: UUID(), title: "Current account")
        var previousReads = 0
        let center = AntigravityTaskCenter(pollInterval: .seconds(60), store: store, readSnapshot: { identity in
            if identity == first {
                previousReads += 1
                if previousReads > 1 {
                    for await _ in readGate.stream { break }
                }
                return .init(items: [previous], completedEvents: [:])
            }
            return .init(items: [current], completedEvents: [:])
        }, notificationsEnabled: { false })
        center.start()
        defer { center.stop() }
        try await waitUntil { center.items == [previous] }

        let late = Task { await center.refreshOnce() }
        try await waitUntil { previousReads == 2 }
        let switchTask = Task { await store.switchAccount(to: second) }
        try await waitUntil { center.items.isEmpty }
        #expect(store.login == .switching(second))
        #expect(!center.hasLoadedOnce)

        await desktop.show(.signedIn(second))
        switchGate.continuation.yield(())
        await switchTask.value
        try await waitUntil { center.items == [current] }
        readGate.continuation.yield(())
        await late.value
        #expect(center.items == [current])
    }

    @Test func retriesARejectedNotificationWithoutDuplicatingAnInFlightDelivery() async throws {
        let account = try #require(AntigravityLoginIdentity("first@example.test"))
        let desktop = TestAntigravityDesktop(.signedIn(account))
        let store = AntigravityStore(library: .init(file: nil), desktop: desktop)
        await store.checkDesktop(interactive: false)
        let item = AntigravityConversationActivity(id: UUID(), title: "Done", phase: .ready)
        var submissions: [UNNotificationRequest] = []
        var replies: [(Error?) -> Void] = []
        let center = AntigravityTaskCenter(store: store, readSnapshot: { _ in
            .init(items: [item], completedEvents: [item.id: 1])
        }, notificationsEnabled: { true }, sendNotification: { request, completion in
            submissions.append(request)
            replies.append(completion)
        })

        await center.refreshOnce()
        await center.refreshOnce()
        try #require(replies.count == 1)
        replies[0](URLError(.notConnectedToInternet))
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while replies.count < 2, ContinuousClock.now < deadline {
            await center.refreshOnce()
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(replies.count == 2)
        #expect(submissions[0].identifier == submissions[1].identifier)
        replies[1](nil)
        await center.refreshOnce()
        #expect(submissions.count == 2)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition())
    }
}
