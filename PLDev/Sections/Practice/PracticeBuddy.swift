import SwiftUI

// Buddy in lessons (S348·9a3e). His drawn faces (his McCann pack: grin, clench; bundled with his yes 11-15), played by THE rig: the
// Blender FaceRig built this session (vault Generation Techniques/Blender/Buddy Face Rig, source pl-r1-buddy/tools/rig), exported to
// rig-default.json (bundled as buddy-rig.json: 43 numbers, 82 moves), the same file the R1 plays. This is the R1's RigTrack + ArtRig
// + ArtFace, ported: each frame starts at zero, adds breathing and the current move as differences from rest, and moves and scales his
// pieces from those numbers; nothing is redrawn. His ruling 11-15: "The phone plays the same 64 moves" (the export now holds 82).
// When Buddy reacts is Gemini's table (vault Plans/RESEARCH - BUDDY IN LESSONS (GEMINI, S348).md). The grin's mouth is his rubber band
// (crowned 11-15): his six drawn stages, closed to open, with HyperFrames in-betweens, 51 frames (buddy-grin-open-00..50, his drawings at
// 0/10/20/30/40/50; source vault Generation Techniques/Blender/Buddy Face Rig/mouth-hyperframes). The rig's mouth_open picks the frame.

/// The rig file: rest values and moves, sampled by elapsed time (RigTrack.java).
final class BuddyRig: @unchecked Sendable {
    struct Move { let ms: Double; let loop: Bool; let v: [String: [Double]] }
    let fps: Double
    let rest: [String: Double]
    let moves: [String: Move]

    static let shared: BuddyRig? = {
        guard let u = Bundle.main.url(forResource: "buddy-rig", withExtension: "json"), let d = try? Data(contentsOf: u),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let fps = (o["fps"] as? NSNumber)?.doubleValue, let rest = o["rest"] as? [String: NSNumber], let mv = o["moves"] as? [String: [String: Any]] else { return nil }
        var moves: [String: Move] = [:]
        for (name, m) in mv {
            let vv = (m["v"] as? [String: [NSNumber]] ?? [:]).mapValues { $0.map(\.doubleValue) }
            moves[name] = Move(ms: (m["ms"] as? NSNumber)?.doubleValue ?? 1000, loop: (m["loop"] as? Bool) ?? false, v: vv)
        }
        return BuddyRig(fps: fps, rest: rest.mapValues(\.doubleValue), moves: moves)
    }()

    init(fps: Double, rest: [String: Double], moves: [String: Move]) { self.fps = fps; self.rest = rest; self.moves = moves }

    /// Adds (value - rest) of every number the move animates at `ms` into `out`; false once a one-shot move has ended.
    @discardableResult func add(_ move: String, ms: Double, into out: inout [String: Double]) -> Bool {
        guard let m = moves[move], ms >= 0 else { return false }
        var t = ms
        if t >= m.ms { guard m.loop else { return false }; t = t.truncatingRemainder(dividingBy: m.ms) }
        let f = t * fps / 1000
        for (k, a) in m.v where !a.isEmpty {
            // his note 11-15 "eye movements are too slow": his eyes and pupils run 1.7x the move's clock (holding their last value)
            let fe = (k.hasPrefix("eye") || k.hasPrefix("pupil")) ? min(f * 1.7, Double(a.count - 1)) : f
            let i = min(Int(fe), a.count - 1), j = min(i + 1, a.count - 1)
            let v = a[i] + (a[j] - a[i]) * (fe - Double(i))
            out[k, default: 0] += v - (rest[k] ?? 0)
        }
        return true
    }
}

/// What Buddy is doing: which face, and the move he is playing (nil = breathing only).
@MainActor @Observable final class BuddyModel {
    enum Moment { case open, reading, right, wrong, streak, finish, gold, returned, pack }
    var move: String?
    var moveAt = Date()
    let born = Date()
    /// Where his finger last touched (global points) and when: Buddy's pupils follow it in lessons (his ask 11-15, "as you're doing
    /// them he's watching your moves"), then ease back to the rig's own look about 2 s after the last touch.
    @ObservationIgnored var lookAt: CGPoint?
    @ObservationIgnored var lookAtTime = Date.distantPast
    func look(_ p: CGPoint) { lookAt = p; lookAtTime = .now }
    private var lastReaction = Date.distantPast

