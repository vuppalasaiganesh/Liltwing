import CoreGraphics
import CryptoKit
import Foundation
import FreefallCore
import Vision

/// One local screenshot crop, in Quartz display points. Never sent to a provider.
public struct WingVisual: Equatable {
    public let frame: CGRect
    public let label: String
    public let point: CGPoint
    let clearance: Double
    private let signature: Data

    private var tracker: WingTracker? = nil
    public var learned: Bool { tracker != nil }
    public private(set) var ready = true

    func following(_ image: CGImage, crop: CGRect, gaze: CGPoint,
                   expected: CGPoint, radius: Double, verify: Bool) -> Self? {
        guard let tracker, let match = tracker.locate(image,crop:crop,gaze:gaze,
            expected:expected,radius:radius) else { return nil }
        if verify {
            // Re-run OCR and segmentation independently before posting. Never
            // substitute a prediction or redirect to a different interior point.
            guard ready, match.ready, let fresh = Self.detect(image,in:crop,gaze:gaze),
                  fresh.label == label, fresh.frame == match.frame, fresh.point == match.point,
                  fresh.learned else { return nil }
            return fresh
        }
        return Self(frame:match.frame,label:label,point:match.point,clearance:clearance,
                    signature:signature,tracker:tracker,ready:match.ready)
    }

    func follows(_ previous: Self) -> Bool {
        label == previous.label && signature == previous.signature &&
        WingMotion.follows(previous.frame,frame) &&
        point.x - frame.minX == previous.point.x - previous.frame.minX &&
        point.y - frame.minY == previous.point.y - previous.frame.minY
    }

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
        // Some macOS installations fail to load the current accurate OCR
        // reader. Retry with a fresh request and the prior accurate reader.
        // An OCR error must never masquerade as a control without a label.
        func read(_ revision: Int) throws -> ([VNRecognizedTextObservation],[VNRectangleObservation])? {
            let text = VNRecognizeTextRequest()
            text.revision = revision
            text.recognitionLevel = .accurate
            text.usesLanguageCorrection = false
            text.recognitionLanguages = ["en-US"]
            let rectangles = VNDetectRectanglesRequest()
            rectangles.minimumAspectRatio = 0.1
            rectangles.minimumConfidence = 0.8
            rectangles.minimumSize = 0.055
            rectangles.quadratureTolerance = 8
            rectangles.maximumObservations = 16
            try VNImageRequestHandler(cgImage:image,orientation:.up).perform([text,rectangles])
            guard let lines = text.results, let boxes = rectangles.results else { return nil }
            return (lines,boxes)
        }
        let normal = VNRecognizeTextRequest.defaultRevision
        let result: ([VNRecognizedTextObservation],[VNRectangleObservation])?
        do { result = try read(normal) }
        catch {
            let fallback = VNRecognizeTextRequestRevision2
            guard normal != fallback, VNRecognizeTextRequest.supportedRevisions.contains(fallback) else { return nil }
            result = try? read(fallback)
        }
        guard let (lines,rects) = result else { return nil }
        let labels = lines.map { line -> Label in
            let best = line.topCandidates(1).first
            return Label(text:best?.string ?? "",confidence:best?.confidence ?? 0,
                         frame:convert(line.boundingBox,in:crop))
        }
        let shapes = rects.map { convert($0.boundingBox,in:crop) }
        let frame: CGRect, name: String, point: CGPoint, clearance: Double
        var isGlyph = false
        // Vision can fit several rectangles to the empty center of a ring.
        // Prefer a single connected non-solid mask when it contains all such
        // detections or a single concentric outer fit. Never bypass OCR labels.
        let boxes = shapes.filter { $0.contains(gaze) }
        if let glyph = WingGlyph.detect(image,crop:crop,gaze:gaze),
           (glyph.fill < 0.88 || boxes.isEmpty),
           boxes.allSatisfy({ box in
               let r = glyph.frame
               return r.insetBy(dx:-2,dy:-2).contains(box) ||
                   (boxes.count == 1 && box.contains(r) && box.width <= r.width*1.45 &&
                    box.height <= r.height*1.45 && hypot(box.midX-r.midX,box.midY-r.midY) <= 3)
           }),
           !labels.contains(where: { $0.frame.intersects(glyph.frame.insetBy(dx:-5,dy:-5)) }) {
            isGlyph = true
            frame = glyph.frame; name = "Unlabelled icon"
            point = glyph.point; clearance = Double(glyph.clearance)
        } else {
            guard let (r, text) = choose(gaze,crop:crop,labels:labels,shapes:shapes) else { return nil }
            frame = r; name = text
            point = CGPoint(x:r.midX,y:r.midY)
            clearance = min(r.width,r.height)/2
        }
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
        var hit = Self(frame:frame,label:name,point:point,clearance:clearance,signature:Data(hash))
        if isGlyph {
            hit.tracker = WingTracker(image,crop:crop,frame:frame,point:point,clearance:clearance)
        }
        return hit
    }
}
