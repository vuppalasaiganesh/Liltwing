import CoreGraphics
import Foundation
import Testing
@testable import FreefallClient

/// Where a background click puts the text insertion point (AXNode.insertionIndex),
/// and what a background double or triple click selects (AXNode.unitRange).
/// Live, Wing's `click` at the end of a line in TextEdit only focused the text
/// area, and the words typed next went in at the document's start; a double
/// click on "green" selected nothing, so `type "yellow"` did not replace it.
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

    let doc = "Colors: red green blue\nDelete me: REMOVE this word\n"

    @Test func aDoubleClickSelectsTheWordUnderIt() {
        let s = doc as NSString
        for offset in [12, 14, 16] {  // g, e, n of "green"
            let r = AXNode.unitRange(in: doc, at: offset, clicks: 2)
            #expect(r.map { s.substring(with: $0) } == "green")
        }
        #expect(AXNode.unitRange(in: doc, at: 0, clicks: 2).map { s.substring(with: $0) } == "Colors")
        let remove = s.range(of: "REMOVE").location
        #expect(AXNode.unitRange(in: doc, at: remove + 5, clicks: 2) == NSRange(location: remove, length: 6))
    }

    @Test func offAWordItSelectsTheSpacesOrTheOneCharacter() {
        let s = "a   b, c" as NSString
        #expect(AXNode.unitRange(in: s as String, at: 2, clicks: 2) == NSRange(location: 1, length: 3))
        #expect(AXNode.unitRange(in: s as String, at: 5, clicks: 2) == NSRange(location: 5, length: 1))  // the comma
    }

    @Test func aTripleClickSelectsTheParagraphWithItsLineBreak() {
        let s = doc as NSString
        let r = AXNode.unitRange(in: doc, at: 30, clicks: 3)
        #expect(r.map { s.substring(with: $0) } == "Delete me: REMOVE this word\n")
        #expect(AXNode.unitRange(in: doc, at: 3, clicks: 3).map { s.substring(with: $0) } == "Colors: red green blue\n")
    }

    @Test func offsetsOutsideTheTextSelectNothing() {
        #expect(AXNode.unitRange(in: "abc", at: 3, clicks: 2) == nil)
        #expect(AXNode.unitRange(in: "abc", at: -1, clicks: 2) == nil)
        #expect(AXNode.unitRange(in: "", at: 0, clicks: 3) == nil)
    }

    @Test func wordsAreCountedInUTF16LikeTheAccessibilityAPI() {
        let text = "😀 green"  // the emoji is 2 UTF-16 units
        #expect(AXNode.unitRange(in: text, at: 4, clicks: 2) == NSRange(location: 3, length: 5))
    }
}
