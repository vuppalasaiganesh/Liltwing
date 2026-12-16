import Foundation
import Testing
@testable import FreefallCore

@Suite struct LiltwingTests {
    @Test func conversationCannotOutliveItsApp() {
        var context = WingContext()
        _ = context.route("Show me the Search button", pid: 11, now: 0)
        #expect(context.route("Click that", pid: 12, now: 1) == .clarify)
        #expect(context.route("Click it", pid: 11, now: 2) == .clarify)
    }

    @Test func localPreferencesRoundTrip() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MemoryStore(directory: root)
        store.record(task: "Remember that I prefer dark mode")
        store.record(task: "Remember that my password is fake")
        let saved = MemoryStore(directory: root)
        #expect(saved.contents.preferences.map(\.text) == ["I prefer dark mode"])
        try saved.clear()
        #expect(MemoryStore(directory: root).contents.isEmpty)
    }

    @Test func interruptionAndJarvisIsolation() {
        #expect(WingContext.interrupt("Hey Liltwing stop"))
        #expect(!WingContext.interrupt("Hey Jarvis. Liltwing stop"))
        var turns = LiltwingTurns()
        turns.extend(1)
        #expect(turns.evaluate("Hey Jarvis, give me a briefing", now: 2) == .ignore)
        #expect(!turns.awake(3))
    }

    @Test func malformedUploadsNeverBecomeCommands() {
        var t = LiltwingTurns()
        #expect(t.evaluate("Hey Liltwing, open Safari", now: 0) == .transcribe)
        #expect(t.evaluate("", now: 1, cloud: true) == .ignore)
        #expect(t.evaluate("click Send", now: 2, cloud: true) == .ignore)
    }
}
