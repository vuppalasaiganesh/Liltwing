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

    // Recognizers spell the invented name many ways ("Lil Twing", "Little Wing",
    // "Lilt Wings"), so the name is matched by spelling distance, not a fixed list.
    private static let wakeTargets = ["liltwing", "littlewing", "freefall"]
    // "Wing" is too short for spelling distance ("wink", "ring" and "win" are one
    // edit away), so only these spellings of it count, right after "hey".
    private static let shortNames: Set<String> = ["wing", "wings", "whing"]
    private static let greetings: Set<String> = ["hey", "hi", "hay"]
    private static let fillers: Set<String> = ["okay", "ok", "oh", "um", "uh", "so"]

    /// How many leading words form the wake phrase ("hey" plus a name that is
    /// at most two edits from a wake target), or nil. One filler word may come first.
    public static func wakeLength(_ phrase: String) -> Int? {
        let tokens = phrase.split(separator: " ").map(String.init)
        var start = 0
        if start < tokens.count, fillers.contains(tokens[start]) { start += 1 }
        guard start < tokens.count, greetings.contains(tokens[start]) else { return nil }
        start += 1
        var best: (distance: Int, count: Int)?
        for count in 1...3 where start + count <= tokens.count {
            let joined = tokens[start..<start + count].joined()
            guard joined.count <= 12 else { break }
            for target in wakeTargets {
                let d = distance(joined, target)
                if d <= 2, best.map({ d < $0.distance }) ?? true { best = (d, count) }
            }
        }
        if let best { return start + best.count }
        // The long names win first, so "Hey Lil Wing" is still one wake phrase.
        return start < tokens.count && shortNames.contains(tokens[start]) ? start + 1 : nil
    }

    /// Levenshtein distance.
    public static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for (i, ca) in a.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, cb) in b.enumerated() {
                let above = row[j + 1]
                row[j + 1] = min(above + 1, row[j] + 1, diagonal + (ca == cb ? 0 : 1))
                diagonal = above
            }
        }
        return row[b.count]
    }

    public static func addressedElsewhere(_ text: String) -> Bool {
        let padded = " " + words(text) + " "
        return ["jarvis", "jervis", "siri", "alexa", "hey google"].contains { padded.contains(" " + $0 + " ") }
    }

    public mutating func evaluate(_ text: String, now: TimeInterval, cloud: Bool = false) -> Decision {
        let phrase = Self.words(text)
        guard !phrase.isEmpty else { return .ignore }
        if Self.addressedElsewhere(text) { reset(); return .ignore }
        // Both the local and the cloud transcript must contain the wake phrase
        // unless a conversation is already open.
        let wake = Self.wakeLength(phrase)
        guard wake != nil || awake(now) else { return .ignore }
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let count = wake {
            if count == phrase.split(separator: " ").count { extend(now); return .wake }
            // Preserve punctuation and case in dictated text.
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
    public var collecting: Bool { !chunks.isEmpty }
    private var dropping = false
    private var recent: [Double] = []
    private let silence: Int
    public init(shortCommands: Bool = false) { silence = shortCommands ? 11 : 18 }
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
            if quiet >= silence { self = Self(shortCommands:silence == 11) }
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
        guard quiet >= silence else { return nil }
        let result = chunks.reduce(into: Data()) { $0.append($1) }
        chunks = []
        return result
    }
}

public enum LiltwingAudio {
    /// 24 kHz mono 16-bit PCM to 16 kHz, the rate speech services work at:
    /// a third less to upload with nothing lost for speech.
    public static func downsample16k(_ pcm: Data) -> Data {
        let n = pcm.count / 2
        guard n >= 3 else { return pcm }
        var input = [Int16](repeating: 0, count: n)
        _ = input.withUnsafeMutableBytes { pcm.copyBytes(to: $0) }
        let count = n * 2 / 3
        var out = [Int16](repeating: 0, count: count)
        for i in 0..<count {
            // Output sample i sits at input position 1.5 i; blend the neighbors
            // with a light smoothing so higher tones don't fold back.
            let x = Double(i) * 1.5
            let j = Int(x), f = x - Double(j)
            let a = Double(input[j]), b = Double(input[min(j + 1, n - 1)])
            let prev = Double(input[max(j - 1, 0)])
            let v = 0.25 * prev + 0.75 * (a + (b - a) * f)
            out[i] = Int16(max(-32768, min(32767, v.rounded())))
        }
        return out.withUnsafeBytes { Data($0) }
    }

    public static func wav(_ pcm: Data, rate: UInt32 = 24000) -> Data {
        var out = Data()
        func tag(_ s: String) { out.append(contentsOf: s.utf8) }
        func number<T: FixedWidthInteger>(_ n: T) {
            withUnsafeBytes(of: n.littleEndian) { out.append(contentsOf: $0) }
        }
        tag("RIFF"); number(UInt32(36 + pcm.count)); tag("WAVEfmt "); number(UInt32(16))
        number(UInt16(1)); number(UInt16(1)); number(rate); number(rate * 2)
        number(UInt16(2)); number(UInt16(16)); tag("data"); number(UInt32(pcm.count)); out.append(pcm)
        return out
    }
}

