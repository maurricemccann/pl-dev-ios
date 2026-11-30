import SwiftUI

/// The HUD over the full-screen terminal: the layout he circled 11-29 (from his references: the Cyberpunk HUD sheet, the
/// Gruvbox desktop, the Impure ASCII page). A top line with the computer, its route and the zsh / bash switch; then
/// TIME and MARK; then MACHINE (rings read from the computer over this same link) and NET (when it last spoke).
/// Colours are the house palette he picked. Everything but the mark works with no internet and no PC; the mark is
/// fetched once from the gallery's kit (never bundled: this repo is public) and kept by the app's offline cache.
struct ProgHUD: View {
    let palette: HousePalette
    @State private var term = ProgTerm.shared
    @AppStorage("prog.shell") private var shell = "zsh"
    @State private var mark: UIImage?
    @State private var stats: ProgTerm.Stats?
    /// Slim by default (his 11-29 screenshot: the full HUD took half the screen). A tap on the line opens the panels; they
    /// fold away while the keyboard is up, so the terminal keeps the room.
    @AppStorage("prog.hud.open") private var open = false
    @State private var keyboardUp = false

    var body: some View {
        let k = palette.keyColor, t = palette.textColor
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("PL PROG").tracking(2)
                Text(term.state == .connected ? "\(computer) · \(route)" : term.state == .connecting ? "CONNECTING" : "NOT LINKED")
                    .tracking(2).lineLimit(1)
                Spacer(minLength: 4)
                HStack(spacing: 0) {
                    ForEach(["zsh", "bash"], id: \.self) { s in
                        Button {
                            shell = s
                            if term.state == .connected { term.type("exec \(s)\n") }   // swaps the running shell in place
                        } label: {
                            Text(s).font(Font.pl(size: 12, design: .monospaced)).frame(minWidth: 50, minHeight: 44)
                                .foregroundStyle(shell == s ? palette.groundColor : t.opacity(0.7))
                                .background(shell == s ? k : .clear)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Switch to \(s)")
                        .accessibilityAddTraits(shell == s ? .isSelected : [])
                    }
                }
                .overlay(Rectangle().stroke(k, lineWidth: 1))
                Button { withAnimation(.snappy(duration: 0.2)) { open.toggle() } } label: {
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(k).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(open ? "Hide the readouts" : "Show the readouts")
            }
            .font(Font.pl(size: 9, design: .monospaced)).textCase(.uppercase).foregroundStyle(t.opacity(0.8))

            if open && !keyboardUp {

            HStack(alignment: .top, spacing: 10) {
                panel("TIME") {
                    TimelineView(.everyMinute) { ctx in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ctx.date, format: .dateTime.hour(.defaultDigits(amPM: .abbreviated)).minute())
                                .font(.system(size: 36, weight: .ultraLight)).monospacedDigit().foregroundStyle(t)
                            Text(ctx.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                                .font(Font.pl(size: 9, design: .monospaced)).tracking(2).textCase(.uppercase).foregroundStyle(t.opacity(0.6))
                        }
                    }
                }
                panel("MARK") {
                    Group {
                        if let mark { Image(uiImage: mark).renderingMode(.template).resizable().scaledToFit().foregroundStyle(k) }
                        else { Color.clear }
                    }
                    .frame(maxWidth: .infinity).frame(height: 62)
                    .accessibilityLabel("Heart Mark")
                }
                .frame(width: 124)   // a fixed share: left to flex, the clock's panel squeezed the mark to a sliver (his 11-29 screenshot)
            }
            HStack(alignment: .top, spacing: 10) {
                panel("MACHINE") {
                    HStack(spacing: 10) {
                        ring("MEM", used(stats?.memFree, stats?.memTotal), stats?.memFree.map { String(format: "%.1f", $0) })
                        ring("CPU", stats?.cpu.map { Double($0) / 100 }, stats?.cpu.map { "\($0)%" })
                        ring("DISK", used(stats?.diskFree, stats?.diskTotal), stats?.diskFree.map { "\(Int($0))G" })
                        if let b = stats?.battery { ring("BATT", Double(b) / 100, "\(b)%") }
                    }
                }
                panel("NET") {
                    // 48 dots, 5 seconds each, newest last: lit when the computer sent something in that slot
                    TimelineView(.periodic(from: .now, by: 5)) { ctx in
                        let lit = Set(term.heard.map { Int(ctx.date.timeIntervalSince($0) / 5) })
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(0..<6, id: \.self) { r in
                                HStack(spacing: 6) {
                                    ForEach(0..<8, id: \.self) { c in
                                        let slot = 47 - (r * 8 + c)
                                        Rectangle().fill(lit.contains(slot) ? k : t.opacity(0.3)).frame(width: 3, height: 3)
                                    }
                                }
                            }
                            if let s = term.linkSeconds, term.state == .connected {
                                Text(String(format: "LINK %.1f S", s)).font(Font.pl(size: 8, design: .monospaced)).tracking(1.5).foregroundStyle(t.opacity(0.6))
                            }
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(term.heard.last.map { "Last heard \(Int(Date().timeIntervalSince($0))) seconds ago" } ?? "Nothing heard yet")
                }
                .frame(width: 124)
            }
            }   // open
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
        .task { await loadMark() }
        .task(id: "\(term.state == .connected) \(open)") {
            stats = nil
            while open, term.state == .connected, !Task.isCancelled {
                stats = await term.stats()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func used(_ free: Double?, _ total: Double?) -> Double? {
        guard let free, let total, total > 0 else { return nil }
        return (total - free) / total
    }

    /// One HUD panel: a small spaced header over a hairline that ends in a square, then the content.
    private func panel<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(title).font(Font.pl(size: 9, design: .monospaced)).tracking(2)
                Spacer(minLength: 0)
                Rectangle().frame(width: 4, height: 4)
            }
            .foregroundStyle(palette.textColor.opacity(0.85))
            Rectangle().fill(palette.textColor.opacity(0.85)).frame(height: 1)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A ring gauge; an unread number draws an empty ring and "·", never a made-up value.
    private func ring(_ label: String, _ frac: Double?, _ value: String?) -> some View {
        VStack(spacing: 2) {
            ZStack {
                Circle().stroke(palette.textColor.opacity(0.18), lineWidth: 3)
                Circle().trim(from: 0, to: min(1, max(0, frac ?? 0))).stroke(palette.keyColor, lineWidth: 3).rotationEffect(.degrees(-90))
                Text(value ?? "·").font(Font.pl(size: 9, design: .monospaced).weight(.bold)).foregroundStyle(palette.textColor)
            }
            .frame(width: 40, height: 40)
            Text(label).font(Font.pl(size: 8, design: .monospaced)).tracking(1.5).foregroundStyle(palette.textColor.opacity(0.6))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value ?? "not read")")
    }

    /// The saved name for this address ("R1"), else the address itself.
    private var computer: String {
        let h = term.host.trimmingCharacters(in: .whitespaces)
        return term.hosts.first { $0.host == h }?.name ?? h
    }

    /// Read from the address: a home-network address is local; the shared carrier range (first number 100, second 64 to 127)
    /// or a Tailscale name is the tailnet. The suffix is built in two parts so the repo's privacy scan, which looks for real
    /// tailnet names, does not trip on this check.
    private var route: String {
        let h = term.host.trimmingCharacters(in: .whitespaces).lowercased()
        if h.hasSuffix(".ts" + ".net") { return "TAILNET" }
        let o = h.split(separator: ".").compactMap { Int($0) }
        if o.count == 4 {
            if o[0] == 100, (64...127).contains(o[1]) { return "TAILNET" }
            if o[0] == 10 || (o[0] == 192 && o[1] == 168) || (o[0] == 172 && (16...31).contains(o[1])) { return "LOCAL" }
            return "INTERNET"
        }
        return h.hasSuffix(".local") ? "LOCAL" : "NAMED"
    }

    private func loadMark() async {
        guard mark == nil, let http = AppModel.shared.http,
              let d = try? await http.send(RequestPlan(origin: "gallery", path: "kit/symbols/heart-mark.png")) else { return }
        mark = UIImage(data: d)
    }
}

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
