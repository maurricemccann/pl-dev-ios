import SwiftUI
import ARKit
import Vision

// Psyclaupse's Hands sensor on the phone (S368, Phase 1 Mode A1): the back LiDAR camera reads both hands and sends only the hand
// record to the PC call server, which uses it in place of the webcam. No picture leaves this iPhone and nothing is recorded.
// The camera runs only after his tap, and stops on leaving the page, on the phone locking, or when the PC stops answering.

/// One hand, in the shape the PC call server's POST /hands takes (pl-call serve.py phone_hand_record). Coordinates are the PC's:
/// x and px are mirrored, so his right hand moving right moves right on the PC screen. A nil dist is left out, which the PC reads as none.
struct PhoneHand: Encodable, Sendable {
    let x, y, px, py, gap, size, line: Double
    let pinch: Bool
    let palm: [Double]
    let lm: [[Double]]
    let fingers, fp: Int
    let shape, dir: String
    let dist: Double?
    let side: String   // "left" or "right" is his real hand as Vision names it; "" when it cannot tell
}

struct PhoneHandsRecord: Encodable, Sendable {
    let hands: [PhoneHand]
    let asp: Double   // width over height of the upright picture the points are measured in
    let fps: Int      // sends a second, as counted on this phone
}

/// The one camera session and its frames. ARKit calls the delegate on the main queue; Vision and the depth read run on `work`,
/// one frame at a time, and a frame that arrives while one is in hand is dropped, never queued.
final class HandsCamera: NSObject, ARSessionDelegate, @unchecked Sendable {
    private let session = ARSession()
    private let work = DispatchQueue(label: "pldev.hands.read", qos: .userInitiated)
    private let reader = HandReader()   // touched only on `work`
    private var busy = false            // touched only on the main queue
    private var last: TimeInterval = 0
    var onHands: (@Sendable ([PhoneHand], Double) -> Void)?
    var onProblem: (@Sendable (String) -> Void)?

    override init() {
        super.init()
        session.delegate = self
    }

    func run() {
        let config = ARWorldTrackingConfiguration()
        config.frameSemantics = .sceneDepth   // LiDAR distance; the caller checks supportsFrameSemantics first
        session.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    func pause() { session.pause() }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard !busy, frame.timestamp - last >= 1.0 / 30.0 else { return }   // at most 30 a second
        last = frame.timestamp
        busy = true
        let buffers = FrameBuffers(image: frame.capturedImage, depth: frame.sceneDepth?.depthMap)
        work.async {
            // the sensor picture is landscape and is read turned upright, so the upright width is the buffer's height
            let asp = Double(CVPixelBufferGetHeight(buffers.image)) / Double(max(CVPixelBufferGetWidth(buffers.image), 1))
            let hands = (try? self.reader.read(buffers.image, depth: buffers.depth, asp: asp)) ?? []   // a frame Vision cannot read counts as no hands
            DispatchQueue.main.async { self.busy = false }
            self.onHands?(hands, asp)
        }
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        onProblem?("The camera did not start. Allow the camera for PL DEV in Settings, then tap Start again.")
    }

    func sessionWasInterrupted(_ session: ARSession) {
        onProblem?("Another app or the phone took the camera. Tap Start again when it is free.")
    }
}

private struct FrameBuffers: @unchecked Sendable {
    let image: CVPixelBuffer
    let depth: CVPixelBuffer?
}

/// Vision hand pose to the PC's hand record. Only on the work queue (it holds the pinch and fingers-held state between frames).
final class HandReader: @unchecked Sendable {
    private let request: VNDetectHumanHandPoseRequest
    // Vision's 21 joints in MediaPipe order, which is the order the PC's shape reading uses.
    private let order: [VNHumanHandPoseObservation.JointName] = [
        .wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip,
        .indexMCP, .indexPIP, .indexDIP, .indexTip,
        .middleMCP, .middlePIP, .middleDIP, .middleTip,
        .ringMCP, .ringPIP, .ringDIP, .ringTip,
        .littleMCP, .littlePIP, .littleDIP, .littleTip]
    private var pinching = [false, false]
    private var held = [0, 0]
    private var count = 0

    init() {
        request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = 2
    }

