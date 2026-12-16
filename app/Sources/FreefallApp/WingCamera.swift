import AVFoundation
import Vision
import CoreImage
import FreefallCore

/// Single serial pipeline. Only geometry crosses to the preview.
final class WingCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label: "dev.liltwing.vision", qos: .userInitiated)
    private let session = AVCaptureSession()
    private var models: WingLandmarks?
    private var last = 0.0
    private let result: (WingEyes?, Double?, [Double], String?, Double) -> Void
    init(result: @escaping (WingEyes?, Double?, [Double], String?, Double) -> Void) { self.result = result }

    func start() {
        queue.async { [self] in
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified),
                  let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input)
            else { result(nil, nil, [], "Built-in camera unavailable.",0); return }
            if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
            session.addInput(input)
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
            guard session.canAddOutput(output) else { result(nil, nil, [], "Video capture unavailable.",0); return }
            session.addOutput(output)
            if WingLandmarks.bundled {
                guard let models = WingLandmarks() else {
                    result(nil,nil,[],"Could not start the landmark models.",0); return
                }
                self.models = models
            }
            session.startRunning()
            if !session.isRunning { result(nil, nil, [], "Camera failed to start.",0) }
        }
    }
    func stop() { queue.async { [self] in session.stopRunning(); models = nil } }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - last >= 0.12, let image = CMSampleBufferGetImageBuffer(buffer) else { return }
        last = now
        if let models {
            guard let m = models.measure(CIImage(cvPixelBuffer:image)) else {
                result(nil,nil,[],"Landmark worker stopped. Start again.",now); return
            }
            result(m.eyes,m.ratio,m.extensions,nil,now)
            return
        }
        let face = VNDetectFaceLandmarksRequest()
        let hands = VNDetectHumanHandPoseRequest()
        hands.maximumHandCount = 2
        let handler = VNImageRequestHandler(cvPixelBuffer: image, orientation: .up)
        guard (try? handler.perform([face,hands])) != nil else { result(nil,nil,[],nil,now); return }
        // Losing a pupil should not hide hand feedback or disable a palm stop.
        // Desktop selection still requires a fresh, stable gaze.
        var eyes: WingEyes?
        if let faces = face.results, faces.count == 1, let f = faces.first,
           f.confidence >= 0.75, f.boundingBox.width >= 0.12, let marks = f.landmarks,
           let a = Self.eye(marks.leftEye,marks.leftPupil),
           let b = Self.eye(marks.rightEye,marks.rightPupil) {
            let box = f.boundingBox
            eyes = WingEyes((a.x+b.x)/2,(a.y+b.y)/2,box.midX,box.midY,box.width,opening:(a.opening+b.opening)/2)
        }
        var ratio: Double?
        var extensions: [Double] = []
        if let observations = hands.results, observations.count == 1,
           let joints = try? observations[0].recognizedPoints(.all),
           let thumb = joints[.thumbTip], let index = joints[.indexTip],
           let left = joints[.indexMCP], let right = joints[.littleMCP],
           [thumb,index,left,right].allSatisfy({ $0.confidence > 0.6 }) {
            let aspect = Double(CVPixelBufferGetWidth(image)) / Double(CVPixelBufferGetHeight(image))
            func span(_ a: VNRecognizedPoint, _ b: VNRecognizedPoint) -> Double {
                hypot((a.location.x-b.location.x)*aspect, a.location.y-b.location.y)
            }
            let palm = span(left,right)
            if palm > 0.045 { ratio = span(thumb,index)/palm }
            if let wrist = joints[.wrist], wrist.confidence > 0.6 {
                typealias Joint = VNHumanHandPoseObservation.JointName
                let pairs: [(Joint,Joint)] = [(.indexTip,.indexPIP), (.middleTip,.middlePIP),
                                              (.ringTip,.ringPIP), (.littleTip,.littlePIP)]
                for (tip, middle) in pairs {
                    guard let end = joints[tip], let mid = joints[middle],
                          min(end.confidence,mid.confidence) > 0.6, span(wrist,mid) > 0.03 else { continue }
                    extensions.append(span(wrist,end) / span(wrist,mid))
                }
            }
        }
        result(eyes,ratio,extensions,nil,now)
    }

    private static func eye(_ contour: VNFaceLandmarkRegion2D?, _ pupil: VNFaceLandmarkRegion2D?) -> (x:Double,y:Double,opening:Double)? {
        guard let points = contour?.normalizedPoints, let p = pupil?.normalizedPoints.first,
              let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max(),
              maxX - minX > 0.05, maxY - minY > 0.08 * (maxX - minX),
              (minX...maxX).contains(p.x), (minY...maxY).contains(p.y) else { return nil }
        return ((p.x-minX)/(maxX-minX), (p.y-(minY+maxY)/2)/(maxX-minX), (maxY-minY)/(maxX-minX))
    }
}
