import SwiftUI

/// The whole full-screen terminal on one sheet of Liquid Glass (his 11-29: "the whole terminal, like the desktop, a bit
/// see through"): the wallpaper shows through, tinted with the palette's ground so the text keeps its contrast.
/// His 11-30 screenshot: it read as a solid dark panel. The tint and the terminal's own ground are lighter now, and his curve
/// tile is cut faintly into the glass (a dark groove with a light edge under it), his ask "my tiles pattern semi engraved".
struct ProgGlass: ViewModifier {
    let on: Bool
    let palette: HousePalette
    @Environment(\.accessibilityReduceTransparency) private var reduce
    func body(content: Content) -> some View {
        if on {
            let shape = RoundedRectangle(cornerRadius: 22 * PLStyle.radius, style: .continuous)
            content
                .padding(.top, 12)
                .background { if !reduce { Engraving(key: palette.keyColor) } }
                .clipShape(shape)
                .glassEffect(.regular.tint(palette.groundColor.opacity(reduce ? 0.85 : 0.22)), in: shape)
                .padding(.horizontal, 8).padding(.bottom, 8)
        } else {
            content
        }
    }
}

/// His curve tile (the same stencil as the wallpaper), drawn twice a point apart so it reads as cut into the glass, not printed on it.
private struct Engraving: View {
    let key: Color
    var body: some View {
        if let tile = Wallpaper.stencil {
            ZStack {
                Image(uiImage: tile).resizable(resizingMode: .tile).foregroundStyle(Color.white.opacity(0.07)).offset(x: 0.8, y: 0.8)
                Image(uiImage: tile).resizable(resizingMode: .tile).foregroundStyle(Color.black.opacity(0.22))
                Image(uiImage: tile).resizable(resizingMode: .tile).foregroundStyle(key.opacity(0.05))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
