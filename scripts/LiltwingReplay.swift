import Foundation

/// Transcript-level regression tests in scorecard order. No desktop or provider.
@main enum Replay {
    static func check(_ task: Int, _ variant: Int) -> Bool {
        var turns = LiltwingTurns()
        var context = WingContext()
        var draft = LiltwingDraft()
        let wake = ["Hey Liltwing", "Hey Lilt Wing", "Hey Freefall"][variant]
        guard turns.evaluate(wake, now: 0) == .wake else { return false }
        let time = [1.0, 10.0, 28.0][variant]
        func command(_ text: String) -> String? {
            guard turns.evaluate(text, now: time) == .transcribe,
                  case .command(let body) = turns.evaluate(text, now: time + 1, cloud: true)
            else { return nil }
            return body
        }
        switch task {
        case 0:
            guard let body = command("Open Safari") else { return false }
            return context.route(body, pid: 1, now: time) == .request("Open Safari")
        case 1:
            let phrase = ["Open Safari and open a new tab", "Open Safari then open a new tab",
                          "Open Safari and create a new tab"][variant]
            guard let body = command(phrase), var nav = WingNavigation(body, now: time) else { return false }
            nav.event(id: "a", title: "open Safari", status: "active")
            nav.event(id: "a", title: "open Safari", status: "done")
            return !nav.ready(bundleID: "other", busy: false, now: time + 1)
                && nav.ready(bundleID: "com.apple.Safari", busy: false, now: time + 2)
                && nav.next == "new tab"
        case 2, 3:
            let question = ["Where is Search?", "Show me the Search button", "Where's the Search button?"][variant]
            guard let body = command(question) else { return false }
            _ = context.route(body, pid: 1, now: time)
            let click = ["Click it", "Click that", "Please click that"][variant]
            return context.route(click, pid: task == 2 ? 1 : 2, now: time + 2)
                == (task == 2 ? .request("Click the search button") : .clarify)
        case 4:
            let text = ["Open a new chat in Codex", "New chat in Codex", "Start a new Codex chat"][variant]
            guard let body = command(text), case .request(let plan) = context.route(body, pid: 1, now: time)
                else { return false }
            return plan.contains("New Chat") && plan.contains("empty composer") && plan.contains("Stop before typing")
        case 5...7:
            guard let start = command("Start dictation") else { return false }
            _ = draft.process(start, front: 1)
            for part in ["Test", "number \(variant)", "remove"] {
                guard draft.process(part, front: 1) == .reply("Added.") else { return false }
            }
            if task == 6 { return !draft.validateFocus(false) && !draft.active }
            if task == 7 {
                _ = draft.process(["Cancel draft", "Discard draft", "Cancel dictation"][variant], front: 1)
                return !draft.active && draft.process("Send it", front: 1) == .reply("No verified draft. Nothing sent.")
            }
            _ = draft.process(["Scratch that", "Undo last sentence", "Scratch that."][variant], front: 1)
            return draft.process("Type draft", front: 1) == .insert("Test number \(variant)")
        case 8:
            return WingContext.interrupt(["Liltwing stop", "Hey Lilt Wing stop", "Liltwing, stop now"][variant])
                && !WingContext.interrupt("Jarvis, Liltwing stop")
        default:
            return turns.evaluate(["Go to sleep", "Stop listening", "End conversation"][variant], now: time) == .sleep
                && turns.evaluate("Open Safari", now: time + 1) == .ignore
        }
    }

    static func main() {
        let failed = (0..<30).filter { !check($0 % 10, $0 / 10) }.map { $0 + 1 }
        print("Offline Liltwing logic only: \(30 - failed.count)/30 passed. Failed IDs: \(failed)")
        if !failed.isEmpty { exit(1) }
    }
}
