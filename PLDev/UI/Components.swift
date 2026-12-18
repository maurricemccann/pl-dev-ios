import ImageIO
import SwiftUI

/// What sits behind every screen: the system's grouped background, and the theme pack's tile over it when one is loaded.
/// Content layer: never glass.
struct Backdrop: View {
    @AppStorage("pldev.tileStrength") private var strength = 0.5
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init() {}

    var body: some View {
        ZStack {
            HouseGround()   // was PLTone.canvas, Apple's grouped grey: the white that showed behind every push in Light Appearance (his note 11-14)
            if let tile = ThemePack.shared.tile, !reduceTransparency {
                Image(uiImage: tile)
                    .resizable(resizingMode: .tile)
                    .opacity(0.04 + 0.16 * strength)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// An icon with a line of words: the icon carries the colour, the words carry the meaning.
struct NoteLine: View {
    let symbol: String
    let tint: Color
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text)
                .plFont(.footnote)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
        }
    }
}

/// A label on the left, its value on the right, read by VoiceOver as one thing.
struct ValueRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: PLSpace.gap) {
            Text(label)
                .plFont(.body)
                .foregroundStyle(.primary)
            Spacer(minLength: PLSpace.gap)
            Text(value)
                .plFont(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Set or Not set, as a mark and a word. The value of a key is never shown anywhere.
struct KeyRow: View {
    let name: String
    let isSet: Bool

    var body: some View {
        HStack(spacing: PLSpace.gap) {
            Text(name)
                .plFont(.body)
            Spacer(minLength: PLSpace.gap)
            Image(systemName: isSet ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(isSet ? PLTone.good : PLTone.quiet)
                .accessibilityHidden(true)
            Text(isSet ? "Set" : "Not set")
                .plFont(.callout)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name): \(isSet ? "set" : "not set")")
    }
}

/// A count on a tile or a chip.
struct CountBadge: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : String(count))
            .plFont(.caption, emphasized: true)
            .monospacedDigit()
            .foregroundStyle(Color.white)
            .padding(.horizontal, 7)
            .frame(minWidth: 24, minHeight: 24)
            .background(PLTone.bad, in: Capsule())
            .contentTransition(.numericText())
            .accessibilityLabel("\(count) new")
    }
}

/// The pressed state every tappable card uses: it sinks a little under the finger and springs back.
struct PressableStyle: ButtonStyle {
    let reduce: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduce ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(PLMotion.spring(reduce: reduce), value: configuration.isPressed)
    }
}

/// One app on the Home grid, drawn the way iOS draws a tinted Home Screen: a glass squircle, a frosted white symbol,
/// the name underneath in white, the red badge on the icon's corner. A section that cannot run yet is dimmed with a key.
struct SectionTile: View {
    let entry: SectionEntry
    let row: Bool   // a list row, glyph left and name beside it (his ask 11-28: large text made the grid two across)

    init(entry: SectionEntry, row: Bool = false) { self.entry = entry; self.row = row }

    private var ready: Bool { entry.readiness.isReady }

    private var spoken: String {
        var parts = [entry.manifest.title]
        if let badge = entry.badge, badge > 0 { parts.append("\(badge) new") }
        if let note = entry.readiness.plNote { parts.append(note) }
        return parts.joined(separator: ", ")
    }

    @AppStorage("pldev.styleTile") private var tileShape = "squircle"   // the theme's tile: squircle, circle or square (S353·7b1e)
    @AppStorage("pldev.styleLook") private var look = "glass"   // and what it draws over the glass: keys, rings, frames
    @AppStorage("pldev.styleIcons") private var iconSet = "pl"

    /// One app on Home: the theme's tile, its glyph, the name under it in the theme's ink.
    var body: some View {
        let layout = row ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 6))
        layout {
            TileIcon(section: entry.manifest.id, symbol: entry.manifest.symbol, iconSet: iconSet)
            .modifier(PLTile(shape: PLTile.shape(tileShape), look: look))
            .overlay(alignment: .bottomTrailing) {
                if !ready { Image(systemName: "key.fill").font(Font.pl(.caption).bold()).foregroundStyle(.primary).padding(4) }
            }
            .opacity(ready ? 1 : 0.55)
            .overlay(alignment: .topTrailing) {
                if let badge = entry.badge, badge > 0 {
                    CountBadge(count: badge)
                        .offset(x: 8, y: -8)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            Text(entry.manifest.title)
                .shadow(color: .black.opacity(0.75), radius: 3)   // reads over his curves (his 424 screenshot)
                .plFont(row ? .body : .caption, emphasized: row)
                .foregroundStyle(Color.primary.opacity(ready ? 1 : 0.7))
                .lineLimit(row ? 2 : 1)
                .multilineTextAlignment(row ? .leading : .center)
        }
        .frame(maxWidth: .infinity, alignment: row ? .leading : .center)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
    }
}

