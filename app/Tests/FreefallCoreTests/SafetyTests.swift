import Foundation
import Testing
@testable import FreefallCore

@Suite struct SafetyTests {
    @Test func sessionClockPlacesHostTimesOnItsOwnClock() throws {
        // ScreenCaptureKit's displayTime is in host ticks; the brain compares
        // it with a command's `at`, which is this clock.
        let start = DispatchTime.now().uptimeNanoseconds
        let clock = SessionClock(startNanos: start)
        #expect(clock.at(uptimeNanos: start + 1_500_000_000) == 1.5)
        #expect(clock.at(uptimeNanos: start - 1) == nil)
        let before = clock.now()
        let captured = try #require(clock.at(hostTicks: mach_absolute_time()))
        let after = clock.now()
        #expect(captured >= before - 0.001 && captured <= after + 0.001)
    }

    @Test func escapeTwiceWithinOneSecond() {
        var k = KillSwitch()
        let first = k.onEscape(at: 1.0)
        let second = k.onEscape(at: 1.8)
        #expect(!first)
        #expect(second)
        #expect(k.stopped)
        var k2 = KillSwitch()
        let a = k2.onEscape(at: 1.0)
        let b = k2.onEscape(at: 2.5)
        #expect(!a && !b)
        #expect(!k2.stopped)
    }

    /// Feed a sequence of inputs, return the decisions.
    func run(_ a: inout InputArbiter, _ events: [(ObservedInput, Bool)]) -> [InputArbiter.Decision] {
        events.map { a.observe($0.0, agentBusy: $0.1) }
    }

    @Test func arbiterIgnoresOwnTaggedEvents() {
        var a = InputArbiter()
        let d = run(&a, [(ObservedInput(kind: .mouseDown, userData: Freefall.eventTag, time: 1), true)])
        #expect(d == [.ignore])
        #expect(a.lastUserInput == nil)
    }

    @Test func arbiterInterruptsOnUserInputOnlyWhenBusy() {
        var a = InputArbiter()
        let d = run(&a, [
            (ObservedInput(kind: .keyDown, keyCode: 0, time: 1), false),
            (ObservedInput(kind: .keyDown, keyCode: 0, time: 2), true),
            (ObservedInput(kind: .mouseDown, time: 3), true),
            (ObservedInput(kind: .scroll, time: 4), true),
            (ObservedInput(kind: .keyUp, keyCode: 0, time: 5), true),
        ])
        #expect(d == [.ignore, .interrupt, .interrupt, .interrupt, .ignore])
        #expect(a.idleFor(now: 6) == 1)
    }

    // Karabiner-Elements posts untagged flagsChanged events that repeat the
    // current modifier state when the frontmost app changes (#371).
    @Test func flagsChangedWithoutAStateChangeDoesNotInterrupt() {
        let shift: UInt64 = 0x20000
        var a = InputArbiter()
        let d = run(&a, [
            (ObservedInput(kind: .flagsChanged, time: 1, flags: 0), true),
            (ObservedInput(kind: .flagsChanged, time: 1.1, flags: 0), true),
            (ObservedInput(kind: .flagsChanged, time: 2, flags: shift), false),
            (ObservedInput(kind: .flagsChanged, time: 3, flags: shift), true),
        ])
        #expect(d == [.ignore, .ignore, .ignore, .ignore])
        #expect(a.idleFor(now: 3) == 1)
        // A real key still takes over after the noise.
        #expect(a.observe(ObservedInput(kind: .keyDown, keyCode: 0, time: 4), agentBusy: true) == .interrupt)
    }

    @Test func realModifierPressOrReleaseStillTakesOver() {
        let shift: UInt64 = 0x20000, command: UInt64 = 0x100000
        var a = InputArbiter()
        let d = run(&a, [
            (ObservedInput(kind: .flagsChanged, time: 1, flags: shift), true),          // press shift
            (ObservedInput(kind: .flagsChanged, time: 2, flags: shift | command), true), // add command while holding shift
            (ObservedInput(kind: .flagsChanged, time: 3, flags: shift), true),          // release command
            (ObservedInput(kind: .flagsChanged, time: 4, flags: 0), true),              // release shift
        ])
        #expect(d == [.interrupt, .interrupt, .interrupt, .interrupt])
    }

