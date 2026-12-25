import SwiftUI
import GameController
import simd

/// Everything the player does, in one place: the touch layout (left floating stick, right drag to look, short tap to jump, JUMP and ACT buttons)
/// and a real pad when one is connected. The runtime calls `sample()` once a frame; edges (a press) are returned once and cleared.
@MainActor final class PLWInput {
    struct Sample {
        var move: SIMD2<Float> = .zero         // x right, y forward, each -1...1
        var lookYaw: Float = 0, lookPitch: Float = 0   // radians since the last frame (positive yaw turns the view left, positive pitch looks up)
        var jumpPressed = false, jumpHeld = false
        var actPressed = false, actHeld = false
        var throwPressed = false
    }

    var move: SIMD2<Float> = .zero
    private var lookYaw: Float = 0, lookPitch: Float = 0
    private var jumpDown = false, jumpEdge = false, actDown = false, actEdge = false
    private var padJump = false, padAct = false, padThrow = false, throwDown = false, throwEdge = false

    func look(dx: CGFloat, dy: CGFloat) { let k = 0.0035 * PLWTuning.shared.look; lookYaw -= Float(dx) * k; lookPitch -= Float(dy) * k }
    func jump(_ on: Bool) { if on && !jumpDown { jumpEdge = true }; jumpDown = on }
    func tapJump() { jumpEdge = true }
    func reset() { move = .zero; jumpDown = false; jumpEdge = false; actDown = false; actEdge = false; throwDown = false; throwEdge = false; lookYaw = 0; lookPitch = 0 }
    func throwIt(_ on: Bool) { if on && !throwDown { throwEdge = true }; throwDown = on }
    func act(_ on: Bool) { if on && !actDown { actEdge = true }; actDown = on }

    func sample() -> Sample {
        var s = Sample(move: move, lookYaw: lookYaw, lookPitch: lookPitch, jumpPressed: jumpEdge, jumpHeld: jumpDown, actPressed: actEdge, actHeld: actDown, throwPressed: throwEdge)
        lookYaw = 0; lookPitch = 0; jumpEdge = false; actEdge = false; throwEdge = false
        if let pad = GCController.controllers().compactMap(\.extendedGamepad).first {
            let l = SIMD2<Float>(pad.leftThumbstick.xAxis.value, pad.leftThumbstick.yAxis.value)
            if simd_length(l) > 0.12 { s.move = l }
            let k = PLWTuning.shared.look; s.lookYaw -= pad.rightThumbstick.xAxis.value * 0.045 * k; s.lookPitch += pad.rightThumbstick.yAxis.value * 0.03 * k
            let j = pad.buttonA.isPressed, a = pad.buttonX.isPressed || pad.buttonB.isPressed
            if j && !padJump { s.jumpPressed = true }; if a && !padAct { s.actPressed = true }
            let th = pad.rightTrigger.isPressed || pad.buttonY.isPressed
            if th && !padThrow { s.throwPressed = true }
            padJump = j; padAct = a; padThrow = th
            s.jumpHeld = s.jumpHeld || j; s.actHeld = s.actHeld || a
        }
        return s
    }
}

/// The touch layer. The left thumb walks with a stick that appears where it lands, the right thumb looks (a short tap there jumps), and the two
/// buttons are smaller and spaced apart (his note: "the controls are cramped").
struct PLWControls: View {
    let input: PLWInput
    var canThrow = false          // the THROW button is there only while the dream is his to throw
    @State private var stickBase: CGPoint?
    @State private var knob: CGSize = .zero
    @State private var lookLast: CGSize = .zero
    @State private var lookStart: Date?
    private let reach: CGFloat = 50

