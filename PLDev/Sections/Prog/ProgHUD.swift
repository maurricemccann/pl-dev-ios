import SwiftUI

/// The HUD over the full-screen terminal (his crowned 11-29 mockup, from his references: the Cyberpunk HUD sheet, the
/// Gruvbox desktop, the Impure ASCII page): hairline panels with small headers, the clock, his Heart Mark, the R1's
/// numbers as rings, and the zsh / bash switch. Colours are the house palette he picked ("palette follows theme").
/// The mark is fetched from the gallery's kit, never bundled (this repo is public).
struct ProgHUD: View {
    let palette: HousePalette
    @State private var term = ProgTerm.shared
    @AppStorage("prog.shell") private var shell = "zsh"
    @State private var mark: UIImage?
    @State private var r1: HomeDashboard.PCStats.R1?

    var body: some View {
        let k = palette.keyColor, t = palette.textColor
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                panel("TIME") {
                    TimelineView(.everyMinute) { ctx in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ctx.date, format: .dateTime.hour(.defaultDigits(amPM: .abbreviated)).minute())
                                .font(.system(size: 38, weight: .ultraLight)).monospacedDigit().foregroundStyle(t)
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
                    .frame(height: 64)
                    .accessibilityLabel("Heart Mark")
                }
            }
            HStack(alignment: .top, spacing: 10) {
                panel("MACHINE · R1") {
                    HStack(spacing: 10) {
                        ring("MEM", r1.flatMap { r in r.total_ram_gb.map { tot in (tot - (r.free_ram_gb ?? 0)) / max(tot, 0.1) } },
                             r1?.free_ram_gb.map { String(format: "%.1f", $0) })
                        ring("CPU", r1?.cpu_pct.map { Double($0) / 100 }, r1?.cpu_pct.map { "\($0)%" })
                        ring("BATT", r1?.battery_pct.map { Double($0) / 100 }, r1?.battery_pct.map { "\($0)%" })
                    }
                }
                panel("SHELL") {
                    HStack(spacing: 0) {
                        ForEach(["zsh", "bash"], id: \.self) { s in
                            Button {
                                shell = s
                                if term.state == .connected { term.type("exec \(s)\n") }   // swaps the running shell in place
                            } label: {
                                Text(s).font(Font.pl(size: 12, design: .monospaced)).frame(minWidth: 52, minHeight: 44)
                                    .foregroundStyle(shell == s ? palette.groundColor : t.opacity(0.7))
                                    .background(shell == s ? k : .clear)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Switch to \(s)")
                            .accessibilityAddTraits(shell == s ? .isSelected : [])
                        }
                    }
                    .overlay(Rectangle().stroke(k, lineWidth: 1))
                }
            }
        }
        .task { await loadMark() }
        .task { while !Task.isCancelled { await loadR1(); try? await Task.sleep(for: .seconds(60)) } }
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
                Text(value ?? "·").font(Font.pl(size: 10, design: .monospaced).weight(.bold)).foregroundStyle(palette.textColor)
            }
            .frame(width: 44, height: 44)
            Text(label).font(Font.pl(size: 8, design: .monospaced)).tracking(1.5).foregroundStyle(palette.textColor.opacity(0.6))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value ?? "not read")")
    }

    private func loadMark() async {
        guard mark == nil, let http = AppModel.shared.http,
              let d = try? await http.send(RequestPlan(origin: "gallery", path: "kit/symbols/heart-mark.png")) else { return }
        mark = UIImage(data: d)
    }

    private func loadR1() async {
        let model = AppModel.shared
        guard let http = model.http, let key = model.config?.key("call"), !key.isEmpty,
              let d = try? await http.send(RequestPlan(origin: "call", path: "pcstats"), extraHeaders: ["X-Call-Key": key], timeout: 12, cache: false),
              let s = try? JSONDecoder().decode(HomeDashboard.PCStats.self, from: d) else { return }
        r1 = s.r1?.error == nil ? s.r1 : nil
    }
}
