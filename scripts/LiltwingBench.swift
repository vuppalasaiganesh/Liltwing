import Foundation

/// Synthetic offline microbenchmark. No microphone, display, account, or network.
@main struct LiltwingBench {
    static func main() {
        let silence = Data(repeating: 0, count: 1920)
        let fan = Data(repeating: 3, count: 1920)
        let tone = Data(repeating: 10, count: 1920)
        var elapsed: [Double] = []
        var total = 0
        for noise in [silence, fan] {
            var clips = LiltwingClips()
            for _ in 0..<100 {
                var segments = 0
                let start = DispatchTime.now().uptimeNanoseconds
                for i in 0..<100 {
                    if let clip = clips.push((35..<70).contains(i) ? tone : noise) {
                        precondition(clip.count <= 720000)
                        segments += 1
                    }
                }
                precondition(segments == 1)
                total += segments
                elapsed.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
            }
        }
        elapsed.sort()
        print("Segments recovered \(total)/200")
        print(String(format: "CPU-side wall time per synthetic 4 s clip, p50 %.3f ms, p95 %.3f ms",
                     elapsed[99], elapsed[189]))
    }
}