    var body: some View {
        GeometryReader { g in
            ZStack {
                HStack(spacing: 0) {
                    Color.clear.frame(width: g.size.width * 0.45).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("plwpad"))
                            .onChanged { v in
                                if stickBase == nil { stickBase = v.startLocation }
                                let dx = v.location.x - v.startLocation.x, dy = v.location.y - v.startLocation.y
                                let mag = max(1, hypot(dx, dy)), k = min(mag, reach) / mag
                                knob = CGSize(width: dx * k, height: dy * k)
                                input.move = SIMD2(Float(knob.width / reach), Float(-knob.height / reach))
                            }
                            .onEnded { _ in stickBase = nil; knob = .zero; input.move = .zero })
                        .accessibilityLabel("Walk").accessibilityHint("Drag with the left thumb")
                    Color.clear.contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                if lookStart == nil { lookStart = Date() }
                                input.look(dx: v.translation.width - lookLast.width, dy: v.translation.height - lookLast.height)
                                lookLast = v.translation
                            }
                            .onEnded { v in
                                if hypot(v.translation.width, v.translation.height) < 10, let t = lookStart, Date().timeIntervalSince(t) < 0.28 { input.tapJump() }
                                lookLast = .zero; lookStart = nil
                            })
                        .accessibilityLabel("Look").accessibilityHint("Drag with the right thumb, tap to jump")
                }
                // the two rings rest on the glass in house gold so the thumbs know where to land; the walk ring follows the thumb once it touches
                ring(size: 90).opacity(stickBase == nil ? 0.26 : 0)
                    .position(x: g.size.width * 0.14, y: g.size.height * 0.68).allowsHitTesting(false)
                ring(size: 90).opacity(0.2)
                    .position(x: g.size.width * 0.62, y: g.size.height * 0.68).allowsHitTesting(false)
                if let stickBase {
                    ring(size: 116).shadow(color: Color(red: 0.84, green: 0.70, blue: 0.30).opacity(0.9), radius: 10).overlay { Circle().fill(.white.opacity(0.85)).frame(width: 46, height: 46).offset(knob) }   // lit while the thumb is on it, as the reference's ring is
                        .position(stickBase).allowsHitTesting(false)
                }
                ZStack(alignment: .bottomTrailing) {
                    Color.clear
                    button("JUMP", size: 66) { input.jump($0) }.padding(.trailing, 26).padding(.bottom, 34)
                    button("ACT", size: 58) { input.act($0) }.padding(.trailing, 26 + 66 + 20).padding(.bottom, 34 + 34)
                    if canThrow { button("THROW", size: 62) { input.throwIt($0) }.padding(.trailing, 28).padding(.bottom, 34 + 66 + 20).transition(.opacity) }
                }
            }
            .coordinateSpace(name: "plwpad")
        }
    }

    private func ring(size: CGFloat) -> some View {
        Circle().fill(.black.opacity(0.18)).overlay(Circle().strokeBorder(Color(red: 0.84, green: 0.70, blue: 0.30), lineWidth: 1.5)).frame(width: size, height: size)
    }

    private func button(_ label: String, size: CGFloat, _ set: @escaping (Bool) -> Void) -> some View {
        PLWHoldButton(label: label, size: size, set: set)
    }
}

private struct PLWHoldButton: View {
    let label: String, size: CGFloat, set: (Bool) -> Void
    @State private var down = false
    var body: some View {
        // his own glyph in house gold above the word (S366, the Louis the Game study: controls wear the brand): JUMP is Glyph Guy, ACT is Love Yourself
        VStack(spacing: 1) {
            PLIcon.symbol(label == "JUMP" ? "glyph-guy" : label == "THROW" ? "smiley" : "love-yourself").renderingMode(.template).resizable().scaledToFit().frame(height: size * 0.36)
                .foregroundStyle(Color(red: 0.84, green: 0.70, blue: 0.30))
            Text(label).font(.system(size: 11, weight: .bold)).tracking(0.8).foregroundStyle(.white)
        }
            .frame(width: size, height: size)
            // white on 58% black reads at 4.5:1 or better over any ground, the cream road included; the press glows past the thumb
            .background(Circle().fill(.black.opacity(down ? 0.8 : 0.58))).overlay(Circle().strokeBorder(.white.opacity(down ? 1 : 0.85), lineWidth: down ? 3 : 1.5))
            .shadow(color: down ? .white.opacity(0.9) : .clear, radius: 12)
            .sensoryFeedback(trigger: down) { _, on in on ? PLHaptic.select : nil }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !down { down = true; set(true) } }.onEnded { _ in down = false; set(false) })
            .accessibilityLabel(label == "JUMP" ? "Jump" : label == "THROW" ? "Throw the dream" : "Act").accessibilityAddTraits(.isButton)
    }
}
