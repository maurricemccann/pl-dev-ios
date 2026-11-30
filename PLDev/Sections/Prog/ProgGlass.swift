import SwiftUI

/// The whole full-screen terminal on one sheet of Liquid Glass (his 11-29: "the whole terminal, like the desktop, a bit
/// see through"): the wallpaper shows through, tinted with the palette's ground so the text keeps its contrast.
struct ProgGlass: ViewModifier {
    let on: Bool
    let palette: HousePalette
    func body(content: Content) -> some View {
        if on {
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            content
                .padding(.top, 12)
                .clipShape(shape)
                .glassEffect(.regular.tint(palette.groundColor.opacity(0.5)), in: shape)
                .padding(.horizontal, 8).padding(.bottom, 8)
        } else {
            content
        }
    }
}