    /// Gemini's table, played as rig moves: one reaction per event, a 3 s rest for the small ones.
    func react(_ m: Moment) {
        // the clench face is gone (his ruling 11-15, crossed out, "Everywhere"): every moment is a move on his grin
        let mv: String = {
            switch m {
            case .open: return "happy"
            case .reading: return "thinking"
            case .right: return "nod_yes"
            case .wrong: return "hmm"
            case .streak: return "laugh"
            case .finish: return "proud"
            case .gold: return "starstruck"
            case .returned: return "wake_stretch"
            case .pack: return "surprised"
            }
        }()
        let big: Bool = { switch m { case .finish, .gold, .pack, .returned, .streak: return true; default: return false } }()
        guard big || Date().timeIntervalSince(lastReaction) > 3 else { return }
        lastReaction = .now
        move = mv; moveAt = .now
        if m == .wrong { frownAt = .now }
        // his emotions, rendered in Blender from one recipe each (his ruling 11-15, procedural toon), each played once (about 2 s),
        // then his rest face returns
        let s: String? = {
            switch m {
            case .open: return "happy"
            case .reading: return "thinking"
            case .right: return "proudGrin"
            case .wrong: return "sadFrown"
            case .streak: return "bigLaugh"
            case .finish: return "satisfied"
            case .gold: return "starstruck"
            case .returned: return "waking"
            case .pack: return "surprised"
            }
        }()
        if let s { playState(s) }
    }
    /// A face plays; if another is still showing and a blend from it to this one was rendered, the blend plays instead (his ask 11-15:
    /// "two shape keys that look totally different ... blend from one face to another naturally").
    func playState(_ s: String) {
        if let cur = state, cur != s, Date().timeIntervalSince(stateAt) < 2.0,
           let base = cur.components(separatedBy: "-to-").last, BuddyFaceArt.grin?.timing["\(base)-to-\(s)"] != nil {
            state = "\(base)-to-\(s)"
        } else { state = s }
        stateAt = .now
    }

    /// The frown (his ruling 11-15): on a wrong answer his mouth closes and turns upside down, holds, and turns back.
    /// 0 = his smile, 1 = fully flipped; a quarter second each way, held two seconds.
    @ObservationIgnored var frownAt = Date.distantPast
    @ObservationIgnored var state: String?
    @ObservationIgnored var stateAt = Date.distantPast
    /// The state playing now and its frame, from the GIF's own frame timings (ms); nil once it has played through.
    func stateFrame(_ now: Date, timing: [String: [Int]]) -> (String, Int)? {
        guard let s = state, let ms = timing[s] else { return nil }
        var t = Int(now.timeIntervalSince(stateAt) * 1000)
        guard t >= 0 else { return nil }
        for (i, d) in ms.enumerated() { if t < d { return (s, i) }; t -= d }
        return nil
    }
    func frown(_ now: Date) -> Double {
        let t = now.timeIntervalSince(frownAt)
        guard t >= 0, t < 2.6 else { return 0 }
        let up = min(1, t / 0.25), down = min(1, max(0, (2.6 - t) / 0.35))
        let x = min(up, down)
        return x * x * (3 - 2 * x)
    }

    // Silent lip sync (his ask 11-25: "make Buddy lip sync without a audio"): a line's letters become a mouth track, one slot
    // per 110 ms (his note 11-26: 70 ms was too quick), played through his own mouth drawings.
    static let slot = 0.11
    private var saidAt = Date.distantPast
    @ObservationIgnored private var track: [Double] = []

    nonisolated static func mouthTrack(_ text: String) -> [Double] {
        text.lowercased().flatMap { c -> [Double] in
            switch c {
            case "a": [0.9]
            case "o": [0.8]
            case "e": [0.65]
            case "u": [0.5]
            case "i", "y": [0.45]
            case "m", "b", "p": [0]          // lips together
            case "f", "v": [0.12]
            case "w", "q": [0.35]
            case " ": [0.15]
            case ".", ",", "!", "?", ";", ":": [0, 0, 0, 0]   // a breath
            default: c.isLetter ? [0.28] : c.isNumber ? [0.55, 0.2] : []
            }
        }
    }