    func read(_ image: CVPixelBuffer, depth: CVPixelBuffer?, asp: Double) throws -> [PhoneHand] {
        // .right: the sensor picture is landscape, so this turns it upright to match a phone held in portrait; the depth map shares the sensor's layout.
        try VNImageRequestHandler(cvPixelBuffer: image, orientation: .right, options: [:]).perform([request])
        var seen: [(points: [(x: Double, y: Double)], side: String)] = []
        for obs in request.results ?? [] {
            if let points = joints(obs) { seen.append((points: points, side: sideName(obs))) }
        }
        let hands = seen.sorted { $0.points[9].x > $1.points[9].x }   // left to right as the PC mirror shows it
        if hands.count != count { count = hands.count; pinching = [false, false]; held = [0, 0] }
        return hands.enumerated().map { hand($0.element.points, index: $0.offset, depth: depth, asp: asp, side: $0.element.side) }
    }

    /// His real hand as Vision names it. Not yet checked on his phone against a real left and a real right (the spec lists it as not known).
    private func sideName(_ obs: VNHumanHandPoseObservation) -> String {
        switch obs.chirality {
        case .left: return "left"
        case .right: return "right"
        default: return ""
        }
    }

    /// The 21 joints in picture coordinates: x to the right, y down, 0 to 1. Nil when any joint is missing or unsure.
    private func joints(_ obs: VNHumanHandPoseObservation) -> [(x: Double, y: Double)]? {
        guard let points = try? obs.recognizedPoints(.all) else { return nil }
        var out: [(x: Double, y: Double)] = []
        for name in order {
            guard let p = points[name], p.confidence > 0.3 else { return nil }
            out.append((Double(p.location.x), 1 - Double(p.location.y)))   // Vision's y is up; the PC's is down
        }
        return out
    }

    private func hand(_ P: [(x: Double, y: Double)], index i: Int, depth: CVPixelBuffer?, asp: Double, side: String) -> PhoneHand {
        // distances in true proportions (x scaled by the picture's width over height), so a sideways gap and an upright one measure the same
        func d(_ a: Int, _ b: Int) -> Double { hypot((P[a].x - P[b].x) * asp, P[a].y - P[b].y) }
        func r(_ v: Double) -> Double { (v * 10000).rounded() / 10000 }   // four places is finer than a pixel and keeps two hands near 1 KB a send
        let size = max(d(0, 9), 1e-4)
        let gap = d(4, 8) / size
        // shortcut: barehands' on and off gaps only, without its motion and probation rules; upgrade when a fast pinch misreads
        let pinch = pinching[i] ? gap < 0.55 : gap < 0.32
        pinching[i] = pinch

        func ext(_ t: Int, _ m: Int) -> Bool { let md = d(m, 0); return md > 0 && d(t, 0) > 1.45 * md }
        let up = [ext(8, 5), ext(12, 9), ext(16, 13), ext(20, 17)]
        let chain = d(2, 3) + d(3, 4)
        let straight = chain > 0 && d(2, 4) / chain > 0.9
        let thumb = (straight && d(4, 5) / size > 0.45) || d(4, 13) / size > 0.9
        let fingers = up.filter { $0 }.count + (thumb ? 1 : 0)
        var shape = ""
        if thumb && !up.contains(true) {
            let rise = (P[2].y - P[4].y) / size
            shape = rise > 0.5 ? "thumbs_up" : rise < -0.5 ? "thumbs_down" : ""
        } else if fingers == 0 { shape = "fist"
        } else if up.allSatisfy({ $0 }) { shape = "palm"
        } else if up[0] && !up[1] && !up[2] && !up[3] { shape = "point"
        } else if up[0] && up[1] && !up[2] && !up[3] { shape = "victory"
        } else if up[0] && up[3] && !up[1] && !up[2] { shape = "rock" }
        let dx = -(P[12].x - P[0].x) * asp, dy = P[12].y - P[0].y   // mirrored, as the PC reads it
        let pointing = abs(dx) > abs(dy) * 1.3 ? (dx > 0 ? "right" : "left") : abs(dy) > abs(dx) * 1.3 ? (dy > 0 ? "down" : "up") : ""

        var fp = 0   // which finger the thumb pinches besides the index: 2 middle, 3 ring, 4 little
        if !pinch && gap > 0.45 {
            let cand = [(2, d(4, 12) / size), (3, d(4, 16) / size), (4, d(4, 20) / size)]
            let best = cand.min { $0.1 < $1.1 }!
            if held[i] != 0, let held = cand.first(where: { $0.0 == held[i] })?.1, held < 0.45 { fp = self.held[i] }
            else if best.1 < 0.30 { fp = best.0 }
        }
        held[i] = fp

        let palm = P[9]
        // depth map: its x is the picture's y, its y is 1 minus the picture's x (the same turn as the .right orientation above)
        let metres = depth.flatMap { HandReader.metres($0, x: palm.y, y: 1 - palm.x) }
        return PhoneHand(x: r(1 - P[8].x), y: r(P[8].y),
                         px: r(1 - (P[4].x + P[8].x) / 2), py: r((P[4].y + P[8].y) / 2),
                         gap: r(gap), size: r(size), line: 0.32, pinch: pinch,
                         palm: [r(1 - palm.x), r(palm.y)], lm: P.map { [r(1 - $0.x), r($0.y)] },
                         fingers: fingers, fp: fp, shape: shape, dir: shape == "palm" ? pointing : "",
                         dist: metres.map(r), side: side)
    }

