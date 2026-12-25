import Foundation
import RealityKit
import simd

// THE FROZEN CONTRACT for PL World (blueprint in LANES-plworld.md). Owned by the integrator (the lane lead). No other lane edits this file:
// if you need a change, write it into your lane file and message the lead. Types here are declarations only; the runtime that drives them is lane A.
// Units: metres, Y up, local -Z forward. Every room is built in its own local frame; the layout (lane B) places it in the world exactly once.

/// The twelve places: the hub, and the eleven pages in book order.
enum PLWArea: Int, Codable, CaseIterable, Sendable {
    case hub = 0, p1, p2, p3, p4, p5, p6, p7, p8, p9, p10, p11
    case forest, city, luxe                 // the free-play regions (12 to 14): no page, no plate
    var page: Int? { (1...11).contains(rawValue) ? rawValue : nil }
}

enum PLWHero: String, Codable, CaseIterable, Sendable { case glyphGuy, glyphGirl }

/// The dream's story state: the save restores it.
enum PLWDream: String, Codable, Sendable { case absent, carried, buried, recovered, embraced }

/// One of the three glyph keys of a page. Slot 0...2. Collected with ACT, never gated by winning a station.
struct PLWKey: Hashable, Codable, Sendable {
    let page: PLWArea
    let slot: UInt8
}

/// His Glyph Field glyphs (the keys; S341).
enum PLWGlyph: String, Codable, Sendable {
    case glyphGuy = "glyph-guy", loveYourself = "love-yourself", money
    case povertyToLuxury = "poverty-to-luxury", smiley, moneyGrin = "money-grin"
}

struct PLWGlyphPlacement: Sendable {
    let key: PLWKey
    let glyph: PLWGlyph
    let position: SIMD3<Float>          // room-local
}

/// An oriented box the integrator turns into a collision trigger volume; the room never builds triggers itself.
struct PLWTrigger: Sendable {
    let id: String                      // stable, "p5.dig"
    let center: SIMD3<Float>
    let yaw: Float
    let halfExtents: SIMD3<Float>
}

enum PLWTriggerPhase: Sendable { case entered, stayed, exited }
struct PLWTriggerEvent: Sendable { let id: String; let phase: PLWTriggerPhase }

/// The page look at this moment: the palette owner computes it (vividness 0.5 at page 1 up to 0.7 at page 10, 1.0 after the Embrace,
/// 1.1 in free play; it scales SATURATION, never multiplies RGB toward black). Rooms read it, they never decide it.
struct PLWLook: Sendable {
    let pageRGB: SIMD3<Float>
    let fogRGB: SIMD3<Float>
    let saturation: Float
    let exposure: Float
}

/// Progress. Written atomically on every commit and on scenePhase change. `schemaVersion` starts at 1.
struct PLWSave: Codable, Sendable {
    var schemaVersion: Int = 1
    var hero: PLWHero = .glyphGuy
    var look: String?                       // PLWHeroLook; optional so older saves still open
    var checkpointArea: PLWArea = .p1
    var checkpointPort: String = "start"
    var dream: PLWDream = .absent
    var reached: Set<PLWArea> = [.p1]
    var completed: Set<PLWArea> = []        // the page's moment is done
    var glyphs: Set<PLWKey> = []
    var marks: Set<String> = []             // his marks and seed lines, optional, never a gate
    var roomFlags: [Int: Set<String>] = [:] // keyed by PLWArea.rawValue
    var unlocks: Set<String> = []           // materials and dream colours earned by finishing pages
    var packs: Int?                         // seed packs in the bag, unopened (S367 card pack spec); optional so older saves still open
    var packKeys: [String]?                 // the server key of each unopened pack, oldest first ("plw-p6-1"); opened at the hub
}

/// Gate policy. His S341 ruling: the open world is the game, nothing is locked but the customisations, so every gate is `.open`.
/// The type stays so a later ruling can tighten one gate without touching rooms.
enum PLWGateRule: Sendable { case open, completed(PLWArea) }
struct PLWGate: Sendable {
    let id: String                      // "p3>p4"
    let from: PLWArea, to: PLWArea
    let fromPort: String, toPort: String
    let rule: PLWGateRule
}

/// What the integrator hands a room each frame. Positions are room-local.
struct PLWFrame: Sendable {
    let dt: Float
    let position: SIMD3<Float>
    let velocity: SIMD3<Float>
    let lookDirection: SIMD3<Float>
    let grounded: Bool
    let jumpPressed: Bool, jumpHeld: Bool
    let actPressed: Bool, actHeld: Bool
    let riding: String?                  // the kind of the thing he is riding now, nil on foot
    let save: PLWSave
}

/// Something the thrown dream can hit (his words 12-25: "throw it to either unlock stuff or get things out of the way like the people blocking him").
struct PLWTarget {
    let id: String                      // stable, "p3.folk4"
    let at: SIMD3<Float>                // room-local, the middle of the thing now
    let radius: Float
}

/// The next thing to do on a page, given by the room itself. While it is not nil the light, the hint and the bot follow it, before the page's own goal.
struct PLWQuest {
    let id: String                      // stable, "p3.bells"; a new id makes a new walk for the light
    let at: SIMD3<Float>                // room-local, on the floor
    let hint: String                    // one short plain line; "Hold ACT" in it means standing still there also counts
    let reach: Float
    var route: [SIMD3<Float>] = []      // the walk to it; empty = the room's own route
}