    /// Moves his mouth through `text` with no sound. A face queued just before waits until he has finished.
    func say(_ text: String) {
        assert(Self.mouthTrack("Ma.") == [0, 0.9, 0, 0, 0, 0], "mouth track")
        track = Self.mouthTrack(text)
        saidAt = .now
        if state != nil { stateAt = saidAt.addingTimeInterval(Double(track.count) * Self.slot) }
    }

    /// The mouth's opening at `now` while a line is being said; nil once it is over.
    func speaking(_ now: Date) -> Double? {
        let i = Int(max(0, now.timeIntervalSince(saidAt)) / Self.slot)
        return i < track.count ? track[i] : nil
    }

    @ObservationIgnored private var deck: [String] = []

    /// A tap on Buddy in the title bar plays his next move: every rig move once, in a shuffled order, then a fresh shuffle
    /// (the house's "random = shuffled deck"). His ask 11-15: Buddy lives top-right so he can be seen tested.
    func playNext() {
        // the deck holds every rig move and every one of ChatGPT's states ("st:" + name)
        if deck.isEmpty {
            deck = ((BuddyRig.shared?.moves.keys.filter { $0 != "breathing" } ?? [])
                + (BuddyFaceArt.stateNames.map { "st:" + $0 })).shuffled()
        }
        guard let mv = deck.popLast() else { return }
        if mv.hasPrefix("st:") { playState(String(mv.dropFirst(3))) } else { move = mv; moveAt = .now }
    }

    /// The rig's numbers now: breathing plus the current move. When a one-shot move ends Buddy returns to the grin at rest.
    func numbers(_ now: Date) -> [String: Double] {
        var out: [String: Double] = [:]
        guard let rig = BuddyRig.shared else { return out }
        rig.add("breathing", ms: now.timeIntervalSince(born) * 1000, into: &out)
        if let mv = move, !rig.add(mv, ms: now.timeIntervalSince(moveAt) * 1000, into: &out) {
            Task { @MainActor in if self.move == mv { self.move = nil } }
        }
        return out
    }

    @ObservationIgnored private var mouthLevel = 0.0
    @ObservationIgnored private var mouthAt = Date.distantPast

    /// Which of his 51 mouth frames shows (0 = his closed drawing, 50 = his full grin). At rest, thinking and asleep the rig's mouth_open
    /// drives it (talking opens and closes through his stages); any other move is the full grin. The level travels at most one section
    /// (10 frames) per third of a second, so a change of move opens or closes through his drawings instead of jumping.
    func mouthFrame(_ n: [String: Double], now: Date) -> Int {
        if frown(now) > 0 { mouthLevel = 0; mouthAt = now; return 0 }   // a frown is his closed mouth, turned over
        let open = min(1, max(0, (BuddyRig.shared?.rest["mouth_open"] ?? 0) + (n["mouth_open"] ?? 0)))
        let target: Double = {
            switch move {
            case nil, "thinking", "hmm", "sleepy", "fall_asleep", "tired", "talking": return open
            default: return max(open, 1)
            }
        }()
        let step = min(0.1, max(0, now.timeIntervalSince(mouthAt))) * 0.6   // 0.2 of the range (10 of his frames) per 1/3 s
        mouthAt = now
        // lip sync (his ruling 11-15): while one of his recorded lines plays, the mouth follows the loudness of his own voice
        if let v = PracticeClips.shared.voiceLevel { mouthLevel = v; return Int((v * 50).rounded()) }
        if let v = speaking(now) { mouthLevel += (v - mouthLevel) * 0.55; return Int((mouthLevel * 50).rounded()) }
        mouthLevel = move == "talking" ? target : mouthLevel + max(-step, min(step, target - mouthLevel))   // speech follows the rig frame by frame
        return Int((mouthLevel * 50).rounded())
    }
}

