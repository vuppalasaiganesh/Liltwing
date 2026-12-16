import AppKit
import Testing
import FreefallCore
@testable import FreefallClient

@Suite struct WingMotionTests {
    let crop = CGRect(x:100,y:150,width:320,height:200)

    // A ring with an empty center, a concave chevron and a solid arrow.
    func render(_ shape: Int, offset: Int = 0, color: NSColor = .black, scale: Int = 2,
                background: NSColor = .white, cover: CGPoint? = nil, twin: Bool = false) -> CGImage {
        let ctx = CGContext(data:nil,width:320*scale,height:200*scale,bitsPerComponent:8,bytesPerRow:320*scale*4,
                           space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
        ctx.setFillColor(background.cgColor)
        ctx.fill(CGRect(x:0,y:0,width:320,height:200))
        ctx.setFillColor(color.cgColor)
        ctx.translateBy(x:CGFloat(138+offset),y:123)
        if shape == 0 {
            ctx.addEllipse(in:CGRect(x:-27,y:-27,width:54,height:54))
            ctx.addEllipse(in:CGRect(x:-14,y:-14,width:28,height:28))
            ctx.drawPath(using:.eoFill)
            if twin {
                ctx.addEllipse(in:CGRect(x:13,y:-27,width:54,height:54))
                ctx.addEllipse(in:CGRect(x:26,y:-14,width:28,height:28))
                ctx.drawPath(using:.eoFill)
            }
        } else {
            let vertices: [(Int,Int)] = shape == 1 ?
                [(-26,22),(-10,22),(20,0),(-10,-22),(-26,-22),(3,0)] :
                [(-28,8),(3,8),(3,23),(30,0),(3,-23),(3,-8),(-28,-8)]
            ctx.addLines(between:vertices.map { CGPoint(x:$0.0,y:$0.1) })
            ctx.closePath(); ctx.fillPath()
        }
        if let cover {
            ctx.setFillColor(NSColor.red.cgColor)
            ctx.fillEllipse(in:CGRect(x:cover.x-238-CGFloat(offset)-10,y:227-cover.y-10,width:20,height:20))
        }
        return ctx.makeImage()!
    }

    @Test func trackingAcrossChanges() throws {
        let gaze = CGPoint(x:238,y:227), moved = CGPoint(x:279,y:227)
        let first = try #require(WingVisual.detect(render(0),in:crop,gaze:gaze))
        #expect(first.learned)
        func follow(_ image: CGImage, verify: Bool = false) -> WingVisual? {
            first.following(image,crop:crop,gaze:moved,expected:gaze,radius:52,verify:verify)
        }
        let changed = render(0,offset:41,background:.lightGray)
        let hit = try #require(follow(changed,verify:true))
        #expect(!hit.follows(first))
        #expect(hit.frame == first.frame.offsetBy(dx:41,dy:0))
        let covered = render(0,offset:41,scale:1,cover:hit.point)
        let preview = try #require(follow(covered))
        #expect(!preview.ready)
        #expect(follow(covered,verify:true) == nil)
        #expect(preview.following(changed,crop:crop,gaze:moved,expected:moved,radius:14,verify:false)?.ready == true)
        #expect(follow(render(0,offset:41,color:.blue)) == nil)
        #expect(follow(render(1,offset:41)) == nil)
        #expect(follow(render(0,color:.white)) == nil)
        #expect(first.following(changed,crop:crop,gaze:moved,expected:gaze,radius:10,verify:false) == nil)
    }

    @Test func refusesOverlappingTwins() throws {
        let gaze = CGPoint(x:238,y:227)
        let first = try #require(WingVisual.detect(render(0),in:crop,gaze:gaze))
        let pair = render(0,offset:-20,twin:true)
        #expect(first.learned)
        #expect(first.following(pair,crop:crop,gaze:gaze,expected:gaze,radius:45,verify:false) == nil)
    }

    @Test func velocityAndExpiry() throws {
        var motion = WingTrajectory()
        for i in 0..<5 {
            motion.add(CGRect(x:40*i,y:20*i,width:20,height:20),time:Double(i)/8)
        }
        let (predicted,radius) = try #require(motion.search(time:0.625))
        #expect(predicted == CGPoint(x:210,y:110))
        #expect(radius >= hypot(40.0,20.0) && radius <= 48)
        #expect(motion.search(time:1.2) == nil)
        #expect(motion.search(time:0.4) == nil)
    }

    @Test func masksAndInterior() throws {
        let gaze = CGPoint(x:238,y:227)
        for scale in [1,2] {
            for shape in 0...2 {
                let image = render(shape,scale:scale)
                let glyph = try #require(WingGlyph.detect(image,crop:crop,gaze:gaze))
                #expect(glyph.frame.contains(gaze))
                #expect(glyph.frame.contains(glyph.point))
                #expect(glyph.clearance >= 3)
                if shape == 0 {
                    let radius = hypot(glyph.point.x-gaze.x,glyph.point.y-gaze.y)
                    #expect(radius > 14 && radius < 27)
                }
            }
        }
        #expect(WingGlyph.detect(render(0,color:.white),crop:crop,gaze:gaze) == nil)
        #expect(WingGlyph.detect(render(0,offset:-132),crop:crop,gaze:CGPoint(x:110,y:227)) == nil)
    }

    @Test func trackingAndRecording() throws {
        for shape in [1,2] {
            let before = try #require(WingVisual.detect(render(shape),in:crop,gaze:CGPoint(x:238,y:227)))
            let after = try #require(WingVisual.detect(render(shape,offset:6),in:crop,gaze:CGPoint(x:244,y:227)))
            #expect(after.follows(before))
            let different = try #require(WingVisual.detect(render(0),in:crop,gaze:CGPoint(x:238,y:227)))
            #expect(!after.follows(different))
        }
        var previous: WingVisual?
        for offset in [0,4,8,12,16] {
            let point = CGPoint(x:238+offset,y:227)
            let hit = try #require(WingVisual.detect(render(0,offset:offset),in:crop,gaze:point))
            #expect(hit.label == "Unlabelled icon")
            if let previous { #expect(hit.follows(previous)) }
            previous = hit
        }
        let last = try #require(previous)
        let replacement = try #require(WingVisual.detect(render(0,offset:16,color:.blue),in:crop,gaze:CGPoint(x:254,y:227)))
        #expect(!replacement.follows(last))
        let poster = RecordingPoster()
        #expect(WingVisualTarget.post(last.frame,point:last.point,pid:52,poster:poster))
        #expect(poster.log.count == 2)
        #expect(poster.log.allSatisfy { $0.0.x == last.point.x && $0.0.y == last.point.y && $0.1 == .process(52) })
        #expect(!WingVisualTarget.post(last.frame,point:.zero,pid:52,poster:poster))
    }

    @Test func rejectsJumpsResizesAndStaleFrames() {
        let r = CGRect(x:10,y:10,width:40,height:48)
        let moved = r.offsetBy(dx:5,dy:3)
        #expect(WingMotion.follows(r,moved))
        #expect(!WingMotion.follows(r,r.offsetBy(dx:22,dy:0)))
        #expect(!WingMotion.follows(r,r.insetBy(dx:2,dy:0)))
        #expect(WingMotion.canPost(from:r,to:moved,elapsed:0.3,latency:0.05,clearance:8))
        #expect(!WingMotion.canPost(from:r,to:moved,elapsed:0.1,latency:0.2,clearance:4))
        #expect(!WingMotion.canPost(from:r,to:r,elapsed:1.1,latency:0.05,clearance:8))
        #expect(!WingMotion.canPost(from:r,to:r,elapsed:0.1,latency:0.9,clearance:8))
    }
}