/// Where "Hey Wing" sends the command audio after the on-device wake check.
/// Any of these works; `device` needs no key and keeps the audio on the Mac.
public enum WingTranscriber: String, CaseIterable, Sendable {
    case auto, gemini, openai, groq, device

    public var label: String {
        switch self {
        case .auto: return "Automatic"
        case .gemini: return "Gemini"
        case .openai: return "OpenAI"
        case .groq: return "Groq"
        case .device: return "On this Mac (no key)"
        }
    }

    /// Keychain accounts that can hold this provider's key, first wins.
    public var accounts: [String] {
        switch self {
        case .gemini: return ["GEMINI_API_KEY", "GOOGLE_API_KEY"]
        case .openai: return ["OPENAI_API_KEY"]
        case .groq: return ["GROQ_API_KEY", "LILTWING_GROQ_FREE"]
        case .auto, .device: return []
        }
    }

    /// Daily and per-minute caps that guard against a runaway microphone.
    /// Groq's free plan is small; paid keys get more room.
    public var limits: (day: Int, minute: Int) {
        switch self {
        case .groq: return (95, 9)
        case .device: return (100_000, 1000)
        default: return (1500, 20)
        }
    }

    /// Picks a concrete transcriber. A choice the user made wins when its key
    /// exists; Automatic prefers the provider of the model in use, then any key,
    /// then the Mac's own recognizer, so hands-free never needs a particular key.
    public static func resolve(_ choice: WingTranscriber, modelProvider: String, keepLocal: Bool,
                               hasKey: (String) -> Bool) -> WingTranscriber {
        if keepLocal { return .device }
        func usable(_ t: WingTranscriber) -> Bool { t == .device || t.accounts.contains(where: hasKey) }
        if choice != .auto { return usable(choice) ? choice : .device }
        let p = modelProvider.lowercased()
        let preferred: WingTranscriber? = p.contains("gemini") || p.contains("google") ? .gemini
            : p.contains("openai") || p.contains("chatgpt") || p.contains("codex") ? .openai
            : p.contains("groq") ? .groq : nil
        if let preferred, usable(preferred) { return preferred }
        return [.gemini, .openai, .groq].first(where: usable) ?? .device
    }
}

public enum LiltwingUpload {
    /// The prompt teaches the transcriber the invented wake name's spelling. It
    /// holds no command, so an echoed prompt can only ever be a bare wake phrase.
    static let hint = "Hey Wing."
    public static let geminiModel = "gemini-3.5-flash-lite"

    /// A tiny request to the speech service's host, sent when Wing hears its
    /// name, so the secure connection is open before the command arrives.
    /// It carries no audio and no key.
    public static func warmUp(_ provider: WingTranscriber) -> URLRequest? {
        let host: String
        switch provider {
        case .gemini: host = "https://generativelanguage.googleapis.com/"
        case .openai: host = "https://api.openai.com/"
        case .groq: host = "https://api.groq.com/"
        case .auto, .device: return nil
        }
        var r = URLRequest(url: URL(string: host)!)
        r.httpMethod = "HEAD"
        r.timeoutInterval = 5
        return r
    }

    public static func request(_ pcm: Data, key: String, via provider: WingTranscriber = .groq) -> URLRequest {
        switch provider {
        case .gemini: return gemini(pcm, key: key)
        case .openai: return whisper(pcm, key: key, url: "https://api.openai.com/v1/audio/transcriptions", model: "whisper-1")
        default: return whisper(pcm, key: key, url: "https://api.groq.com/openai/v1/audio/transcriptions", model: "whisper-large-v3")
        }
    }

    static func whisper(_ pcm: Data, key: String, url: String, model: String) -> URLRequest {
        let boundary = UUID().uuidString
        var r = URLRequest(url: URL(string: url)!)
        r.httpMethod = "POST"
        r.timeoutInterval = 12
        r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        r.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
        var body = Data()
        for (name, value) in [("model", model), ("language", "en"), ("temperature", "0"), ("prompt", hint)] {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"clip.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
        body.append(LiltwingAudio.wav(LiltwingAudio.downsample16k(pcm), rate: 16000))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        r.httpBody = body
        return r
    }

    static func gemini(_ pcm: Data, key: String) -> URLRequest {
        var r = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(geminiModel):generateContent")!)
        r.httpMethod = "POST"
        r.timeoutInterval = 15
        r.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let instruction = "Transcribe this English speech exactly as spoken. The assistant's name is Wing (\(hint)). Reply with the words only, no quotes or notes. If there is no speech, reply with nothing."
        let payload: [String: Any] = [
            "contents": [["role": "user", "parts": [
                ["inline_data": ["mime_type": "audio/wav", "data": LiltwingAudio.wav(LiltwingAudio.downsample16k(pcm), rate: 16000).base64EncodedString()]],
                ["text": instruction],
            ]]],
            "generationConfig": ["temperature": 0, "maxOutputTokens": 200],
        ]
        r.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        return r
    }

    /// Text from either response shape: Whisper's `{"text"}` or Gemini's candidates.
    public static func text(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let t = json["text"] as? String { return t }
        guard let parts = ((json["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any])?["parts"] as? [[String: Any]]
        else { return nil }
        return parts.filter { $0["thought"] as? Bool != true }.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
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
