import MetalKit
import SwiftUI

// Psyclaupse's eye on the phone: the PC app's own shader (Eye.metal, made from jarvis-os native/src/eye.wgsl) drawn in a small Metal view.
// One triangle covers the view and the fragment shader does the rest. The view is see-through, so the page shows around the eye and its glow.
// The motion is EyeDriver's (PLDevCore): the PC's rules, stepped once a frame.

/// The eye's program, set up once. `pipeline` is nil when the phone gives no shader library or the program cannot be made; `failure` says why.
@MainActor enum EyeGPU {
    private static let made: (pipeline: MTLRenderPipelineState?, why: String?) = {
        guard let lib = LabGPU.device?.makeDefaultLibrary() else { return (nil, "no shader library") }
        // the shader's colour is already multiplied by its alpha, which is the blend LabGPU sets up
        guard let p = LabGPU.pipeline(lib, "eye_fs", format: .bgra8Unorm, blend: true, key: "eye", vertex: "eye_vs") else {
            return (nil, LabGPU.lastError ?? "the program could not be made")
        }
        return (p, nil)
    }()
    static var pipeline: MTLRenderPipelineState? { made.pipeline }
    /// Why the dots stand in for the eye, or nil when the eye draws.
    static var failure: String? { made.why }
}

/// The eye, filling its square: the shader's own square is 3.2 radii a side.
struct EyeView: UIViewRepresentable {
    let mood: PsyMood
    let voice: Double
    /// Reduce Motion, or not connected: one still frame, drawn again only when something changes.
    let still: Bool
    /// On a light page the lids are black; on the dark page they take the page's own tone.
    let light: Bool
    let fps: Int
    let pipeline: MTLRenderPipelineState

    func makeCoordinator() -> Coord { Coord(pipeline) }

    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: LabGPU.device)
        v.colorPixelFormat = .bgra8Unorm
        v.framebufferOnly = true
        v.autoResizeDrawable = false
        v.isOpaque = false
        v.layer.isOpaque = false
        v.backgroundColor = .clear
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        v.isUserInteractionEnabled = false
        v.delegate = context.coordinator
        return v
    }

    func updateUIView(_ v: MTKView, context: Context) {
        let c = context.coordinator
        c.mood = mood
        c.voice = voice
        c.still = still
        c.light = light
        v.preferredFramesPerSecond = fps
        // a still eye pauses itself after the one frame that shows the change
        v.isPaused = false
    }

    @MainActor final class Coord: NSObject, MTKViewDelegate {
        var mood = PsyMood.idle
        var voice = 0.0
        var still = false
        var light = false
        private let pipeline: MTLRenderPipelineState
        private var eye = EyeDriver()
        private let start = CACurrentMediaTime()

        init(_ p: MTLRenderPipelineState) { pipeline = p }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            let side = min(view.bounds.width, view.bounds.height)
            guard side >= 1 else { return }
            // The dust is sized in pixels, and the frame that was picked had a radius of 230 of them. So the eye is drawn at that radius,
            // or at the screen's own detail when it is smaller than that; the system stretches the picture to the view.
            let detail = min(max(view.traitCollection.displayScale, 1), max(1, 230 / (side / 3.2)))
            let want = CGSize(width: (view.bounds.width * detail).rounded(), height: (view.bounds.height * detail).rounded())
            if view.drawableSize != want { view.drawableSize = want }
            guard let drawable = view.currentDrawable, let pass = view.currentRenderPassDescriptor,
                  let cb = LabGPU.queue?.makeCommandBuffer(), let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
            eye.step(mood, at: CACurrentMediaTime() - start, voice: voice, still: still)
            let w = Float(want.width)
            let h = Float(want.height)
            let floats = eye.floats(centerX: w / 2, centerY: h / 2, radius: min(w, h) / 3.2, plate: light ? 0 : 1)
            enc.setRenderPipelineState(pipeline)
            floats.withUnsafeBytes { bytes in
                if let base = bytes.baseAddress { enc.setFragmentBytes(base, length: bytes.count, index: 0) }
            }
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
            cb.present(drawable)
            cb.commit()
            if still { view.isPaused = true }
        }
    }
}