struct BuddyFaceArt {
    struct Box: Decodable { let x: CGFloat; let y: CGFloat; let w: CGFloat; let h: CGFloat }
    struct Layout: Decodable { let w: CGFloat; let h: CGFloat; let parts: [String: Box] }
    let layout: Layout
    let pieces: [String: BuddyGlass]
    let mouthFrames: [BuddyGlass]   // the glass face's mouth, rest to its full grin (ChatGPT's art only, his ruling 11-15)
    let states: [String: [String]]  // every toon face and blend, whole faces, one file path per frame (his rulings 11-15)
    let timing: [String: [Int]]     // each state's frame times in ms, as its GIF has them
    static let stateNames = ["happy", "thinking", "proudGrin", "sadFrown", "bigLaugh", "satisfied", "starstruck", "surprised", "waking",
                             "sleepy", "wink", "blink", "looking",
                             // the R1's 21 moods (his ask 11-15), the joker excepted: it stays his own drawn face
                             "angry", "calm", "cheshire", "confused", "curious", "dizzy", "excited", "love", "shy", "squint", "tongue",
                             "talk", "yawn"]
    let lessonMouth: [BuddyGlass]   // was ChatGPT's glossy 3D mouth in lessons; retired 11-15 (his "these will replace the two faces in the practice"): the files are gone, so this stays empty and lessons wear the toon faces

    @MainActor static let grin = load()

    /// His grin pieces as written by `.claude/scripts/pl-buddy-glass.py --masks` (his originals kept in the vault rig folder).
    static func load() -> BuddyFaceArt? {
        guard let url = Bundle.main.url(forResource: "buddy-grin-face", withExtension: "json"),
              let data = try? Data(contentsOf: url), let layout = try? JSONDecoder().decode(Layout.self, from: data) else { return nil }
        let tints = (Bundle.main.url(forResource: "buddy-glass", withExtension: "json").flatMap { try? Data(contentsOf: $0) })
            .flatMap { try? JSONDecoder().decode([String: [Double]].self, from: $0) } ?? [:]
        func glass(_ name: String) -> BuddyGlass? {
            func img(_ s: String) -> UIImage? { Bundle.main.url(forResource: "\(name)-\(s)", withExtension: "png").flatMap { UIImage(contentsOfFile: $0.path) } }
            guard let lines = img("lines") else { return nil }
            let c = tints[name].flatMap { $0.count == 3 ? Color(red: $0[0], green: $0[1], blue: $0[2]) : nil }
            return BuddyGlass(lines: lines, clear: img("clear"), tint: c == nil ? nil : img("tint"), colour: c)
        }
        var pieces: [String: BuddyGlass] = [:]
        for p in layout.parts.keys { if let g = glass("buddy-grin-\(p)") { pieces[p] = g } }
        var frames: [BuddyGlass] = []   // as many as he drew, read until the next is missing
        while let f = glass(String(format: "buddy-grin-open-%02d", frames.count)) { frames.append(f) }
        let timing = (Bundle.main.url(forResource: "buddy-states", withExtension: "json").flatMap { try? Data(contentsOf: $0) })
            .flatMap { try? JSONDecoder().decode([String: [Int]].self, from: $0) } ?? [:]
        // file paths only: 4,000+ frames (26 faces and 156 blends) are decoded one at a time when drawn, never all at launch
        var states: [String: [String]] = [:]
        for (s, ms) in timing {
            let fs = (0..<ms.count).compactMap { i in let n = String(format: "buddy-st-\(s)-%02d", i); return Bundle.main.url(forResource: n, withExtension: "png")?.path ?? BuddyBlends.path(n) }
            if fs.count == ms.count { states[s] = fs }
        }
        // whole pictures, drawn as they are (no glass split): ChatGPT's sets carry tongues, tears and sparkles in their own colours
        func plain(_ base: String) -> [BuddyGlass] {
            let s = (0...15).compactMap { i in Bundle.main.url(forResource: String(format: "\(base)-%02d", i), withExtension: "png")
                .flatMap { UIImage(contentsOfFile: $0.path) }.map { BuddyGlass(lines: $0, clear: nil, tint: nil, colour: nil) } }
            return s.count == 16 ? s : []
        }
        Task.detached(priority: .utility) { await BuddyBlends.fetchIfNeeded() }
        return pieces["mouth"] == nil ? nil : BuddyFaceArt(layout: layout, pieces: pieces, mouthFrames: frames.count > 1 ? frames : [],
                                                          states: states, timing: timing.filter { states[$0.key] != nil }, lessonMouth: plain("buddy-gl3d"))
    }
}

