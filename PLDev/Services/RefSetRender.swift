#if targetEnvironment(simulator)
import SwiftUI

/// Screens workflow only (S365, the compare loop): draws each reference-set tile at its widget size, 3x, on the
/// reference's grey with the widget corner, into Documents/widget-renders/, for the PC to compare with his reference.
@MainActor enum RefSetRender {
    static func renderAll() {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let dir = docs.appendingPathComponent("widget-renders", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, size, tile) in RefSetSample.tiles {
            let view = ZStack { RefSet.backdrop; tile }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .containerShape(RoundedRectangle(cornerRadius: 20, style: .continuous))   // so ContainerRelativeShape draws here as on the Home Screen
                .environment(\.colorScheme, .dark)
            let r = ImageRenderer(content: view)
            r.scale = 3
            if let data = r.uiImage?.pngData() {
                try? data.write(to: dir.appendingPathComponent(name + ".png"), options: .atomic)
            }
        }
        try? "done".write(to: dir.appendingPathComponent("DONE"), atomically: true, encoding: .utf8)
    }
}
#endif
