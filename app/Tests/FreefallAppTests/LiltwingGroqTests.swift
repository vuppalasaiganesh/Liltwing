import Foundation
import Testing
import FreefallCore
@testable import FreefallApp

@Suite struct LiltwingGroqTests {
    @Test func recognizerResponse() throws {
        let data = Data(#"{"text":"Hey Wing, open Safari."}"#.utf8)
        #expect(try LiltwingGroq.decode(data, status: 200) == "Hey Wing, open Safari.")
        #expect(throws: LiltwingGroq.Failure.quota) { try LiltwingGroq.decode(data, status: 429) }
        #expect(throws: LiltwingGroq.Failure.key) { try LiltwingGroq.decode(data, status: 401) }
        #expect(throws: LiltwingGroq.Failure.key) { try LiltwingGroq.decode(data, status: 403) }
        #expect(throws: LiltwingGroq.Failure.provider) { try LiltwingGroq.decode(data, status: 302) }
        #expect(throws: LiltwingGroq.Failure.provider) { try LiltwingGroq.decode(data, status: 500) }
        #expect(throws: LiltwingGroq.Failure.empty) {
            try LiltwingGroq.decode(Data(#"{"text":"..."}"#.utf8), status: 200)
        }
        #expect(throws: LiltwingGroq.Failure.provider) { try LiltwingGroq.decode(Data(), status: 200) }
    }

    @Test func geminiResponse() throws {
        let data = Data(#"{"candidates":[{"content":{"parts":[{"text":"thinking","thought":true},{"text":"Hey Wing, open Safari."}]}}]}"#.utf8)
        #expect(try LiltwingGroq.decode(data, status: 200) == "Hey Wing, open Safari.")
        let badKey = Data(#"{"error":{"status":"INVALID_ARGUMENT","details":[{"reason":"API_KEY_INVALID"}]}}"#.utf8)
        #expect(throws: LiltwingGroq.Failure.key) { try LiltwingGroq.decode(badKey, status: 400) }
    }

    @Test func geminiRequestCarriesAudioAndKeyHeader() throws {
        let r = LiltwingUpload.request(Data(count: 3200), key: "k", via: .gemini)
        #expect(r.url?.absoluteString.contains(":generateContent") == true)
        #expect(r.url?.query == nil)  // the key never goes in the URL
        #expect(r.value(forHTTPHeaderField: "x-goog-api-key") == "k")
        let body = try #require(r.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        #expect(String(describing: body).contains("audio/wav"))
        #expect(LiltwingUpload.request(Data(), key: "k", via: .openai).url?.host == "api.openai.com")
        #expect(LiltwingUpload.request(Data(), key: "k", via: .groq).url?.host == "api.groq.com")
    }

    @Test func anyKeyWorksAndNoKeyFallsBackToTheMac() {
        let gemini: (String) -> Bool = { $0 == "GEMINI_API_KEY" }
        #expect(WingTranscriber.resolve(.auto, modelProvider: "Gemini gemini-3.8-flash", keepLocal: false, hasKey: gemini) == .gemini)
        #expect(WingTranscriber.resolve(.auto, modelProvider: "ChatGPT plan", keepLocal: false, hasKey: gemini) == .gemini)
        #expect(WingTranscriber.resolve(.auto, modelProvider: "OpenAI", keepLocal: false, hasKey: { _ in true }) == .openai)
        #expect(WingTranscriber.resolve(.auto, modelProvider: "Anthropic", keepLocal: false, hasKey: { _ in false }) == .device)
        #expect(WingTranscriber.resolve(.groq, modelProvider: "Gemini", keepLocal: false, hasKey: { $0 == "LILTWING_GROQ_FREE" }) == .groq)
        #expect(WingTranscriber.resolve(.openai, modelProvider: "Gemini", keepLocal: false, hasKey: gemini) == .device)
        #expect(WingTranscriber.resolve(.gemini, modelProvider: "Gemini", keepLocal: true, hasKey: gemini) == .device)
    }
}