/// A thing he can stand on and roll. Each one has its own weight: how fast it gets, how slowly it gives that up, how tightly it turns.
struct PLWRide {
    let kind: String                    // "p4.barrel"
    let radius: Float                   // the wheel's radius; he stands on top of it
    let top: Float, accel: Float, brake: Float   // m/s and m/s^2; a small brake keeps rolling
    let turn: Float                     // radians a second; asking for much more at speed tips him off
}

/// What a room may ask for. The integrator validates and applies each, idempotently; a room never mutates the save or another room.
enum PLWCommand {
    case completeMoment(PLWArea)
    case collect(PLWKey)
    case mark(String)
    case roomFlag(PLWArea, String)
    case dream(PLWDream)
    case checkpoint(PLWArea, port: String)
    case camera(position: SIMD3<Float>, target: SIMD3<Float>, weight: Float)   // expires when the room unloads or the weight is 0
    case raiseDream(Float)                                                     // 0...1 the dream's rise (the gift)
    case lift(Float)                                                           // an upward acceleration in m/s^2 this frame (updraft float); the integrator clamps it
    case rail(points: [SIMD3<Float>], speed: Float)                            // the integrator carries the hero along room-local points (zip rail), input locked until the end
    case heroPose(String)                                                      // "curl" (hold the pose until "stand"); the hero's clip/pose by name, unknown names are ignored
    case dreamOrbVisible(Bool)                                                 // show or hide the integrator's carried dream orb (a room that draws its own pearl hides it)
    case burst(at: SIMD3<Float>)                                               // a small burst of house gold at a room-local point
    case ride(PLWRide, Entity)                                                 // he steps on; the entity (centred on itself, its axle along x) rolls under him until he presses ACT or tips
    case caption(String)                                                       // one quiet line, his voice rules apply (copy only)
    case note(Int)                                                             // a bell note, 0 (low, a miss) to 7, made on the phone
    case sound(String)                                                         // a one-shot from the bundled PL World sounds ("plw-pickup", "plw-beacon", "plw-step-brick"); anything else is ignored
}

/// A room: one page, or the hub. Lanes C, D, E conform one type each; lane B conforms the hub.
@MainActor protocol PLWRoom: AnyObject {
    var id: PLWArea { get }
    var root: Entity { get }                          // room-local, unit scale, no world placement
    var ports: [String: Transform] { get }            // "start", "exit" and one per tunnel end, room-local
    var route: [SIMD3<Float>] { get }                 // the guiding path, start to exit (the light that brings him back)
    var triggers: [PLWTrigger] { get }
    var glyphs: [PLWGlyphPlacement] { get }
    func load() async throws
    func restore(_ save: PLWSave)
    func step(_ frame: PLWFrame) -> [PLWCommand]
    var targets: [PLWTarget] { get }                  // what a throw can hit now; read every frame, so keep it cheap
    func struck(_ id: String, from hand: SIMD3<Float>) -> [PLWCommand]   // the dream (or a ride at speed) hit it; `hand` is where it came from, room-local
    func quest(_ save: PLWSave) -> PLWQuest?          // nil = the page's own goal; read several times a frame, so keep it cheap
    func receive(_ event: PLWTriggerEvent) -> [PLWCommand]
    func apply(_ look: PLWLook)
    func unload()
}

extension PLWRoom {
    var targets: [PLWTarget] { [] }
    func struck(_ id: String, from hand: SIMD3<Float>) -> [PLWCommand] { [] }
    func quest(_ save: PLWSave) -> PLWQuest? { nil }
}

/// The ring geometry and page colours, frozen from the shipped web build (`area12.js`, `main.js` PAGE, RING-DESIGN.md). Map metres: u east, v north,
/// origin at the hub's centre. Compass angle theta runs clockwise from north; u = r sin(theta), v = r cos(theta).
enum PLWRing {
    /// The Curve Who's colour on each page, page 1 first. These ARE the page hues (the dominant colour of each area); Gemini's hexes are accents only.
    static let pageHex: [UInt32] = [0xC7AF52, 0xAF6D4B, 0x971701, 0x42347F, 0x7174AB, 0x2E5A4B, 0x4DA6A2, 0x153566, 0x5FB1C7, 0x039AF3, 0xE8B21A]
    /// The hub's scale (his "way too much empty space", 11-18): 1 = the web build's 330 m disc. Pages load one at a time (S366), so only the hub reads it.
    static let k: Float = 0.16
    static let hubRadius: Float = 330 * k, moatOuter: Float = 366 * k, ridgeOuter: Float = 390 * k
    /// Page i (1...11) centre angle in degrees: 210 + 30 (i - 1), modulo 360. The entrance gap is centred at 180 (165 to 195).
    static func centerAngle(page: Int) -> Float { Float((210 + 30 * (page - 1)) % 360) }
    static func point(radius r: Float, angleDegrees t: Float) -> SIMD2<Float> {
        let a = t * .pi / 180
        return SIMD2<Float>(r * sin(a), r * cos(a))
    }
}

/// The one switch for gating (his ruling 11-17: "all open for testing, we'll gate stuff later once the build is good"). Default off: every gate opens
/// and no quota applies; moments still record completion. Flip `enforced` (lane A reads it from one place) to turn the gates on without touching a room.
enum PLWGating { static let enforced = false }

extension PLWGate {
    func isOpen(_ save: PLWSave) -> Bool {
        guard PLWGating.enforced else { return true }
        switch rule {
        case .open: return true
        case .completed(let page): return save.completed.contains(page)
        }
    }
}
