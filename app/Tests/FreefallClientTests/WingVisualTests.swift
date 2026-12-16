import AppKit
import FreefallCore
import Testing
@testable import FreefallClient

@Suite struct WingVisualTests {
    let crop = CGRect(x:100,y:160,width:400,height:200)
    let point = CGPoint(x:300,y:260)
    let box = CGRect(x:200,y:220,width:200,height:80)

    @Test func geometryAndUnsafeChoices() {
        #expect(WingVisual.convert(CGRect(x:0.25,y:0.5,width:0.5,height:0.25),in:crop)
            == CGRect(x:200,y:210,width:200,height:50))
        let label = WingVisual.Label(text:"Search",confidence:0.98,frame:box.insetBy(dx:20,dy:15))
        #expect(WingVisual.choose(point,crop:crop,labels:[label],shapes:[])?.1 == "Search")
        #expect(WingVisual.choose(point,crop:crop,labels:[],shapes:[box])?.0 == box)
        #expect(WingVisual.choose(point,crop:crop,labels:[],shapes:[]) == nil)
        #expect(WingVisual.choose(point,crop:crop,labels:[label,label],shapes:[box]) == nil)
        #expect(WingVisual.choose(point,crop:crop,labels:[label],shapes:[box,box]) == nil)
        var bad = label
        bad.confidence = 0.45
        #expect(WingVisual.choose(point,crop:crop,labels:[bad],shapes:[box]) == nil)
        for word in ["Pay now","Delete","Submit","Allow access","Send","Password"] {
            bad = label; bad.text = word
            #expect(WingVisual.choose(point,crop:crop,labels:[bad],shapes:[box]) == nil)
        }
    }

    /// Real Vision requests on generated pixels. No desktop capture or posted input.
    @Test func localOCR() throws {
        func render(_ title: String, _ color: NSColor, plain: Bool = false) -> CGImage {
            let context = CGContext(data:nil,width:800,height:400,bitsPerComponent:8,bytesPerRow:3200,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:false)
            context.setFillColor(NSColor.white.cgColor)
            context.fill(CGRect(x:0,y:0,width:800,height:400))
            context.setFillColor(color.cgColor)
            if !plain { context.fill(CGRect(x:180,y:120,width:440,height:160)) }
            let str = NSAttributedString(string:title,attributes:[.font:NSFont.systemFont(ofSize:66,weight:.bold),
                                                                  .foregroundColor:plain ? NSColor.black : NSColor.white])
            str.draw(at:CGPoint(x:400-str.size().width/2,y:200-str.size().height/2))
            return context.makeImage()!
        }
        let image = render("Search",.black)
        let hit = try #require(WingVisual.detect(image,in:crop,gaze:point))
        #expect(hit.label.lowercased() == "search")
        #expect(hit.frame.contains(point))
        let bare = try #require(WingVisual.detect(render("Search",.black,plain:true),in:crop,gaze:point))
        #expect(bare.label.lowercased() == "search")
        let shape = try #require(WingVisual.detect(render("",.black),in:crop,gaze:point))
        #expect(shape.label == "Unlabelled shape")
        #expect(WingVisual.detect(image,in:crop,gaze:point) == hit)
        #expect(WingVisual.detect(render("Search",.blue),in:crop,gaze:point) != hit)
        #expect(WingVisual.detect(render("Delete",.black),in:crop,gaze:point) == nil)
        #expect(WingVisual.detect(image,in:crop,gaze:CGPoint(x:120,y:175)) == nil)
    }
}
