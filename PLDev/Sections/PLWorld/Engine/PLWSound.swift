import AVFoundation

/// v2's own sound, rendered from its synth (S338): a bed per place, footsteps, the chimes. Silent switch respected; a missing file is silence.
@MainActor final class PLWSound {
    private var bed: AVAudioPlayer?, bedName = "", shots: [String: AVAudioPlayer] = [:], stride: Float = 0

    private static func player(_ name: String) -> AVAudioPlayer? {
        for (ext, sub) in [("m4a", nil), ("wav", nil), ("m4a", "PLWorld/Sound"), ("wav", "PLWorld/Sound")] as [(String, String?)] {
            if let u = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: sub) { return try? AVAudioPlayer(contentsOf: u) }
        }
        return nil
    }

    func enter(_ a: PLWArea) {
        let name: String
        switch a {
        case .hub, .p1, .p2, .p10: name = "plw-bed-house"
        case .p8, .p11: name = "plw-bed-stream"
        default: name = "plw-bed-forest"
        }
        guard PLWTuning.shared.sound else { stop(); return }
        guard name != bedName else { bed?.play(); return }
        stop(); PLAudio.ambient()
        bedName = name; bed = Self.player(name)
        bed?.numberOfLoops = -1; bed?.volume = 0; bed?.play(); bed?.setVolume(0.6, fadeDuration: 2)
    }

    func stop() {
        if let old = bed { old.setVolume(0, fadeDuration: 0.6); Task { try? await Task.sleep(for: .seconds(0.7)); old.stop() } }
        bed = nil; bedName = ""
    }
    func hush(_ on: Bool) { bed?.setVolume(on ? 0.12 : 0.6, fadeDuration: 0.3) }

    func play(_ name: String, volume: Float = 1) {
        guard PLWTuning.shared.sound else { return }
        if shots[name] == nil { shots[name] = Self.player(name) }
        guard let p = shots[name] else { return }
        p.volume = volume; p.currentTime = 0; p.play()
    }

    /// A bell note made here, no file: a struck tone with two overtones that dies away. 0 is the low miss, 1 to 7 climb a five-note scale, so any order sounds right.
    func note(_ n: Int, volume: Float = 0.7) {
        guard PLWTuning.shared.sound else { return }
        let k = max(0, min(7, n)), name = "plw-note-\(k)"
        if shots[name] == nil { shots[name] = try? AVAudioPlayer(data: Self.bell(k)) }
        guard let p = shots[name] else { return }
        p.volume = volume; p.currentTime = 0; p.play()
    }

    private static func bell(_ k: Int) -> Data {
        let hz = [196.0, 523.25, 587.33, 659.25, 783.99, 880, 1046.5, 1174.66][k], rate = 22_050, count = rate * 6 / 5
        var pcm = [Int16](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / Double(rate), w = 2 * Double.pi * hz * t, rise = min(1, t * 400)
            let v = sin(w) * exp(-3.2 * t) + 0.4 * sin(w * 2.76) * exp(-6 * t) + 0.2 * sin(w * 5.4) * exp(-11 * t)
            pcm[i] = Int16(max(-1, min(1, v * 0.5 * rise)) * 32_000)
        }
        func le<T: FixedWidthInteger>(_ x: T) -> Data { withUnsafeBytes(of: x.littleEndian) { Data($0) } }
        var d = Data("RIFF".utf8) + le(UInt32(36 + count * 2)) + Data("WAVEfmt ".utf8)
        d += le(UInt32(16)) + le(UInt16(1)) + le(UInt16(1)) + le(UInt32(rate))
        d += le(UInt32(rate * 2)) + le(UInt16(2)) + le(UInt16(16)) + Data("data".utf8) + le(UInt32(count * 2))
        for s in pcm { d += le(s) }
        return d
    }

    /// One footfall every 1.5 m of ground covered.
    func walk(_ speed: Float, grounded: Bool, area: PLWArea, dt: Float) {
        guard grounded, speed > 0.6 else { stride = 1; return }
        stride += speed * dt
        guard stride > 1.5 else { return }
        stride = 0
        let soft: Set<PLWArea> = [.hub, .p4, .p6, .p7]
        play(area == .p11 ? "plw-step-wood" : soft.contains(area) ? "plw-step-leaf" : "plw-step-brick", volume: 0.45)
    }
}
