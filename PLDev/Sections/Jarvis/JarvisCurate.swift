import SwiftUI
import CoreGraphics

// Curate on the Psyclaupse tab: the board's unmarked pieces, one at a time, keep, maybe or cut (the PC's Curate room, helmet.rs:444-462).
// Routes: api/curate (the list, offset 0), api/curate/pic (one picture, id), api/curate/mark (POST id and v). A failed read or mark says why,
// and a piece whose mark did not save stays on screen.

extension Jarvis {
    struct CuratePiece: Decodable, Identifiable { let id: String; let name: String? }
    struct CuratePage: Decodable { let ok: Bool?; let items: [CuratePiece]?; let error: String? }
}

struct JarvisCurate: View {
    struct Shown { let piece: Jarvis.CuratePiece; let image: Image? }

    let model: AppModel
    var back: () -> Void
    @State private var result: String?
    @State private var saving = false
    @State private var tick = 0

    var body: some View {
        Loaded(load: { try await JarvisCurate.load(model: model) }) { shown, reload in
            List {
                if let p = shown.first {
                    HUDSection("Current piece") {
                        if let img = p.image { img.resizable().scaledToFit().frame(maxWidth: .infinity).accessibilityLabel(p.piece.name ?? "Piece") }
                        else { Text("The picture did not load. The piece is still on the list.").font(Font.pl(.caption)).foregroundStyle(.secondary) }
                        Text(p.piece.name ?? "Unnamed piece").font(Font.pl(.headline))
                        // three across while the words fit, the words alone when the icons crowd them, stacked at the largest text sizes (his screenshot 12-21: "Ke ep")
                        ViewThatFits(in: .horizontal) {
                            HStack { marks(p.piece, reload, icons: true) }
                            HStack { marks(p.piece, reload, icons: false) }
                            VStack { marks(p.piece, reload, icons: true) }
                        }
                        .disabled(saving)
                    }
                } else {
                    ContentUnavailableView("Nothing to curate", systemImage: "rectangle.stack",
                                           description: Text("Every piece on the board's list has its mark. New pieces appear here when they arrive."))
                }
                ResultLine(text: result)
                HUDSection("Room") {
                    SwiftUI.Button(action: back) { Label("Back to Today", systemImage: "chevron.left").frame(maxWidth: .infinity, minHeight: PLMetric.touch) }
                        .buttonStyle(.bordered)
                }
            }
            .sensoryFeedback(PLHaptic.commit, trigger: tick)
        }
    }

    @ViewBuilder private func marks(_ piece: Jarvis.CuratePiece, _ reload: @escaping () async -> Void, icons: Bool) -> some View {
        markButton("Keep", "checkmark", "keep", piece, reload, icons)
        markButton("Maybe", "questionmark", "maybe", piece, reload, icons)
        markButton("Cut", "scissors", "cut", piece, reload, icons)
    }

    @ViewBuilder private func markButton(_ title: String, _ symbol: String, _ v: String, _ piece: Jarvis.CuratePiece, _ reload: @escaping () async -> Void, _ icon: Bool) -> some View {
        let button = SwiftUI.Button { mark(piece, v, reload) } label: {
            Group { if icon { Label(title, systemImage: symbol) } else { Text(title) } }.lineLimit(1).frame(maxWidth: .infinity, minHeight: PLMetric.touch)
        }
        if v == "keep" { button.buttonStyle(.borderedProminent).tint(PLOS.ok) } else { button.buttonStyle(.bordered) }
    }

    private func mark(_ piece: Jarvis.CuratePiece, _ v: String, _ reload: @escaping () async -> Void) {
        saving = true
        Task {
            do {
                let a = try await Jarvis.post("api/curate/mark", ["id": piece.id, "v": v], Jarvis.Answer.self, model: model)
                if a.ok == false { result = "Not saved. \(a.error ?? "The board did not say why.") The piece is still here." }
                else { result = "Marked \(v)."; tick += 1; await reload() }
            } catch { result = "Not saved. \(plainSentence(error)) The piece is still here." }
            saving = false
        }
    }

    /// The first unmarked piece and its picture. An empty list is an honest empty state; a picture that fails is said, not hidden.
    static func load(model: AppModel) async throws -> [Shown] {
        let page = try JSONDecoder().decode(Jarvis.CuratePage.self, from: try await Jarvis.raw(RequestPlan(origin: "board", path: "api/curate", query: ["offset": "0"]), model: model))
        if page.ok == false { throw PlainError(message: "The board could not list the pieces: \(page.error ?? "no reason given").") }
        guard let first = page.items?.first else { return [] }
        let pic = try? await Jarvis.raw(RequestPlan(origin: "board", path: "api/curate/pic", query: ["id": first.id]), model: model, store: false)
        return [Shown(piece: first, image: pic.flatMap(picture))]
    }

    /// Width and height (little-endian u32 each), then RGBA rows: the layout curate.picture on the board writes.
    static func picture(_ b: Data) -> Image? {
        guard b.count >= 8 else { return nil }
        let u = { (i: Int) -> Int in Int(b[i]) | Int(b[i + 1]) << 8 | Int(b[i + 2]) << 16 | Int(b[i + 3]) << 24 }
        let w = u(0), h = u(4)
        guard w > 0, h > 0, w <= 4096, h <= 4096, b.count == 8 + w * h * 4 else { return nil }   // the bound keeps w * h * 4 from overflowing on a bad header
        guard let provider = CGDataProvider(data: Data(b.dropFirst(8)) as CFData), let cs = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue)
        guard let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: cs, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return Image(decorative: cg, scale: 1)
    }
}