/// A tile's glyph from the theme's icon set: "pl" his drawn icons, "pixel", "tabler" or "iconoir" the open sets (Licences.swift),
/// "sf" Apple's. A section a set does not cover keeps its system symbol.
struct TileIcon: View {
    let section: String, symbol: String, iconSet: String

    var body: some View {
        if iconSet == "pl", let mine = PLIcon.forSection[section] {
            PLIcon.image(mine).resizable().scaledToFit().frame(width: 34, height: 34)
        } else if let art = UIImage(named: "IconSets/\(iconSet)/\(section)") {
            Image(uiImage: art).renderingMode(.template).resizable().scaledToFit().frame(width: 34, height: 34)
        } else {
            Image(systemName: symbol).font(.system(size: 28, weight: .medium)).symbolRenderingMode(.hierarchical)
        }
    }
}

/// A 64 point tile: the tile glass from Settings, the theme's look over it, the glyph on top.
struct PLTile: ViewModifier {
    let shape: AnyShape
    let look: String
    @State private var kit = HouseKit.shared
    @Environment(\.colorScheme) private var scheme

    init(shape: AnyShape, look: String) {
        self.shape = shape
        self.look = look
    }

    static func shape(_ name: String) -> AnyShape {
        switch name {
        case "circle": AnyShape(Circle())
        case "notch": AnyShape(NotchShape())
        case "square": AnyShape(RoundedRectangle(cornerRadius: 12 * PLStyle.radius, style: .continuous))
        default: AnyShape(RoundedRectangle(cornerRadius: 15 * PLStyle.radius, style: .continuous))
        }
    }

    func body(content: Content) -> some View {
        let p = kit.palette
        content
            .foregroundStyle(TileLook.glyph(look, key: p.keyColor, scheme: scheme))
            .frame(width: 64, height: 64)
            .background { if look != "glass" && look != "bare" { TileLook(look: look, shape: shape, key: p.keyColor, accent: p.accentColor) } }
            .modifier(PLSurface(part: .tile, tint: nil, interactive: false, shape: shape))
    }
}

/// Live sky (spec `Plans/SPEC — PL DEV LIVE SKY GROUND (S361).md`; his 12-04 rulings "Sky background", "do like Apple's sky
/// wallpaper", "generated or live feed with curves on top", "Open-Meteo, rounded"): Home's ground becomes the sky where his home
/// is, drawn live by `LiveSky.metal` from the real sun, moon and weather; his curves sit faint on top (HomeView). Off, or no
/// home learned yet: Home is exactly as it was.
struct LiveSkyTint: View {
    @AppStorage("pldev.liveSky") private var on = false
    @AppStorage("pldev.home.lat") private var lat: Double?
    @AppStorage("pldev.home.lon") private var lon: Double?
    @State private var weather = SkyWeatherStore.shared

    /// Whether Home wears the sky now (HomeView fades his curves over it).
    static var active: Bool {
        let d = UserDefaults.standard
        return d.bool(forKey: "pldev.liveSky") && d.object(forKey: "pldev.home.lat") != nil
    }

