import CoreGraphics
import Testing
@testable import FreefallClient

/// Where a background click puts the text insertion point (AXNode.insertionIndex).
/// Live, Wing's `click` at the end of a line in TextEdit only focused the text
/// area, and the words typed next went in at the document's start.
@Suite struct BackgroundClickCaretTests {
    /// "bananas" ends at index 26; the "s" is drawn from x 355 to 361.
    let s = CGRect(x: 355, y: 176, width: 6, height: 12)

    @Test func aClickOnACharactersLeftHalfGoesBeforeIt() {
        #expect(AXNode.insertionIndex(hit: 25, length: 1, bounds: s, text: "s", x: 356) == 25)
    }

    @Test func aClickOnItsRightHalfGoesAfterIt() {
        #expect(AXNode.insertionIndex(hit: 25, length: 1, bounds: s, text: "s", x: 360) == 26)
    }

    @Test func aClickRightOfALinesEndStaysOnThatLine() {
        // Past the last character the app names the line break: the
        // insertion point goes before it, at the end of the line, never on
        // the next line, however far right the click is.
        let newline = CGRect(x: 361, y: 176, width: 400, height: 12)
        #expect(AXNode.insertionIndex(hit: 26, length: 1, bounds: newline, text: "\n", x: 700) == 26)
        #expect(AXNode.insertionIndex(hit: 26, length: 1, bounds: newline, text: "\r\n", x: 700) == 26)
    }

    @Test func withoutBoundsItGoesBeforeTheCharacter() {
        #expect(AXNode.insertionIndex(hit: 7, length: 1, bounds: nil, text: "x", x: 999) == 7)
        #expect(AXNode.insertionIndex(hit: 7, length: 1, bounds: .zero, text: nil, x: 999) == 7)
    }
}