/// His 156 blends between faces (3,356 frames, 25 MB) are not inside the app (11-29: smaller updates). One pack downloads once,
/// is split into its frames on the phone, and the blends play from the next launch. Until then a face changes with a plain cut.
enum BuddyBlends {
    static var dir: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Buddy", isDirectory: true) }
    private static var done: URL { dir.appendingPathComponent("blends-1.done") }

    static func path(_ name: String) -> String? {
        let p = dir.appendingPathComponent(name + ".png").path
        return FileManager.default.fileExists(atPath: p) ? p : nil
    }

    /// Pack layout (scripts: the vault's S358 record): the index length in digits, a newline, a JSON index of name to [offset, length], then the frames.
    static func fetchIfNeeded() async {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: done.path), let src = URL(string: "https://assets.psychedluxuries.com/pldev/models/buddy-blends-1.pack"),
              let (tmp, resp) = try? await URLSession.shared.download(from: src), (resp as? HTTPURLResponse)?.statusCode == 200,
              let data = try? Data(contentsOf: tmp, options: .mappedIfSafe),
              let nl = data.firstIndex(of: 10), let n = Int(String(decoding: data[data.startIndex..<nl], as: UTF8.self)), n > 0 else { return }
        let head = data.index(after: nl), body = head + n
        guard body <= data.endIndex, let index = try? JSONDecoder().decode([String: [Int]].self, from: data.subdata(in: head..<body)) else { return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, r) in index {
            guard r.count == 2, r[0] >= 0, r[1] > 0, name.hasPrefix("buddy-st-"), name.hasSuffix(".png"), !name.contains("/"), !name.contains(".."),
                  body + r[0] + r[1] <= data.endIndex else { return }   // a bad index: stop, leave no done mark, try again next launch
            guard (try? data.subdata(in: (body + r[0])..<(body + r[0] + r[1])).write(to: dir.appendingPathComponent(name))) != nil else { return }
        }
        try? Data().write(to: done)
    }
}

/// One piece of his, ready for Apple's glass: his lines, the areas that are clear glass, and the areas that are tinted glass.
struct BuddyGlass {
    let lines: UIImage
    let clear: UIImage?
    let tint: UIImage?
    let colour: Color?
}