    /// Distance in metres at a point (0 to 1 each way): the middle of a 3 by 3 patch of valid readings, so one bad pixel does not decide it.
    private static func metres(_ buf: CVPixelBuffer, x: Double, y: Double) -> Double? {
        guard x.isFinite, y.isFinite, CVPixelBufferGetPixelFormatType(buf) == kCVPixelFormatType_DepthFloat32 else { return nil }
        _ = CVPixelBufferLockBaseAddress(buf, .readOnly)
        defer { _ = CVPixelBufferUnlockBaseAddress(buf, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buf) else { return nil }
        let w = CVPixelBufferGetWidth(buf), h = CVPixelBufferGetHeight(buf), stride = CVPixelBufferGetBytesPerRow(buf)
        let cx = Int(min(max(x, 0), 1) * Double(w - 1)), cy = Int(min(max(y, 0), 1) * Double(h - 1))
        var vals: [Double] = []
        for ry in max(cy - 1, 0)...min(cy + 1, h - 1) {
            for rx in max(cx - 1, 0)...min(cx + 1, w - 1) {
                let v = Double(base.load(fromByteOffset: ry * stride + rx * MemoryLayout<Float32>.size, as: Float32.self))
                if v.isFinite, v > 0.1, v < 8 { vals.append(v) }   // LiDAR reads about 0.2 to 5 m; anything else is no reading
            }
        }
        return vals.isEmpty ? nil : vals.sorted()[vals.count / 2]
    }
}

/// The page's state and the one POST a frame makes. One send at a time: a frame whose send has not returned is dropped.
@MainActor @Observable final class PhoneHands {
    static var canRead: Bool { ARWorldTrackingConfiguration.isSupported && ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) }

    var running = false
    var seen = 0
    var dists: [Double?] = []
    var perSecond = 0
    var problem: String?

    @ObservationIgnored private let camera = HandsCamera()
    @ObservationIgnored private var sendTimes: [Date] = []
    @ObservationIgnored private var sending = false
    @ObservationIgnored private var failingSince: Date?

    func start(model: AppModel) {
        guard Self.canRead, !running else { return }
        problem = nil; failingSince = nil
        camera.onHands = { [weak self] hands, asp in Task { @MainActor in self?.receive(hands, asp: asp, model: model) } }
        camera.onProblem = { [weak self] msg in Task { @MainActor in self?.fail(msg) } }
        camera.run()
        running = true
        UIApplication.shared.isIdleTimerDisabled = true   // a sleeping phone would black the sensor out, as Desktop mode does
    }

