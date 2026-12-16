import CoreGraphics
import CryptoKit
import Foundation
import FreefallCore
import Vision

/// One local screenshot crop, in Quartz display points. Never sent to a provider.
public struct WingVisual: Equatable {
    public let frame: CGRect
    public let label: String
    private let signature: Data

    struct Label {
        var text: String
        var confidence: Float
        var frame: CGRect
    }

    static func convert(_ box: CGRect, in crop: CGRect) -> CGRect {
        CGRect(x: crop.minX + box.minX * crop.width, y: crop.minY + (1-box.maxY) * crop.height,
               width: box.width * crop.width, height: box.height * crop.height).integral
    }

    /// The gaze must actually intersect a detected shape or a recognized text line.
    /// Unreadable text cannot silently become an unlabelled rectangle.
    static func choose(_ gaze: CGPoint, crop: CGRect, labels: [Label], shapes: [CGRect]) -> (CGRect,String)? {
        guard crop.contains(gaze) else { return nil }
        let boxes = shapes.filter {
            $0.contains(gaze) && $0.width >= 18 && $0.height >= 16 &&
            $0.width <= 300 && $0.height <= 140 && crop.insetBy(dx: 2,dy: 2).contains($0)
        }
        guard boxes.count <= 1 else { return nil }
        let nearby = labels.filter { line in
            if let box = boxes.first { return box.intersects(line.frame) }
            return line.frame.insetBy(dx: -4,dy: -4).contains(gaze)
        }
        if nearby.isEmpty, let box = boxes.first { return (box,"Unlabelled shape") }
        guard nearby.count == 1, let line = nearby.first, line.confidence >= 0.75,
              line.frame.height >= 8, line.frame.width <= 300, line.text.count <= 60,
              crop.insetBy(dx: 3,dy: 3).contains(line.frame),
              boxes.first?.contains(line.frame) != false,
              WingHit.match([WingHit("AXButton", names:[line.text], pressable:true), WingHit("AXWindow")],
                            app:"visual") != nil else { return nil }
        return (boxes.first ?? line.frame, line.text)
    }

    public static func detect(_ image: CGImage, in crop: CGRect, gaze: CGPoint) -> Self? {
        guard crop.width > 0, crop.height > 0, crop.contains(gaze) else { return nil }
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.usesLanguageCorrection = false
        text.recognitionLanguages = ["en-US"]
        let rectangles = VNDetectRectanglesRequest()
        rectangles.minimumAspectRatio = 0.1
        rectangles.minimumConfidence = 0.8
        rectangles.minimumSize = 0.055
        rectangles.quadratureTolerance = 8
        rectangles.maximumObservations = 16
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        do { try handler.perform([text,rectangles]) } catch { return nil }
        guard let lines = text.results, let rects = rectangles.results else { return nil }
        let labels = lines.map { line -> Label in
            let best = line.topCandidates(1).first
            return Label(text:best?.string ?? "",confidence:best?.confidence ?? 0,
                         frame:convert(line.boundingBox,in:crop))
        }
        let shapes = rects.map { convert($0.boundingBox,in:crop) }
        guard let (frame,name) = choose(gaze,crop:crop,labels:labels,shapes:shapes) else { return nil }
        // Fingerprint exact pixels around the selected object, including nearby context.
        let region = frame.insetBy(dx:-6,dy:-6).intersection(crop)
        let sx = Double(image.width)/crop.width, sy = Double(image.height)/crop.height
        let area = CGRect(x:(region.minX-crop.minX)*sx,y:(region.minY-crop.minY)*sy,
                          width:region.width*sx,height:region.height*sy).integral
        guard let detail = image.cropping(to:area),
              let ctx = CGContext(data:nil,width:detail.width,height:detail.height,bitsPerComponent:8,
                   bytesPerRow:detail.width*4,space:CGColorSpaceCreateDeviceRGB(),
                   bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),let bytes = ctx.data else { return nil }
        ctx.draw(detail,in:CGRect(x:0,y:0,width:detail.width,height:detail.height))
        let hash = SHA256.hash(data:Data(bytes:bytes,count:ctx.bytesPerRow*ctx.height))
        return Self(frame:frame,label:name,signature:Data(hash))
    }
}
