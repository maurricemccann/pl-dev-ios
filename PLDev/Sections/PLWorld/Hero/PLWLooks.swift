import RealityKit
import UIKit

/// v2's crowned looks for the hero (numbers from glyph-look.js). shortcut: kintsugi, toon and fuzzy need a shader or a model with UVs, so they are not here yet.
enum PLWHeroLook: String, CaseIterable {
    case gold, polished, marble, mono, clay, chrome, glaze, glass

    /// The page whose moment earns it; nil is his from the start. Read only when gating is on.
    private var page: Int? { [PLWHeroLook.marble: 2, .mono: 4, .clay: 6, .chrome: 8, .glaze: 9, .glass: 11][self] }
    func open(_ s: PLWSave) -> Bool {
        guard PLWGating.enforced, let p = page, let a = PLWArea(rawValue: p) else { return true }
        return s.completed.contains(a)
    }
    static func of(_ s: PLWSave) -> PLWHeroLook { s.look.flatMap { PLWHeroLook(rawValue: $0) } ?? .gold }

    @MainActor var material: RealityKit.Material {
        if self == .gold { return ThreeDModels.goldMaterial() }
        var m = PhysicallyBasedMaterial()
        func set(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, rough: Float, metal: Float = 0, coat: Float = 0) {
            m.baseColor = .init(tint: UIColor(red: r, green: g, blue: b, alpha: 1))
            m.roughness = .init(floatLiteral: rough); m.metallic = .init(floatLiteral: metal); m.clearcoat = .init(floatLiteral: coat)
        }
        switch self {
        case .gold, .polished: set(1, 0.74, 0.33, rough: 0.22, metal: 1)
        case .marble: set(0.95, 0.94, 0.92, rough: 0.2, coat: 0.4)
        case .mono: set(0.06, 0.06, 0.06, rough: 0.7)
        case .clay: set(0.85, 0.42, 0.19, rough: 0.75)
        case .chrome: set(0.66, 0.72, 0.84, rough: 0.15, metal: 1)
        case .glaze: set(0.03, 0.03, 0.04, rough: 0.1, coat: 1)
        case .glass: set(0.81, 0.89, 1, rough: 0.08, coat: 1); m.blending = .transparent(opacity: .init(floatLiteral: 0.45))
        }
        return m
    }
    @MainActor var swatch: UIColor {
        switch self {
        case .gold: return ThreeDHouse.gold
        case .polished: return UIColor(red: 1, green: 0.74, blue: 0.33, alpha: 1)
        case .marble: return UIColor(white: 0.94, alpha: 1)
        case .mono: return UIColor(white: 0.12, alpha: 1)
        case .clay: return UIColor(red: 0.85, green: 0.42, blue: 0.19, alpha: 1)
        case .chrome: return UIColor(red: 0.66, green: 0.72, blue: 0.84, alpha: 1)
        case .glaze: return UIColor(white: 0.03, alpha: 1)
        case .glass: return UIColor(red: 0.81, green: 0.89, blue: 1, alpha: 0.5)
        }
    }
}

/// The dream: his curve tile on gold, lit from within, and the ring it earns from page 7 on.
@MainActor enum PLWDreamLook {
    static func material() async -> RealityKit.Material {
        guard let t = await PLWD.texture("plw-dream-tile", "") else { return UnlitMaterial(color: UIColor(red: 1, green: 0.9, blue: 0.62, alpha: 1)) }
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: .white, texture: .init(t)); m.roughness = 0.35
        m.emissiveColor = .init(color: .white, texture: .init(t)); m.emissiveIntensity = 0.9
        return m
    }
    static func ring() async -> ModelEntity {
        let n = 12
        let profile = (0...n).map { i -> (r: Float, y: Float) in let a = Float(i) / Float(n) * 2 * .pi; return (0.33 + cos(a) * 0.025, sin(a) * 0.025) }
        return ModelEntity(mesh: await PLWD.lathe(profile, segments: 48), materials: [])
    }
    static func ringColor(_ s: PLWSave) -> UIColor? {
        let steps: [(PLWArea, UInt32)] = [(.p11, 0xE8B21A), (.p10, 0x039AF3), (.p9, 0x8FD6D2), (.p8, 0x1B3A78), (.p7, 0x4DA6A2)]
        return steps.first { s.completed.contains($0.0) }.map { UIColor.world($0.1) }
    }
}
