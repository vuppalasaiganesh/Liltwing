import Foundation

/// Each accepted utterance is scoped to one conversation. No voice transcript is persisted here.
public struct LiltwingTurns {
    public enum Decision: Equatable {
        case ignore, wake, sleep, stop, transcribe, command(String)
    }

    private var deadline: TimeInterval = 0
    public init() {}
    public func awake(_ now: TimeInterval) -> Bool { now < deadline }
    public mutating func reset() { deadline = 0 }
    public mutating func extend(_ now: TimeInterval) { deadline = now + 30 }

    public static func words(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    private static let wakeNames = ["hey liltwing", "hey lilt wing", "hey lilt wings", "hey freefall", "hey free fall"]
    public static func addressedElsewhere(_ text: String) -> Bool {
        let padded = " " + words(text) + " "
        return ["jarvis", "jervis", "siri", "alexa", "hey google"].contains { padded.contains(" " + $0 + " ") }
    }

    public mutating func evaluate(_ text: String, now: TimeInterval, cloud: Bool = false) -> Decision {
        let phrase = Self.words(text)
        guard !phrase.isEmpty else { return .ignore }
        if Self.addressedElsewhere(text) { reset(); return .ignore }
        let name = Self.wakeNames.first { phrase == $0 || phrase.hasPrefix($0 + " ") }
        guard name != nil || awake(now) else { return .ignore }
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let name {
            if phrase == name { extend(now); return .wake }
            // Preserve punctuation and case in dictated text.
            let count = name.split(separator: " ").count
            let pattern = "^(?:[^\\p{L}\\p{N}]*[\\p{L}\\p{N}]+){" + String(count) + "}[ ,.!?:-]*"
            body = body.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        switch Self.words(body) {
        case "stop", "stop now", "cancel task": reset(); return .stop
        case "go to sleep", "stop listening", "end conversation": reset(); return .sleep
        case "": return .ignore
        default:
            guard cloud else { return .transcribe }
            extend(now)
            return .command(body)
        }
    }
}

/// 24 kHz, mono PCM16. A hard limit discards the entire oversized utterance.
public struct LiltwingClips {
    private var noise = 80.0
    private var preRoll = [Data]()
    private var chunks = [Data]()
    private var hot = 0, quiet = 0
    private var dropping = false
    private var recent: [Double] = []
    public init() {}
    public mutating func push(_ data: Data) -> Data? {
        guard data.count == 1920 else { return nil }
        let rms = data.withUnsafeBytes { raw -> Double in
            let s = raw.bindMemory(to: Int16.self)
            return (s.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(s.count)).squareRoot()
        }
        recent.append(rms)
        if recent.count > 25 { recent.removeFirst() }
        // Steady room noise can start above the initial threshold and never fall below it.
        if recent.count == 25, let low = recent.min(), let high = recent.max(),
           low > 150, high < low * 1.25, high < 1600 {
            noise = low
            chunks = []
            preRoll = []
            hot = 0
        }
        let speech = rms > max(150, noise * 2.2)
        quiet = speech ? 0 : quiet + 1
        if dropping {
            if quiet >= 18 { self = Self() }
            return nil
        }
        if chunks.isEmpty {
            if !speech { noise = 0.92 * noise + 0.08 * rms }
            preRoll.append(data)
            if preRoll.count > 8 { preRoll.removeFirst() }
            hot = speech ? hot + 1 : 0
            if hot >= 3 { chunks = preRoll; preRoll = []; hot = 0 }
            return nil
        }
        chunks.append(data)
        if chunks.count > 375 { chunks = []; dropping = true; return nil }
        guard quiet >= 18 else { return nil }
        let result = chunks.reduce(into: Data()) { $0.append($1) }
        chunks = []
        return result
    }
}

public enum LiltwingAudio {
    public static func wav(_ pcm: Data) -> Data {
        var out = Data()
        func tag(_ s: String) { out.append(contentsOf: s.utf8) }
        func number<T: FixedWidthInteger>(_ n: T) {
            withUnsafeBytes(of: n.littleEndian) { out.append(contentsOf: $0) }
        }
        tag("RIFF"); number(UInt32(36 + pcm.count)); tag("WAVEfmt "); number(UInt32(16))
        number(UInt16(1)); number(UInt16(1)); number(UInt32(24000)); number(UInt32(48000))
        number(UInt16(2)); number(UInt16(16)); tag("data"); number(UInt32(pcm.count)); out.append(pcm)
        return out
    }
}

public enum LiltwingUpload {
    public static func request(_ pcm: Data, key: String) -> URLRequest {
        let boundary = UUID().uuidString
        var r = URLRequest(url: URL(string: "https://api.groq.com/openai/v1/audio/transcriptions")!)
        r.httpMethod = "POST"
        r.timeoutInterval = 12
        r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        r.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
        var body = Data()
        for (name, value) in [("model", "whisper-large-v3"), ("language", "en"), ("temperature", "0")] {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"clip.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
        body.append(LiltwingAudio.wav(pcm))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        r.httpBody = body
        return r
    }

}

/// Stages single-line dictation locally. Final placement uses Freefall's quoted instant type command.
public struct LiltwingDraft {
    public enum Result: Equatable {
        case reply(String), forward(String), insert(String)
    }
    private var parts: [String] = []
    private var app: Int32?
    public init() {}
    public var active: Bool { app != nil }
    public mutating func reset() { self = Self() }

    public mutating func validateFocus(_ matchesOriginal: Bool) -> Bool {
        guard active && !matchesOriginal else { return true }
        reset()
        return false
    }

    public mutating func process(_ text: String, front: Int32) -> Result {
        let key = LiltwingTurns.words(text)
        if !active {
            if key == "start dictation" || key == "take dictation" {
                app = front
                return .reply("Dictation on. Say type draft to place the text.")
            }
            if ["type draft", "cancel draft", "cancel dictation", "discard draft", "read it back", "send it"].contains(key) {
                return .reply("No verified draft. Nothing sent.")
            }
            return .forward(text)
        }
        guard app == front else {
            reset()
            return .reply("The app changed. Draft discarded.")
        }
        switch key {
        case "cancel draft", "discard draft", "cancel dictation":
            reset()
            return .reply("Draft discarded.")
        case "scratch that", "undo last sentence":
            if !parts.isEmpty { parts.removeLast() }
            return .reply("Last part removed.")
        case "read it back":
            return .reply(parts.isEmpty ? "Empty draft." : parts.joined(separator: " "))
        case "send it":
            return .reply("Say type draft to insert without sending.")
        case "type draft":
            guard !parts.isEmpty else { return .reply("Empty draft.") }
            let body = parts.joined(separator: " ")
            reset()
            return .insert(body)
        default:
            let clean = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            guard !clean.isEmpty, !clean.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
                  (parts + [clean]).joined(separator: " ").utf8.count <= 1800 else {
                return .reply("That part could not be added.")
            }
            parts.append(clean)
            return .reply("Added.")
        }
    }
}