    var body: some View {
        if on, let lat, let lon {
            // once a minute, never per frame: a 15/s full-screen redraw lagged every scroll (his report 12-04, as on 11-28)
            TimelineView(.periodic(from: .now, by: 60)) { ctx in
                let sun = SunSky.sun(lat: lat, lon: lon, at: ctx.date)
                let sky = SunSky.sky(altitude: sun.altitude)
                let w = weather.now
                GeometryReader { g in
                    Rectangle()
                        .colorEffect(ShaderLibrary.liveSky(
                            .float2(g.size.width, g.size.height), .color(Self.color(sky.zenith)), .color(Self.color(sky.horizon)),
                            .float2(0.5 + 0.4 * sin(sun.hourAngle), 0.86 * (1 - sun.altitude / 60)), .float(sun.altitude),
                            .float(w.cloud), .float(w.rain), .float(w.fog), .float(sky.scrim),
                            .float(ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000))))
                }
                .overlay { night(at: ctx.date, sun: sun.altitude, cloud: w.cloud) }   // the night's stars and the real moon, behind the clouds
                .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            }
            .task { await weather.refresh(lat: lat, lon: lon) }
        }
    }

    private static func color(_ c: SunSky.RGB) -> Color { Color(red: c.r, green: c.g, blue: c.b) }

    /// Stars by the night's date (the same all night, new the next), stronger as the sun sinks; the moon at its real height and
    /// side of the sky with its real phase, while it is up. Nothing is drawn by day.
    @ViewBuilder private func night(at date: Date, sun: Double, cloud: Double) -> some View {
        let strength = SunSky.starStrength(sunAltitude: sun) * (1 - 0.9 * cloud)
        if strength > 0, let lat, let lon {
            let night = Calendar.current.dateComponents([.year, .month, .day], from: date.addingTimeInterval(-12 * 3600))   // one seed from dusk to dawn
            let stars = SunSky.stars(seed: (night.year ?? 0) * 10000 + (night.month ?? 0) * 100 + (night.day ?? 0))
            let moon = SunSky.moon(lat: lat, lon: lon, at: date)
            Canvas { g, size in
                for s in stars {
                    let r = s.size / 2
                    g.fill(Path(ellipseIn: CGRect(x: s.x * size.width - r, y: s.y * size.height - r, width: s.size, height: s.size)),
                           with: .color(.white.opacity(0.55 * strength)))
                }
                guard moon.place.altitude > 0 else { return }
                let d = 34.0
                let c = CGPoint(x: size.width * (0.5 + 0.4 * sin(moon.place.hourAngle)), y: size.height * (0.08 + 0.5 * (1 - moon.place.altitude / 90)))
                let disc = CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)
                g.fill(Path(ellipseIn: disc), with: .color(.white.opacity(0.08 * strength)))   // the dark limb, just visible
                // the lit part: a half disc on the sun's side, closed by a terminator curve whose bow follows the phase
                let w = abs(1 - 2 * moon.lit) * d / 2
                let lit = Path { p in
                    let side: CGFloat = moon.waxing ? 1 : -1
                    p.move(to: CGPoint(x: c.x, y: c.y - d / 2))
                    p.addArc(center: c, radius: d / 2, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: side < 0)
                    let bulge = (moon.lit > 0.5 ? -side : side) * w   // past half, the terminator bows away from the lit side
                    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - d / 2), control: CGPoint(x: c.x + bulge * 2, y: c.y))
                }
                g.fill(lit, with: .color(Color(red: 0.96, green: 0.93, blue: 0.82).opacity(0.85 * strength)))
            }
        }
    }
}

/// The sky's weather on this phone: the last good reading, kept across launches; asked again only when 30 minutes old.
@MainActor @Observable final class SkyWeatherStore {
    static let shared = SkyWeatherStore()
    private static let key = "pldev.sky.weather", atKey = "pldev.sky.weatherAt"
    private(set) var now: SkyWeather = (UserDefaults.standard.data(forKey: SkyWeatherStore.key)).flatMap { try? JSONDecoder().decode(SkyWeather.self, from: $0) } ?? .clear

    func refresh(lat: Double, lon: Double) async {
        let d = UserDefaults.standard
        guard Date().timeIntervalSince1970 - d.double(forKey: Self.atKey) > 1800, let url = SkyWeather.url(lat: lat, lon: lon) else { return }
        guard let (data, response) = try? await URLSession.shared.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200,
              let w = SkyWeather.parse(data) else { return }   // a failed read keeps the last sky
        now = w
        d.set(try? JSONEncoder().encode(w), forKey: Self.key)
        d.set(Date().timeIntervalSince1970, forKey: Self.atKey)
    }
}