    @Test func modifierHeldBeforeTheRunThenReleasedTakesOver() {
        let option: UInt64 = 0x80000
        var a = InputArbiter()
        #expect(a.observe(ObservedInput(kind: .flagsChanged, time: 1, flags: option), agentBusy: false) == .ignore)
        // A remapper repeating the held state mid-run is not a takeover.
        #expect(a.observe(ObservedInput(kind: .flagsChanged, time: 2, flags: option), agentBusy: true) == .ignore)
        // Letting go of the key is.
        #expect(a.observe(ObservedInput(kind: .flagsChanged, time: 3, flags: 0), agentBusy: true) == .interrupt)
    }

    @Test func ownTaggedModifierEventsDoNotMoveTheKnownState() {
        let command: UInt64 = 0x100000
        var a = InputArbiter()
        #expect(a.observe(ObservedInput(kind: .flagsChanged, userData: Freefall.eventTag, time: 1, flags: command), agentBusy: true) == .ignore)
        #expect(a.lastFlags == 0)
        // An untagged event that repeats the state before ours is still no change.
        #expect(a.observe(ObservedInput(kind: .flagsChanged, time: 2, flags: 0), agentBusy: true) == .ignore)
        // The user pressing command is a change.
        #expect(a.observe(ObservedInput(kind: .flagsChanged, time: 3, flags: command), agentBusy: true) == .interrupt)
    }

    @Test func flagsChangedWithoutKnownStateStillInterrupts() {
        var a = InputArbiter()
        #expect(a.observe(ObservedInput(kind: .flagsChanged, time: 1), agentBusy: true) == .interrupt)
    }

    @Test func smallMouseJitterDoesNotInterrupt() {
        var a = InputArbiter()
        let d = run(&a, [
            (ObservedInput(kind: .mouseMove, time: 1.0), true),
            (ObservedInput(kind: .mouseMove, time: 1.5), true),
            (ObservedInput(kind: .mouseMove, time: 1.55), true),
            (ObservedInput(kind: .mouseMove, time: 1.6), true),
        ])
        #expect(d == [.ignore, .ignore, .ignore, .interrupt])
    }

    @Test func escapeTwiceKillsEvenWhenIdle() {
        var a = InputArbiter()
        let esc = Keys.escapeKeyCode
        let d = run(&a, [
            (ObservedInput(kind: .keyDown, keyCode: esc, time: 1.0), false),
            (ObservedInput(kind: .keyDown, keyCode: esc, time: 1.4), false),
        ])
        #expect(d == [.ignore, .killAll])
    }

    @Test func staleTargets() {
        var h = FrameHistory(staleMs: 1500)
        h.record(seq: 1, ts: 0.0, changedRect: nil)
        h.record(seq: 2, ts: 1.0, changedRect: [0, 0, 100, 100])
        // young command: never stale
        #expect(!h.isStale(seq: 1, now: 1.0))
        // old, and the screen changed since: stale
        #expect(h.isStale(seq: 1, now: 2.0))
        // old, but the change is far from the target: still fresh
        #expect(!h.isStale(seq: 1, now: 2.0, point: (900, 700)))
        #expect(h.isStale(seq: 1, now: 2.0, point: (120, 120)))
        // newest frame, nothing changed since
        #expect(!h.isStale(seq: 2, now: 9.0))
        // unknown seq or none: keep
        #expect(!h.isStale(seq: 99, now: 9.0))
        #expect(!h.isStale(seq: nil, now: 9.0))
    }

    @Test func changesFarFromTheTargetDoNotMakeItStaleEvenWhenTheirBoxCoversIt() {
        var h = FrameHistory(staleMs: 1500)
        h.record(seq: 1, ts: 0.0, changedRect: nil)
        // Text streaming at the right and the clock at the top left: their
        // box covers the whole frame, the tiles cover neither click below.
        h.record(seq: 2, ts: 1.0, changedRect: [40, 0, 1200, 800],
                 changedTiles: [[40, 0, 40, 41], [1000, 200, 240, 600]])
        #expect(!h.isStale(seq: 1, now: 3.0, point: (300, 300)))
        #expect(h.isStale(seq: 1, now: 3.0, point: (1100, 400)))
        #expect(h.isStale(seq: 1, now: 3.0, point: (60, 20)))
        // Without tiles the box still counts, as before.
        h.record(seq: 3, ts: 2.0, changedRect: [40, 0, 1200, 800])
        #expect(h.isStale(seq: 1, now: 3.0, point: (300, 300)))
        // Empty tiles: nothing changed.
        var q = FrameHistory(staleMs: 1500)
        q.record(seq: 1, ts: 0.0, changedRect: nil)
        q.record(seq: 2, ts: 1.0, changedRect: [], changedTiles: [])
        #expect(!q.isStale(seq: 1, now: 3.0, point: (300, 300)))
    }

