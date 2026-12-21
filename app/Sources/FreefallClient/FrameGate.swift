import CoreGraphics
import Foundation

/// Cheap change detection for screen frames: a dense 256 x 160 luma sample
/// grid per frame (one point every ~5 px of a 1280 px frame); a frame counts
/// as changed when any point moves by more than `threshold`. Returns the
/// changed region in frame pixels. Pure, unit tested.
///
/// The grid used to be 32 x 20 with four points per cell, which missed small
/// changes such as a few typed characters or a label update. ScreenCaptureKit
/// then stops delivering frames for the idle screen, so the brain planned and
/// verified on a frame from before the action until something else moved.
public struct FrameGate {
    public static let cols = 256, rows = 160
    public var threshold: Int
    public private(set) var last: [UInt8]?
    /// What changed in the last reported change, as row runs of `tile` x
    /// `tile` grid cells (about 40 px in a 1280 px frame), in frame pixels;
    /// empty when nothing changed. The stale-target check tests a click
    /// against these, not the one box around all of them: text streaming in
    /// one window no longer makes a click in another window look stale.
    public private(set) var changedTiles: [[Int]] = []
    public static let tile = 8

    public init(threshold: Int = 6) { self.threshold = threshold }

    /// Sample a luma grid from 32-bit BGRA (or RGBA) pixels.
    public static func grid(bytes: UnsafeRawPointer, width: Int, height: Int, bytesPerRow: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: cols * rows)
        let p = bytes.assumingMemoryBound(to: UInt8.self)
        // Sample at cell centers so a cell's point is not always its first pixel.
        let xs = (0..<cols).map { min(width - 1, ($0 * width + width / 2) / cols) * 4 }
        for r in 0..<rows {
            let row = p + min(height - 1, (r * height + height / 2) / rows) * bytesPerRow
            for c in 0..<cols {
                let o = xs[c]
                out[r * cols + c] = UInt8((Int(row[o]) * 29 + Int(row[o + 1]) * 150 + Int(row[o + 2]) * 77) >> 8)
            }
        }
        return out
    }

    /// Feed a grid; returns nil when unchanged, else the changed rect
    /// `[x, y, w, h]` in a `width` x `height` frame.
    public mutating func feed(_ grid: [UInt8], width: Int, height: Int) -> [Int]? {
        guard let prev = last, prev.count == grid.count else {
            last = grid
            changedTiles = [[0, 0, width, height]]
            return [0, 0, width, height]
        }
        let tc = Self.cols / Self.tile, tr = Self.rows / Self.tile
        var tiles = [Bool](repeating: false, count: tc * tr)
        var minC = Int.max, minR = Int.max, maxC = -1, maxR = -1
        for i in 0..<grid.count where abs(Int(grid[i]) - Int(prev[i])) > threshold {
            let r = i / Self.cols, c = i % Self.cols
            minC = min(minC, c); maxC = max(maxC, c); minR = min(minR, r); maxR = max(maxR, r)
            tiles[(r / Self.tile) * tc + c / Self.tile] = true
        }
        guard maxC >= 0 else {
            changedTiles = []
            return nil
        }
        changedTiles = Self.runs(tiles, cols: tc, rows: tr, width: width, height: height)
        // Keep the baseline until a change is reported so successive small
        // updates can accumulate instead of disappearing into heartbeats.
        last = grid
        let cw = Double(width) / Double(Self.cols), rh = Double(height) / Double(Self.rows)
        let x = Int(Double(minC) * cw), y = Int(Double(minR) * rh)
        return [x, y, Int(Double(maxC + 1) * cw) - x, Int(Double(maxR + 1) * rh) - y]
    }

    public mutating func reset() {
        last = nil
        changedTiles = []
    }

    /// Changed tiles as one rect per horizontal run, `[x, y, w, h]` in frame pixels.
    static func runs(_ tiles: [Bool], cols: Int, rows: Int, width: Int, height: Int) -> [[Int]] {
        let tw = Double(width) / Double(cols), th = Double(height) / Double(rows)
        var out: [[Int]] = []
        for r in 0..<rows {
            var c = 0
            while c < cols {
                guard tiles[r * cols + c] else { c += 1; continue }
                let start = c
                while c < cols, tiles[r * cols + c] { c += 1 }
                let x = Int(Double(start) * tw), y = Int(Double(r) * th)
                out.append([x, y, Int(Double(c) * tw) - x, Int(Double(r + 1) * th) - y])
            }
        }
        return out
    }
}