    func stop() {
        guard running else { return }
        camera.pause()
        running = false
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Called once a second: the send rate, and the five-second rule (no answer from the PC for five seconds stops the camera).
    func tick() {
        let cut = Date.now.addingTimeInterval(-1)
        sendTimes.removeAll { $0 < cut }
        perSecond = sendTimes.count
        if running, let since = failingSince, Date.now.timeIntervalSince(since) > 5 {
            problem = "The PC has not answered for 5 seconds, so the camera is off. Check the PC is awake and Tailscale is on, then tap Start again."
            stop()
        }
    }

    private func fail(_ msg: String) {
        problem = msg
        stop()
    }

    private func receive(_ hands: [PhoneHand], asp: Double, model: AppModel) {
        guard running else { return }
        seen = hands.count
        dists = hands.map(\.dist)
        guard !sending else { return }
        guard let http = model.http, let key = model.config?.key("call"), !key.isEmpty, model.config?.origins["call"] != nil else {
            fail("This phone has no PL Call address or key, so the camera is off. Add them in Settings, Keys, then tap Start again.")   // nothing can be sent, so the camera does not stay on
            return
        }
        guard let body = try? JSONEncoder().encode(PhoneHandsRecord(hands: hands, asp: asp, fps: min(perSecond, 60))) else { return }
        sending = true
        Task {
            defer { sending = false }
            do {
                let code = try await http.status(RequestPlan(origin: "call", method: "POST", path: "hands",
                                                             headers: ["content-type": "application/json", "X-Call-Key": key], body: body),
                                                 timeout: 2)
                if (200..<300).contains(code) {
                    problem = nil; failingSince = nil; sendTimes.append(.now)
                } else {
                    note(code == 401 ? "The PC refused the call key. Check the key under Settings, Keys, then tap Start again."
                                     : "The PC answered with an error (\(code)). Check the PC's call server is running, then tap Start again.")
                }
            } catch {
                note("The PC did not answer. Check it is awake and Tailscale is on, then tap Start again.")
            }
        }
    }

    private func note(_ msg: String) {
        problem = msg
        failingSince = failingSince ?? .now
    }
}

/// The Hands sensor page under Psyclaupse: the camera mark, a start and stop, and what the sensor is reading and sending.
struct PsyHandsPage: View {
    let model: AppModel
    @State private var sensor = PhoneHands()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Stand this phone upright with its back to you, plugged in. On the PC, open hands mode, then Settings, and set Hand camera to Phone. The back camera reads both hands and sends only their positions to your PC, which uses them in place of the webcam.")
                    .font(Font.pl(.footnote)).foregroundStyle(.secondary)
                if PhoneHands.canRead {
                    cameraMark
                    Button { sensor.running ? sensor.stop() : sensor.start(model: model) } label: {
                        Text(sensor.running ? "Stop the camera" : "Start the camera").frame(maxWidth: .infinity, minHeight: PLMetric.touch)
                    }
                    .buttonStyle(.bordered).tint(PLOS.reactor)
                } else {
                    Text("This iPhone has no LiDAR scanner, so it cannot measure distance. The hand sensor needs an iPhone Pro with LiDAR. Nothing here will start on this phone.")
                        .font(Font.pl(.footnote)).foregroundStyle(PLOS.warn)
                }
                readout
            }
            .padding(16)
        }
        .navigationTitle("Hands sensor").navigationBarTitleDisplayMode(.inline)
        .task { while !Task.isCancelled { sensor.tick(); try? await Task.sleep(for: .seconds(1)) } }
        .onChange(of: phase) { _, now in if now != .active { sensor.stop() } }   // locked or in the background: the camera stops
        .onDisappear { sensor.stop() }
    }

    private var cameraMark: some View {
        HStack(spacing: 8) {
            Circle().fill(sensor.running ? PLOS.danger : Color.secondary).frame(width: 10, height: 10)
            Text(sensor.running ? "CAMERA ON. The picture stays on this iPhone." : "Camera off.")
                .font(Font.pl(.footnote, design: .monospaced))
        }
        .accessibilityElement(children: .combine)
    }

    private var readout: some View {
        VStack(alignment: .leading, spacing: 8) {
            HUDLabel("READING")
            row("Hands seen", "\(sensor.seen) of 2")
            ForEach(Array(sensor.dists.enumerated()), id: \.offset) { i, d in
                row("Hand \(i + 1) distance", d.map { String(format: "%.2f m", $0) } ?? "not measured yet")
            }
            row("Sends a second", "\(sensor.perSecond)")
            row("Last problem", sensor.problem ?? "None")
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(Font.pl(.footnote))
    }
}