/// Home's wallpaper: his curve tile (the Design Kit's psyground stencil, read from the gallery's /kit, so none of his art
/// ships in this public repo) in his reference's colours, lines over a deep ground. Before the tile arrives, the ground alone.
struct Wallpaper: View {
    /// The chosen house palette's ground and line (his 11-13 Home Screen reference is the default palette).
    @MainActor static var ground: Color { HouseKit.shared.palette.groundColor }
    @MainActor static var line: Color { HouseKit.shared.palette.keyColor }
    /// The psyground stencil (his curve tile, alpha only, 300 pt a repeat), loaded once and shared with every screen's ground.
    @MainActor static var stencil: UIImage?
    let model: AppModel
    @State private var ready = Wallpaper.stencil != nil
    @AppStorage("pldev.styleRepeat") private var repeatSize = 300.0   // the theme's curve scale (S353·7b1e)

    init(model: AppModel) { self.model = model }

    var body: some View {
        ThemeGround(quiet: false)
            .id(ready)
            .task(id: repeatSize) { await Self.load(model: model); ready = Self.stencil != nil }
    }

    private static var cacheURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("psyground.png")
    }

    /// The stencil from the Design Kit's glass.css on the gallery; cached, so later launches draw it at once and offline.
    static func load(model: AppModel) async {
        if let s = stencil, abs(s.size.width - PLStyle.repeatSize) < 1 { return }   // a theme with another curve scale re-sizes the cached tile
        if let url = cacheURL, let data = try? Data(contentsOf: url), let img = UIImage(data: data) { stencil = sized(img); return }
        guard let http = model.http,
              let css = try? await http.send(RequestPlan(origin: "gallery", path: "kit/glass/glass.css")),
              let text = String(data: css, encoding: .utf8),
              let start = text.range(of: "--psyground-tile: url(\"data:image/webp;base64,"),
              let end = text[start.upperBound...].firstIndex(of: "\""),
              let data = Data(base64Encoded: String(text[start.upperBound..<end])),
              let img = UIImage(data: data) else { return }
        if let url = cacheURL, let png = img.pngData() { try? png.write(to: url) }
        stencil = sized(img)
    }

    private static func sized(_ img: UIImage) -> UIImage? {
        guard let cg = img.cgImage else { return nil }
        return UIImage(cgImage: cg, scale: CGFloat(cg.width) / PLStyle.repeatSize, orientation: .up).withRenderingMode(.alwaysTemplate)
    }
}

/// A designed empty or error state: a symbol, one line, one sentence, and at most one way forward.
struct EmptyNote: View {
    let symbol: String
    let title: String
    let detail: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(title).plFont(.title3)
            } icon: {
                Image(systemName: symbol)
            }
        } description: {
            Text(detail).plFont(.callout)
        } actions: {
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .plFont(.callout, emphasized: true)
                        .frame(minHeight: PLMetric.touch)
                }
                .buttonStyle(.bordered)
            }
        }
    }
}

/// A placeholder row drawn while the first answer is on its way, in place of a spinner.
struct SkeletonRow: View {
    var body: some View {
        HStack {
            Text("Placeholder name")
                .plFont(.body)
            Spacer()
            Text("Waiting")
                .plFont(.callout)
        }
        .redacted(reason: .placeholder)
        .accessibilityLabel("Loading")
    }
}

extension View {
    /// The title of a pushed screen or a sheet: inline, in the title face, and announced as a header.
    func plScreenTitle(_ text: String) -> some View {
        navigationTitle(text)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(text)
                        .plTitle(.headline)
                        .accessibilityAddTraits(.isHeader)
                }
            }
    }
}


/// A theme's wallpaper from his archive (S353·7b1e, his picks 11-24): fetched once from the archive's public bucket, shrunk to screen
/// size, kept on the phone. Line art is drawn as a mask in the theme's key colour; a "color" piece is shown as he made it.
struct ThemeWall: View {
    let spec: String, key: Color, strength: Double
    @State private var image: UIImage?

    init(spec: String, key: Color, strength: Double) {
        self.spec = spec
        self.key = key
        self.strength = strength
    }