    /// A 1280 x 800 frame's grid (256 x 160 points, 5 px apart), white,
    /// with `paint` (frame px rects [x, y, w, h]) set to `value`.
    static func grid(_ paint: [[Int]] = [], value: UInt8 = 0) -> [UInt8] {
        var g = [UInt8](repeating: 255, count: FrameHistory.gridCols * FrameHistory.gridRows)
        for r in paint {
            for y in r[1]..<(r[1] + r[3]) where y % 5 == 2 {
                for x in r[0]..<(r[0] + r[2]) where x % 5 == 2 { g[(y / 5) * FrameHistory.gridCols + x / 5] = value }
            }
        }
        return g
    }

    @Test func aBlinkingTextCursorNextToTheClickDoesNotMakeItStale() {
        // TextEdit: the model's frame has the cursor on, the newest has it
        // off; the click is 30 px away. Clicks in documents were refused
        // every time, 6 s after the frame (a slow model and risk check).
        let text = [[100, 300, 200, 14]]  // a line of text, the same in both
        var h = FrameHistory(staleMs: 1500)
        h.record(seq: 1, ts: 0.0, changedRect: nil, grid: Self.grid(text + [[332, 298, 2, 18]]), width: 1280, height: 800)
        h.record(seq: 2, ts: 0.5, changedRect: [330, 295, 5, 21], changedTiles: [[320, 280, 40, 40]],
                 grid: Self.grid(text), width: 1280, height: 800)
        #expect(!h.isStale(seq: 1, now: 6.0, point: (302, 306)))
        // Back on again in a later frame: the same picture as the model's.
        h.record(seq: 3, ts: 1.0, changedRect: [330, 295, 5, 21], changedTiles: [[320, 280, 40, 40]],
                 grid: Self.grid(text + [[332, 298, 2, 18]]), width: 1280, height: 800)
        #expect(!h.isStale(seq: 1, now: 6.0, point: (302, 306)))
    }

    @Test func onAStillScreenTheModelsHeartbeatFrameIsComparedByTheFrameBeforeIt() {
        // A still screen: the stream reports it idle and the frames the model
        // gets are heartbeats with no grid of their own. A text cursor that
        // blinks after that is still not something else under the click.
        let text = [[100, 300, 200, 14]]
        var h = FrameHistory(staleMs: 1500)
        h.record(seq: 1, ts: 0.0, changedRect: nil, grid: Self.grid(text), width: 1280, height: 800)
        h.record(seq: 2, ts: 1.0, changedRect: [])  // heartbeat: the frame the model saw
        h.record(seq: 3, ts: 1.5, changedRect: [330, 295, 5, 21], changedTiles: [[320, 280, 40, 40]],
                 grid: Self.grid(text + [[332, 298, 2, 18]]), width: 1280, height: 800)
        #expect(!h.isStale(seq: 2, now: 6.0, point: (302, 306)))
        // Something else there still counts.
        h.record(seq: 4, ts: 2.0, changedRect: [200, 250, 400, 200], changedTiles: [[200, 240, 400, 240]],
                 grid: Self.grid([[200, 250, 400, 200]], value: 120), width: 1280, height: 800)
        #expect(h.isStale(seq: 2, now: 6.0, point: (250, 306)))
        // A heartbeat after a change with no grid: what the model saw is unknown.
        var q = FrameHistory(staleMs: 1500)
        q.record(seq: 1, ts: 0.0, changedRect: nil, grid: Self.grid(text), width: 1280, height: 800)
        q.record(seq: 2, ts: 0.5, changedRect: [330, 295, 5, 21])
        q.record(seq: 3, ts: 1.0, changedRect: [])
        q.record(seq: 4, ts: 1.5, changedRect: [330, 295, 5, 21], changedTiles: [[320, 280, 40, 40]],
                 grid: Self.grid(text), width: 1280, height: 800)
        #expect(q.isStale(seq: 3, now: 6.0, point: (302, 306)))
    }

