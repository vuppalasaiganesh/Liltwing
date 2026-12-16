import Foundation
import Testing
@testable import FreefallApp

@Suite struct LiltwingGroqTests {
    @Test func recognizerResponse() throws {
        let data = Data(#"{"text":"Hey Liltwing, open Safari."}"#.utf8)
        #expect(try LiltwingGroq.decode(data, status: 200) == "Hey Liltwing, open Safari.")
        #expect(throws: LiltwingGroq.Failure.quota) { try LiltwingGroq.decode(data, status: 429) }
        #expect(throws: LiltwingGroq.Failure.key) { try LiltwingGroq.decode(data, status: 401) }
        #expect(throws: LiltwingGroq.Failure.key) { try LiltwingGroq.decode(data, status: 403) }
        #expect(throws: LiltwingGroq.Failure.provider) { try LiltwingGroq.decode(data, status: 302) }
        #expect(throws: LiltwingGroq.Failure.provider) { try LiltwingGroq.decode(data, status: 500) }
        #expect(throws: LiltwingGroq.Failure.empty) {
            try LiltwingGroq.decode(Data(#"{"text":"..."}"#.utf8), status: 200)
        }
        #expect(throws: DecodingError.self) { try LiltwingGroq.decode(Data(), status: 200) }
    }
}