    var body: some View {
        let parts = spec.split(separator: "|", maxSplits: 1).map(String.init)
        let mode = parts.first ?? "mask"
        // S353·7b1e 11-24, his report "the archive pieces I sent aren't used": this was a Group, empty until the image arrived, and an empty
        // view never starts its .task, so his seven pieces never loaded. The clear layer is always there, so the load always starts.
        ZStack {
            Color.clear
            if let image {
                if mode == "color" {
                    Image(uiImage: image).resizable().scaledToFill().opacity(min(1, 0.25 + strength))
                } else {
                    Rectangle().fill(key).mask {
                        if mode == "invert" { Image(uiImage: image).resizable().scaledToFill().colorInvert().luminanceToAlpha() }
                        else { Image(uiImage: image).resizable().scaledToFill().luminanceToAlpha() }
                    }
                    .opacity(min(1, 0.15 + strength * 1.2))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .task(id: spec) { image = await Self.load(parts.count == 2 ? parts[1] : "") }
    }

    @MainActor private static var cache: [String: UIImage] = [:]

    /// Only https addresses on the archive's own bucket are fetched (the spec comes from code, never from a page).
    @MainActor static func load(_ address: String) async -> UIImage? {
        if let hit = cache[address] { return hit }
        guard let url = URL(string: address), url.scheme == "https", url.host?.hasSuffix(".r2.dev") == true || url.host == "assets.psychedluxuries.com" else { return nil }
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("walls", isDirectory: true)
        let file = dir.appendingPathComponent(url.lastPathComponent + ".jpg")
        if let d = try? Data(contentsOf: file), let img = UIImage(data: d) { cache[address] = img; return img }
        guard let (data, resp) = try? await URLSession.shared.data(from: url), (resp as? HTTPURLResponse)?.statusCode == 200,
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                     kCGImageSourceThumbnailMaxPixelSize: 1800,
                                                                     kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let jpg = img.jpegData(compressionQuality: 0.85) { try? jpg.write(to: file) }
        cache[address] = img
        return img
    }
}


/// Cyberpunk's tile: two corners cut on the diagonal (the clipped-corner frame idea from augmented-ui, BSD-2, drawn natively).
struct NotchShape: Shape {
    var cut: CGFloat? = nil   // a fixed cut for cards and bars; tiles cut by their size
    func path(in r: CGRect) -> Path {
        let n = min(cut ?? min(r.width, r.height) * 0.22, min(r.width, r.height) * 0.45)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + n, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - n))
        p.addLine(to: CGPoint(x: r.maxX - n, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + n))
        p.closeSubpath()
        return p
    }
}


/// A list row's ground in the theme (S353·7b1e, his "the whole thing"): the theme's surface where rows were the system's plain grey.
/// No theme worn: the system's own row colour, unchanged.
struct PLRowGround: View {
    @Environment(\.colorScheme) private var scheme
    init() {}
    var body: some View { PLCarry.tone(.surface, scheme, Color(uiColor: .secondarySystemGroupedBackground)) }
}

/// A small picture drawn from a downsampled copy (the lag audit, S368): a full 10 to 20 MB original decoded for an 84 pt cell holds
/// tens of MB each. Archive files try their `thumb/` copy first, then the original; either is shrunk with ImageIO off the main thread.
struct PLThumb: View {
    let url: URL?
    var side: CGFloat = 84
    var onFail: (() -> Void)? = nil
    @State private var image: UIImage?

    private static let memo = NSCache<NSURL, UIImage>()

    var body: some View {
        ZStack {
            if let image { Image(uiImage: image).resizable().scaledToFill() } else { Color.white.opacity(0.06) }
        }
        .task(id: url) {
            guard let url else { onFail?(); return }
            if let hit = Self.memo.object(forKey: url as NSURL) { image = hit; return }
            let px = side * 3
            for candidate in Self.candidates(url) {
                guard let (data, r) = try? await URLSession.shared.data(from: candidate), (r as? HTTPURLResponse)?.statusCode ?? 200 == 200 else { continue }
                if let img = await Task.detached(operation: { Self.shrink(data, px: px) }).value {
                    Self.memo.setObject(img, forKey: url as NSURL); image = img; return
                }
            }
            onFail?()
        }
    }

    /// The archive's `thumb/<name>.jpg` (about 40 KB, as Curate's cards use it), then the original.
    static func candidates(_ url: URL) -> [URL] {
        let s = url.absoluteString
        guard s.contains(".r2.dev/"), !s.contains("/thumb/"),
              let t = URL(string: s.replacingOccurrences(of: #"/([^/]+)\.(png|jpe?g)$"#, with: "/thumb/$1.jpg", options: [.regularExpression, .caseInsensitive])), t != url else { return [url] }
        return [t, url]
    }

    nonisolated static func shrink(_ data: Data, px: CGFloat) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                     kCGImageSourceThumbnailMaxPixelSize: px,
                                                                     kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