    @Test func somethingElseAtTheClickStillMakesItStale() {
        let before = Self.grid([[100, 300, 200, 14]])
        var h = FrameHistory(staleMs: 1500)
        h.record(seq: 1, ts: 0.0, changedRect: nil, grid: before, width: 1280, height: 800)
        // A sheet slid over the target: a wide change, not a thin line.
        h.record(seq: 2, ts: 1.0, changedRect: [200, 250, 400, 200], changedTiles: [[200, 240, 400, 240]],
                 grid: Self.grid([[200, 250, 400, 200]], value: 120), width: 1280, height: 800)
        #expect(h.isStale(seq: 1, now: 3.0, point: (250, 306)))
        // A list that scrolled: the line moved down 20 px.
        var q = FrameHistory(staleMs: 1500)
        q.record(seq: 1, ts: 0.0, changedRect: nil, grid: before, width: 1280, height: 800)
        q.record(seq: 2, ts: 1.0, changedRect: [100, 300, 200, 34], changedTiles: [[80, 280, 240, 80]],
                 grid: Self.grid([[100, 320, 200, 14]]), width: 1280, height: 800)
        #expect(q.isStale(seq: 1, now: 3.0, point: (150, 306)))
        // A tall thin line is not a text cursor (a divider that moved).
        var t = FrameHistory(staleMs: 1500)
        t.record(seq: 1, ts: 0.0, changedRect: nil, grid: Self.grid(), width: 1280, height: 800)
        t.record(seq: 2, ts: 1.0, changedRect: [300, 100, 3, 400], changedTiles: [[280, 80, 40, 440]],
                 grid: Self.grid([[302, 100, 2, 400]]), width: 1280, height: 800)
        #expect(t.isStale(seq: 1, now: 3.0, point: (310, 300)))
    }

    @Test func withoutBothPicturesANearbyChangeStillCounts() {
        var h = FrameHistory(staleMs: 1500)
        h.record(seq: 1, ts: 0.0, changedRect: nil, grid: Self.grid(), width: 1280, height: 800)
        // A change near the target with no grid (cannot tell what it is).
        h.record(seq: 2, ts: 1.0, changedRect: [330, 295, 5, 21], changedTiles: [[320, 280, 40, 40]])
        #expect(h.isStale(seq: 1, now: 3.0, point: (302, 306)))
        // A heartbeat after a frame with a grid: that grid is the picture now.
        var q = FrameHistory(staleMs: 1500)
        q.record(seq: 1, ts: 0.0, changedRect: nil, grid: Self.grid(), width: 1280, height: 800)
        q.record(seq: 2, ts: 1.0, changedRect: [330, 295, 5, 21], changedTiles: [[320, 280, 40, 40]],
                 grid: Self.grid(), width: 1280, height: 800)
        q.record(seq: 3, ts: 2.0, changedRect: [])
        #expect(!q.isStale(seq: 1, now: 3.0, point: (302, 306)))
        // A different frame size (the display changed): stale.
        var d = FrameHistory(staleMs: 1500)
        d.record(seq: 1, ts: 0.0, changedRect: nil, grid: Self.grid(), width: 1280, height: 800)
        d.record(seq: 2, ts: 1.0, changedRect: [0, 0, 1280, 832], changedTiles: [[0, 0, 1280, 832]],
                 grid: Self.grid(), width: 1280, height: 832)
        #expect(d.isStale(seq: 1, now: 3.0, point: (302, 306)))
    }

    @Test func heartbeatsNeverMakeACommandStale() {
        var h = FrameHistory(staleMs: 1500)
        h.record(seq: 1, ts: 0.0, changedRect: [0, 0, 872, 576])
        h.record(seq: 2, ts: 1.0, changedRect: [])  // heartbeat: same picture
        h.record(seq: 3, ts: 2.0, changedRect: [])
        #expect(!h.isStale(seq: 1, now: 3.0, point: (100, 100)))
        h.record(seq: 4, ts: 2.5, changedRect: nil)  // unknown region still counts
        #expect(h.isStale(seq: 1, now: 3.0, point: (100, 100)))
    }
}
