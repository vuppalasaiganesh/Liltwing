import Testing
@testable import FreefallClient

struct FrameGateDriftTests {
    @Test func reportsGradualChangesAgainstTheLastChangedFrame() {
        var gate = FrameGate(threshold: 6)
        var grid = [UInt8](repeating: 80, count: FrameGate.cols * FrameGate.rows)
        let changedCell = 10 * FrameGate.cols + 9
        #expect(gate.feed(grid, width: 1280, height: 800) == [0, 0, 1280, 800])

        grid[changedCell] = 84
        #expect(gate.feed(grid, width: 1280, height: 800) == nil)
        grid[changedCell] = 88
        #expect(gate.feed(grid, width: 1280, height: 800) == [45, 50, 5, 5])
        #expect(gate.feed(grid, width: 1280, height: 800) == nil)
    }

    @Test func reportsTheChangedTilesNotOnlyTheBoxAroundThem() {
        var gate = FrameGate(threshold: 6)
        var grid = [UInt8](repeating: 80, count: FrameGate.cols * FrameGate.rows)
        _ = gate.feed(grid, width: 1280, height: 800)
        #expect(gate.changedTiles == [[0, 0, 1280, 800]])
        // Top-left corner and bottom-right corner change: the box is the
        // whole frame, the tiles are two 40 x 40 squares.
        grid[0] = 200
        grid[FrameGate.cols * FrameGate.rows - 1] = 200
        #expect(gate.feed(grid, width: 1280, height: 800) == [0, 0, 1280, 800])
        #expect(gate.changedTiles == [[0, 0, 40, 40], [1240, 760, 40, 40]])
        // Two neighbouring tiles in a row merge into one run.
        grid[8] = 10
        grid[0] = 10
        #expect(gate.feed(grid, width: 1280, height: 800) == [0, 0, 45, 5])
        #expect(gate.changedTiles == [[0, 0, 80, 40]])
        // Nothing changed: no tiles.
        #expect(gate.feed(grid, width: 1280, height: 800) == nil)
        #expect(gate.changedTiles.isEmpty)
    }
}