/// His face, moved by the rig's numbers (ArtRig.eye + ArtFace's mouth and pupils), in the box it is given.
struct BuddyView: View {
    let model: BuddyModel
    var pinned = false                  // on his rope: no whole-face drift, so the face never leaves the rope's tip (his note 11-15)
    var lesson = false                  // in a lesson he wears ChatGPT's glossy 3D mouth (his ruling 11-15)
    @State private var centre = CGPoint.zero   // his centre on screen (global), so his eyes know where the finger is
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion && model.move == nil && model.speaking(.now) == nil && Date().timeIntervalSince(model.stateAt) > 3)) { tl in   // a face playing always animates   // a move asked for always plays; Reduce Motion only stills the idle breathing
            GeometryReader { geo in
                if let art = BuddyFaceArt.grin {
                    let n0 = watching(reduceMotion && model.move == nil ? [:] : model.numbers(tl.date), now: tl.date)
                    // on the rope his features never wander off its end (his note 11-15, "his face floats ... detach from the curve"):
                    // only the pupils keep their own look; every other piece holds its place
                    let n = pinned ? n0.filter { !(($0.key.hasSuffix("_x") || $0.key.hasSuffix("_y") || $0.key.hasSuffix("_rot")) && !$0.key.hasPrefix("pupil")) } : n0
                    face(art, size: geo.size, n: n, now: tl.date)
                }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { centre = CGPoint(x: $0.midX, y: $0.midY) }
        .accessibilityLabel("Buddy" + (model.move.map { ", \($0.replacingOccurrences(of: "_", with: " "))" } ?? ""))
    }

    private static func cl(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { max(lo, min(hi, v)) }

    /// While a finger touched within the last 2 s, his pupils point at it (reaching further than a rig move, 0.18 of the eye),
    /// fading back to the rig's own pupils over the following half second.
    private func watching(_ n0: [String: Double], now: Date) -> [String: Double] {
        var n = n0; n["look_reach"] = 0.10
        guard let p = model.lookAt else { return n }
        let age = now.timeIntervalSince(model.lookAtTime)
        guard age < 2.5 else { return n }
        let w = age < 2 ? 1.0 : (2.5 - age) / 0.5
        let dx = Double(p.x - centre.x), dy = Double(p.y - centre.y), d = max(1, (dx * dx + dy * dy).squareRoot())
        let k = min(1, d / 90)   // reaches the eye's edge sooner (his note 11-15, too slow)
        n["pupil_x"] = (n0["pupil_x"] ?? 0) * (1 - w) + dx / d * k * w
        n["pupil_y"] = (n0["pupil_y"] ?? 0) * (1 - w) + dy / d * k * w
        n["look_reach"] = 0.10 + 0.16 * w
        return n
    }

    private func face(_ a: BuddyFaceArt, size: CGSize, n: [String: Double], now: Date) -> some View {
        let r: (String) -> CGFloat = { CGFloat(n[$0] ?? 0) }   // one number type throughout: mixed Double/CGFloat stalls the type checker
        let k = min(size.width / a.layout.w, size.height / a.layout.h) * 0.92
        let ox = (size.width - a.layout.w * k) / 2, oy = (size.height - a.layout.h * k) / 2
        func rect(_ p: String) -> CGRect? {
            guard let b = a.layout.parts[p] else { return nil }
            return CGRect(x: ox + b.x * k, y: oy + b.y * k, width: b.w * k, height: b.h * k)
        }
        let eyeW = (a.layout.parts["eyeL"]?.w ?? 200) * k
        let level = model.mouthFrame(n, now: now)   // 0 closed ... 50 his full grin (read once: it moves the mouth's state)
        let frownNow = model.frown(now)
        // in a lesson: ChatGPT's 3D mouth opens through its frames 0-4, a wrong answer shows its grimace (12);
        // elsewhere a moment flows into its emotion and back (2.4 s); otherwise the glass face's mouth
        let lessonM = lesson && !a.lessonMouth.isEmpty
        let st = lessonM || model.speaking(now) != nil ? nil : model.stateFrame(now, timing: a.timing).flatMap { a.states[$0.0]?[$0.1] }.flatMap { UIImage(contentsOfFile: $0) }   // the one frame showing, read now
        let mf = lessonM ? a.lessonMouth[frownNow > 0 ? 12 : min(4, Int((Double(level) / 50 * 4).rounded()))]
            : (a.mouthFrames.isEmpty ? nil : a.mouthFrames[min(a.mouthFrames.count - 1, Int((Double(level) / 50 * Double(a.mouthFrames.count - 1)).rounded()))])
        // the whole face: a small drift, turn and stretch (the rig's face_* numbers)
        let fx = pinned ? 0 : r("face_x") * size.width * 0.12, fy = pinned ? 0 : r("face_y") * size.width * 0.12, frot = r("face_rot")
        let fsx = Self.cl(1 + r("face_sx"), 0.85, 1.08), fsy = Self.cl(1 + r("face_sy"), 0.85, 1.08)
        return ZStack(alignment: .topLeading) {
          if let st {
            // a state plays as ChatGPT drew it: the whole face, eyes and mouth together, on the same canvas as the rest pieces
            Image(uiImage: st).resizable().frame(width: a.layout.w * k, height: a.layout.h * k).offset(x: ox, y: oy)
          } else {
            ForEach(["L", "R"], id: \.self) { s in
                if let e = rect("eye" + s), let img = a.pieces["eye" + s] {
                    // ArtRig.eye: move by eye widths, the lids squash his eye between them (never a hard crop), a lid's slant leans it
                    let uc = Self.cl(r("eye\(s)_lidU_y"), 0, 0.9), lc = Self.cl(r("eye\(s)_lidL_y"), 0, 0.9), keep = max(0.2, 1 - uc - lc)
                    let lidShift = (uc * e.height + keep * e.height / 2) - e.height / 2
                    let dir: CGFloat = s == "L" ? 1 : -1
                    ZStack(alignment: .topLeading) {
                        BuddyGlassPiece(glass: img).frame(width: e.width, height: e.height)
                        if let p = rect("pupil" + s), let pi = a.pieces["pupil" + s] {
                            BuddyGlassPiece(glass: pi).frame(width: p.width, height: p.height)
                                .scaleEffect(max(0.5, 1 + r("pupil_size")))
                                .offset(x: p.minX - e.minX + e.width * Self.cl(r("pupil_x"), -1, 1) * r("look_reach"),
                                        y: p.minY - e.minY + e.height * Self.cl(r("pupil_y"), -1, 1) * r("look_reach"))
                        }
                    }
                    .frame(width: e.width, height: e.height, alignment: .topLeading)
                    .scaleEffect(x: Self.cl(1 + r("eye\(s)_sx"), 0.6, 1.08), y: Self.cl(1 + r("eye\(s)_sy"), 0.5, 1.08) * keep, anchor: .center)
                    .rotationEffect(.degrees(r("eye\(s)_rot") + Self.cl(r("eye\(s)_lidU_ang"), -35, 35) * dir * 0.4))
                    .offset(x: e.minX + r("eye\(s)_x") * e.width, y: e.minY + r("eye\(s)_y") * e.width + lidShift)
                }
            }
            if let m = rect("mouth"), let img = mf ?? a.pieces["mouth"] {
                // ArtFace's mouth: width stretches it (capped), the curve lifts it, the rig moves it by eye widths. His frames do the
                // opening; each frame is his full 1132x560 canvas with the open grin (988x559) at its top-left, so it is drawn at the
                // mouth box scaled by 1132/988 x 560/559, anchored top-left, and his full grin lands exactly on the old mouth piece.
                let msx = Self.cl(1 + r("mouth_w") * 0.5, 0.88, 1.08)
                let flip = lessonM || a.states["sadFrown"] != nil ? 1 : CGFloat(1 - 2 * frownNow)   // the sad frown is its own face now
                let msy: CGFloat = (mf == nil ? Self.cl(1 + r("mouth_open") * 0.15 + r("mouth_curve") * 0.05, 0.9, 1.08) : Self.cl(1 + r("mouth_curve") * 0.05, 0.9, 1.08)) * flip
                // his frames are drawn the mouth box's width at their own proportions, centred on the box's height (red 354x266,
                // his yellow grin cropped to one shared box for all its frames)
                let ar: CGFloat = img.lines.size.width > 0 ? img.lines.size.height / img.lines.size.width : m.height / m.width
                let fw: CGFloat = m.width
                let fh: CGFloat = mf == nil ? m.height : m.width * ar
                let fy: CGFloat = mf == nil ? 0 : (m.height - fh) / 2
                BuddyGlassPiece(glass: img).frame(width: fw, height: fh, alignment: .topLeading)
                    .scaleEffect(x: msx, y: msy, anchor: .center)   // centre, so the frown turns his mouth over in place
                    .offset(x: m.minX + r("mouth_x") * eyeW, y: m.minY + fy + r("mouth_y") * eyeW - r("mouth_curve") * 6 * k)
            }
          }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .scaleEffect(x: fsx, y: fsy)
        .rotationEffect(.degrees(frot))
        .offset(x: fx, y: fy)
    }
}

/// One of his pieces: his whites as he drew them, his colours in Apple's Liquid Glass tinted his own colour (his rulings 11-15). Was: the clear areas (eye
/// whites, teeth) are clear glass, his colours are glass tinted with his own colour, both in the piece's exact shape (the glass is masked
/// by the layer's alpha); his lines are drawn on top, untouched.
struct BuddyGlassPiece: View {
    let glass: BuddyGlass

    var body: some View {
        ZStack {
            if let c = glass.clear {
                // his whites drawn as he drew them (his ruling 11-15, "Back to his drawing": clear glass let the rope show through his eyes)
                Image(uiImage: c).resizable().aspectRatio(contentMode: .fit)
            }
            if let t = glass.tint, let col = glass.colour {
                Color.clear.glassEffect(.clear.tint(col), in: .rect).mask(Image(uiImage: t).resizable().aspectRatio(contentMode: .fit))
            }
            Image(uiImage: glass.lines).resizable().aspectRatio(contentMode: .fit)
        }
    }
}
