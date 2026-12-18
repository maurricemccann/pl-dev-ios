import SwiftUI
import Charts

/// Under the Home grid (his ask 11-13: "the 3D heart model also on our home app to make it less empty, we can add a dashboard with
/// my PC's stats and stats of anything you think is useful"): the PC's own numbers from the PL Call
/// server (tailnet, keyed), and the house at a glance. Every card says when it could not be read; nothing here writes.
struct HomeDashboard: View {
    let model: AppModel
    @State private var pc: PCStats?
    @State private var remote: BackendTemplate?
    /// his Remote Desktop tile from Services (its own saved sign-in), or a fresh one if he removed it
    private static var remoteDesktop: BackendTemplate? {
        BackendStore.shared.tiles.first { $0.allowedHosts.contains { $0.hasSuffix("remotedesktop.google.com") } && $0.isReady }
            ?? BackendTemplates.template(for: "https://remotedesktop.google.com/access", title: "Remote Desktop")
    }
    @State private var pcFailed = false
    @State private var gameBusy = false
    @State private var gameAsk = false
    @State private var gameNote: String?
    @State private var house: HouseGlanceNumbers?

    struct PCStats: Decodable {
        struct Reading: Decodable, Identifiable {
            let time: String; let temp_c: String; let cpu_pct: String; let clock_pct: String; let free_ram_gb: String; let battery_pct: String; let on_ac: String
            var id: String { time }
            var date: Date { ISO8601DateFormatter().date(from: time) ?? .distantPast }
        }
        struct Pool: Decodable { let time: String; let nonpaged_mb: Int; let paged_mb: Int; var gb: Double { Double(nonpaged_mb + paged_mb) / 1024 } }
        let thermal: [Reading]?; let disk_free_gb: Double?; let disk_total_gb: Double?; let uptime_h: Double?; let sessions: Int?; let pool: [Pool]?; let drive_up: Bool?; let drive_days: Int?
        // S352 (OI-073): the last refresh's verdict, its failed folders, and a run that started but never finished
        let drive_at: String?; let drive_ok: Bool?; let drive_failed: [String]?; let drive_cut: Bool?
        /// The Cyberdeck, his R1's Linux, read by the PC over Tailscale at most once a minute (his ask 11-28)
        struct R1: Decodable { let read_at: String?; let error: String?; let cpu_pct: Int?; let temp_c: Double?; let battery_pct: Int?; let free_ram_gb: Double?; let total_ram_gb: Double?; let disk_free_gb: Double?; let uptime_h: Double? }
        var r1: R1? = nil
        /// S367 (his ask 12-08): Game Mode is on when PL Call says so (the script's own state file)
        var game_mode: Bool? = nil
        /// S368 (his ask 12-10): graphics load, Wi-Fi signal, installed RAM; absent when the PC could not read one
        var gpu_pct: Int? = nil; var wifi_pct: Int? = nil; var ram_total_gb: Int? = nil
    }
    struct HouseGlanceNumbers { var needs = 0; var approve = 0; var standing = 0; var queued = 0; var week = 0 }

    /// `.today` = the work (his ruling 11-14, Gemini's three pages): the line, what needs him, the drip, the house, practice, town.
    /// `.machine` = the PC card, drawn on Pulse beside Status.
    enum Part { case today, machine }
    var part: Part = .today
    @State private var runway: ApprovalsModel.Runway?
    struct DripPost: Decodable, Identifiable { let id: String; let platform: String?; let caption: String?; let publish_at: String?; let media_url: String? }
    @State private var drip: [DripPost] = []
    @State private var capture = CaptureSection.state
    @AppStorage("pldev.todayLead") private var todayLead = ""

    var body: some View {
        VStack(spacing: 14) {
            if part == .machine {
                // a tap on the PC card opens Chrome Remote Desktop in PL DEV's web view (his ask 12-03)
                // a real button, not a tap gesture (his 12-03: the card did not open it while the Services tile did); the cover
                // hangs on the dashboard below, so the card redrawing on the PC's minute poll cannot take it down
                SwiftUI.Button { remote = Self.remoteDesktop } label: { pcCard.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens Remote Desktop to this PC")
                gameModeButton   // outside the card's own button, which would swallow its tap
                cyberdeckCard
            } else {
                nowLine
                PerformancePage(model: model, part: .action)
                // the order the app may change on his Yes (his pick N19); Tonight and what needs him always lead
                if todayLead == "captures" { captureCard; runwayCard } else { runwayCard; captureCard }
                houseCard
                practiceCard
                townCard
                askBar
            }
        }
        .fullScreenCover(item: $remote) { BackendWebScreen(template: $0) }
        .task { await load() }
        .task {   // the PC moves; read it again every minute while Home is on screen
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(ThemeFeed.pcPoll ?? 60)); await loadPC() }
        }
    }

    // MARK: the drip: how many days each platform can post before it runs dry (both reviews 11-14: this belongs on Today)

    private var runwayCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ThemeFeed.text("home.card.drip", "The drip")).plHand(20)
            let lanes = (runway?.lane_runway_days ?? [:]).map { (p: $0.key, d: $0.value) }.sorted { $0.d < $1.d }
            let target = runway?.lane_runway_ceiling_days ?? 14
            if lanes.isEmpty {
                Text(runway == nil ? "Not read yet." : "No lanes running.").font(Font.pl(.callout)).foregroundStyle(.secondary)
            }
            ForEach(lanes.prefix(7), id: \.p) { l in
                HStack(spacing: 8) {
                    Text(l.p.capitalized).font(Font.pl(.footnote)).frame(width: 84, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.12))
                            Capsule().fill(l.d < 1 ? PLTone.bad : (l.d < target ? PLTone.warn : PLTone.good)).frame(width: max(4, g.size.width * CGFloat(min(l.d / target, 1))))
                        }
                    }
                    .frame(height: 8)
                    Text(String(format: "%.1f d", l.d)).font(Font.pl(.caption, design: .monospaced)).monospacedDigit().frame(width: 52, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(l.p): \(String(format: "%.1f", l.d)) days of posts left")
            }
            // the next 14 days, as a contact sheet of what goes out (Gemini, his pick N8)
            let soon = drip.filter { p in (Date.pl(p.publish_at) ?? .distantFuture) < Date.now.addingTimeInterval(14 * 86400) }
            if !soon.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(soon.prefix(7)) { p in
                            VStack(alignment: .leading, spacing: 3) {
                                Group {
                                    if let u = p.media_url.flatMap(URL.init(string:)) { PLThumb(url: u, side: 64) }
                                    else { Text(p.caption ?? "").font(Font.pl(size: 9)).foregroundStyle(.secondary).padding(4).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
                                }
                                .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 8 * PLStyle.radius, style: .continuous))
                                .overlay { RoundedRectangle(cornerRadius: 8 * PLStyle.radius, style: .continuous).strokeBorder(PLOS.platform(p.platform), lineWidth: 1.5) }
                                Text(Date.pl(p.publish_at)?.formatted(.dateTime.month(.abbreviated).day()) ?? "").font(Font.pl(size: 9, design: .monospaced)).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(p.platform ?? "") post, \(Date.pl(p.publish_at)?.formatted(date: .abbreviated, time: .omitted) ?? "")")
                        }
                    }
                }
            }
            if !lanes.isEmpty {
                door("house/approvals") {
                    HStack(spacing: 4) { Text("Days of posts left, target \(Int(target)). Fill it in Approvals").plLabel(10); Image(systemName: "arrow.right").font(Font.pl(size: 10, weight: .bold)) }
                        .foregroundStyle(Color.primary.opacity(0.9))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .plGlass(in: RoundedRectangle(cornerRadius: PLRadius.card, style: .continuous))
        .task {
            guard part == .today else { return }
            runway = try? await Console.get("run/moderation-runway", ApprovalsModel.Runway.self, model: model)
            drip = (try? await Console.q("approvedqueue", [DripPost].self, model: model)) ?? []
        }
    }

    // MARK: captures: tonight's raw captures, and one waiting capture brought back (Gemini's capture-to-canon, Codex's capture return;
    // his picks N10 and N15, 11-14). Keep and release use the same call the moderation deck makes.

    private var captureCard: some View {
        let today = Date.now.formatted(.iso8601.year().month().day())
        let fresh = capture.trail.filter { ($0.created_at ?? "").hasPrefix(today) }
        let back = capture.deck.sorted { ($0.created_at ?? "") < ($1.created_at ?? "") }.first   // the oldest still waiting
        return VStack(alignment: .leading, spacing: 10) {
            Text(ThemeFeed.text("home.card.captures", "Captures")).plHand(20)
            if fresh.isEmpty {
                Text(ThemeFeed.text("home.captures.empty", "Nothing captured today yet.")).font(Font.pl(.callout)).foregroundStyle(.secondary)
            } else {
                Text("Today, \(fresh.count)").plLabel(10).foregroundStyle(.secondary)
                ForEach(fresh.prefix(4)) { r in
                    door("capture") {
                        HStack {
                            Text((r.type ?? "").capitalized).font(Font.pl(.caption).weight(.semibold)).foregroundStyle(PLTone.accent).frame(width: 44, alignment: .leading)
                            Text(r.label).font(Font.pl(.footnote)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(r.promoted_cr ?? r.state.label).font(Font.pl(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if let b = back {
                Divider().overlay(Color.primary.opacity(0.15))
                Text("Still waiting since \(String((b.created_at ?? "").prefix(10)))").plLabel(10).foregroundStyle(.secondary)
                Text(b.label).font(Font.pl(.callout)).lineLimit(3)
                HStack(spacing: 8) {
                    Button("Keep") { Task { await capture.moderate(b, "approve", model: model) } }.buttonStyle(.bordered).tint(PLTone.good)
                    door("capture") { Text("Develop").font(Font.pl(.callout).weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 6).plGlass(in: Capsule()) }
                    Button("Release") { Task { await capture.moderate(b, "reject", model: model) } }.buttonStyle(.bordered).tint(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .plGlass(in: RoundedRectangle(cornerRadius: PLRadius.card, style: .continuous))
        .task { if part == .today && !capture.trailLoaded { await capture.loadTrail(model: model) } }
    }

    // MARK: now (WHOOP's insight line on Mobbin, 11-13): the one thing worth knowing, in a sentence, from the real numbers

    private var nowLine: some View {
        let pool = pc?.pool?.last?.gb
        // the fourth value is where a tap goes (his note 11-14: "The 230 approve at the top: if I click on it, it should take me to where
        // I need to approve"): the approvals list when drafts wait, the founder's list when only requests wait, nothing for the PC lines
        let (text, tint, symbol, target): (String, Color, String, String?) = {
            if let h = house, h.needs > 0 { return ("\(h.needs) need\(h.needs == 1 ? "s" : "") you\(h.approve > 0 ? ", \(h.approve) to approve" : "").", PLTone.bad, "exclamationmark.circle.fill", h.approve > 0 ? "house/approvals" : "house/founder") }
            if let p = pool, p >= 5 { return (String(format: "Kernel pool at %.1f GB: reboot the PC soon.", p), PLTone.bad, "arrow.clockwise.circle.fill", nil) }
            if let h = house, h.approve > 0 { return ("\(h.approve) to approve.", PLTone.warn, "checkmark.seal.fill", "house/approvals") }
            if let p = pool, p >= 3 { return (String(format: "Kernel pool climbing: %.1f GB.", p), PLTone.warn, "square.stack.3d.down.right.fill", nil) }
            if house == nil && pc == nil { return pcFailed ? ("The house and the PC are out of reach: Tailscale may be off.", PLTone.warn, "wifi.exclamationmark", nil) : ("Reading the house and the PC.", Color.secondary, "ellipsis.circle", nil) }
            return ("Systems healthy.", PLTone.good, "checkmark.circle.fill", nil)   // Codex 11-14: never imply the business needs nothing
        }()
        let line = HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(text).plFont(.callout, emphasized: true).lineLimit(2)
            Spacer(minLength: 0)
            if target != nil { Image(systemName: "chevron.right").font(Font.pl(.caption).weight(.bold)).foregroundStyle(.secondary) }
        }
        .padding(14)
        .plGlass(tint: tint.opacity(0.18), in: RoundedRectangle(cornerRadius: PLRadius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        return Group {
            if let target { door(target) { line }.accessibilityHint("Opens the list") } else { line }
        }
    }

    // MARK: practice (the streak tiles of How We Feel and pillowtalk on Mobbin): read from the glance Practice writes

    /// Task Town on the Today page (his note 11-14: "we're missing the town widget"): the Roadmap's counts and where the session is.
    private var townCard: some View {
        let g = SharedState.readTown()
        return door("town") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(ThemeFeed.text("home.card.town", "Task Town")).plHand(20)
                    Spacer()
                    Image(systemName: "arrow.right").font(Font.pl(size: 11, weight: .bold)).foregroundStyle(Color.primary.opacity(0.9))
                }
                if let g {
                    HStack(alignment: .top) {
                        stat("Open", icon: "building.2", "\(g.open)", nil)
                        stat("Done", icon: "checkmark", "\(g.done)", g.done > 0 ? PLStatus.good : nil)
                        stat("On you", icon: "person", "\(g.his)", g.his > 0 ? PLStatus.warn : nil)
                        stat("Blocked", icon: "exclamationmark.octagon", "\(g.blocked)", g.blocked > 0 ? PLStatus.bad : nil)
                    }
                    Text(g.working ? "The session is at \((g.at ?? "work").capitalized)." : "The session is quiet.").plFont(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("Open the town once and its numbers live here.").plFont(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .plGlass(in: RoundedRectangle(cornerRadius: PLRadius.card, style: .continuous))
        }
    }

    @ViewBuilder private var practiceCard: some View {
        if let g = PracticeGlance.read() {
            door("practice") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("The practice").plHand(20)
                        Spacer()
                        Image(systemName: "arrow.right").font(Font.pl(size: 11, weight: .bold)).foregroundStyle(Color.primary.opacity(0.9))
                    }
                    HStack(alignment: .top) {
                        stat("This month", icon: "flame", "\(g.monthDays)", g.monthDays > 0 ? PLStatus.good : nil)
                        stat("This week", icon: "calendar", "\(g.weekDays)/7", nil)
                        stat("Morning", icon: "sunrise", g.morning ? "Done" : "Open", g.morning ? PLStatus.good : PLStatus.warn)
                        stat("Evening", icon: "moon.stars", g.evening ? "Done" : "Open", g.evening ? PLStatus.good : nil)
                    }
                    if let line = g.line { Text(line).plHand(16).foregroundStyle(.primary).lineLimit(3) }
                    // the record (his ruling 11-14, both reviews): every day practised is a mark that stays; nothing here can go down
                    if g.totalDays > 0 { practiceField(g.totalDays) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .plGlass(in: RoundedRectangle(cornerRadius: PLRadius.card, style: .continuous))
            }
        }
    }

    private func practiceField(_ days: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Canvas { ctx, size in
                let mark = ctx.resolve(Image("PLIcons/pl-mark").renderingMode(.template))
                var m = mark; m.shading = .color(PLTone.accent.opacity(0.85))
                let cell: CGFloat = 9, cols = max(1, Int(size.width / cell))
                for i in 0..<min(days, 1200) {
                    let r = CGRect(x: CGFloat(i % cols) * cell, y: CGFloat(i / cols) * cell, width: cell - 2, height: cell - 2)
                    ctx.draw(m, in: r)
                }
            }
            .frame(height: CGFloat((min(days, 1200) + 33) / 34) * 9)
            Text("\(days) days practised, each one kept").font(Font.pl(.caption2)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(days) days practised")
    }

    // MARK: ask (Bevel's "Ask anything" bar on Mobbin): one tap from the dashboard to the Oracle

    private var askBar: some View {
        door("glyphbot/ask") {
            HStack(spacing: 10) {
                Image(systemName: "sparkle").foregroundStyle(Color.primary)
                Text(ThemeFeed.text("home.ask", "Ask GlyphBot anything")).foregroundStyle(Color.primary.opacity(0.85))
                Spacer()
                Image(systemName: "arrow.up.circle.fill").font(Font.pl(.title3)).foregroundStyle(Color.primary)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .plGlass(interactive: true, in: Capsule())
        }
    }

    // MARK: the PC

    private var pcCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(ThemeFeed.text("home.card.pc", "The PC")).plHand(20)
                Image(systemName: "display").font(Font.pl(.caption)).foregroundStyle(.secondary).accessibilityHidden(true)   // shows the card opens Remote Desktop
                // uptime moved here from its own tile (12-10): nine tiles fill three rows, no lone tile at the bottom
                if let u = pc?.uptime_h { Text("up " + (u >= 48 ? "\(Int(u / 24)) d" : "\(Int(u)) h")).font(Font.pl(.caption2)).foregroundStyle(.secondary) }
                Spacer()
                if let at = pc?.thermal?.last?.date {
                    // the PC logs every 5 minutes: a reading over 10 minutes old is late, over 30 means the logger has stopped
                    let fresh = PLStatus.higherIsWorse(Date.now.timeIntervalSince(at) / 60, warn: 10, bad: 30)
                    Text(at, style: .relative).font(Font.pl(.caption2).monospacedDigit()).foregroundStyle(fresh.tone) + Text(" ago").font(Font.pl(.caption2)).foregroundStyle(fresh.tone)
                }
            }
            if let last = pc?.thermal?.last {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 10) {
                    // every threshold below is what the number means on this PC: the chassis heat (throttling starts near 85), the CPU's load at this
                    // instant, free RAM (under 2 GB it pages to disk), free disk. Uptime has no good or bad of its own: the kernel pool is its signal.
                    stat("Heat", icon: "thermometer.medium", "\(last.temp_c)°", Double(last.temp_c).map { PLStatus.higherIsWorse($0, warn: 70, bad: 85) })
                    stat("CPU", icon: "cpu", "\(last.cpu_pct)%", Double(last.cpu_pct).map { PLStatus.higherIsWorse($0, warn: 70, bad: 90) })
                    stat("Free RAM", icon: "memorychip", "\(last.free_ram_gb) GB", Double(last.free_ram_gb).map { PLStatus.lowerIsWorse($0, warn: 4, bad: 2) })
                    stat("Disk free", icon: "internaldrive", pc?.disk_free_gb.map { "\(Int($0)) GB" } ?? "·", (pc?.disk_free_gb).map { PLStatus.lowerIsWorse($0, warn: 80, bad: 30) })
                    // battery only matters while unplugged; plugged in it carries no good or bad
                    stat(last.on_ac == "True" ? "Plugged in" : "On battery", icon: last.on_ac == "True" ? "battery.100percent.bolt" : "battery.50percent", "\(last.battery_pct)%",
                         last.on_ac == "True" ? nil : Double(last.battery_pct).map { PLStatus.lowerIsWorse($0, warn: 30, bad: 15) })
                    // percent of the chip's base speed: over 100 is boost; low while busy means it is slowing itself down
                    stat("CPU speed", icon: "speedometer", "\(last.clock_pct)%", (Double(last.clock_pct) ?? 100) < 70 && (Double(last.cpu_pct) ?? 0) > 50 ? PLStatus.warn : nil)
                    // Wi-Fi before Graphics (his ask 12-10): the tinted tiles stack in the first column instead of one sitting mid-row
                    if let w = pc?.wifi_pct { stat("Wi-Fi", icon: "wifi", "\(w)%", PLStatus.lowerIsWorse(Double(w), warn: 50, bad: 30)) }
                    if let g = pc?.gpu_pct { stat("Graphics", icon: "cube", "\(g)%", nil) }   // busy graphics is what a game should do: no tint
                    // kernel pool: grows with file activity and only a reboot clears it; amber at 3 GB, red (reboot) at 5 GB (his ask 11-13)
                    if let k = pc?.pool?.last {
                        stat("Kernel pool", icon: "square.stack.3d.down.right", String(format: "%.1f GB", k.gb), PLStatus.higherIsWorse(k.gb, warn: 3, bad: 5))
                    }
                }
                driveCard
                if let rows = pc?.thermal, rows.count > 2 {
                    Chart(rows) { r in
                        LineMark(x: .value("Time", r.date), y: .value("Heat", Double(r.temp_c) ?? 0), series: .value("", "Heat")).foregroundStyle(PLTone.accent)
                        LineMark(x: .value("Time", r.date), y: .value("CPU", Double(r.cpu_pct) ?? 0), series: .value("", "CPU")).foregroundStyle(.secondary)
                    }
                    .chartXAxis(.hidden).chartYAxis(.hidden)
                    .frame(height: 54)
                    .accessibilityLabel("Heat and CPU over the last two hours")
                }
                if let n = pc?.sessions { Label("\(n) Claude session\(n == 1 ? "" : "s") on the bus", systemImage: "terminal").font(Font.pl(.caption)).foregroundStyle(.secondary) }
            } else if pcFailed {
                Text("The PC did not answer. It may be asleep, or off the tailnet.").font(Font.pl(.callout)).foregroundStyle(.secondary)
            } else {
                PLLoader().frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)   // full width whatever the text (11-13: a short line shrank the card)
        .padding(14)
        .plGlass(in: RoundedRectangle(cornerRadius: PLRadius.card, style: .continuous))
    }

    // MARK: the Cyberdeck (his R1's Linux, 11-28)

    private var cyberdeckCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(ThemeFeed.text("home.card.r1", "Cyberdeck")).plHand(20)
                Text("r1_linux").font(Font.pl(.caption2, design: .monospaced)).foregroundStyle(.secondary)
                Spacer()
                if let at = pc?.r1?.read_at.flatMap({ ISO8601DateFormatter().date(from: $0) }) {
                    Text(at, style: .relative).font(Font.pl(.caption2).monospacedDigit()).foregroundStyle(.secondary) + Text(" ago").font(Font.pl(.caption2)).foregroundStyle(.secondary)
                }
            }
            if let r = pc?.r1, r.error == nil {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 10) {
                    stat("Heat", icon: "thermometer.medium", r.temp_c.map { String(format: "%.0f°", $0) } ?? "·", r.temp_c.map { PLStatus.higherIsWorse($0, warn: 45, bad: 55) })
                    stat("CPU", icon: "cpu", r.cpu_pct.map { "\($0)%" } ?? "·", r.cpu_pct.map { PLStatus.higherIsWorse(Double($0), warn: 70, bad: 90) })
                    stat("Free RAM", icon: "memorychip", r.free_ram_gb.map { f in r.total_ram_gb.map { String(format: "%.1f of %.0f GB", f, $0) } ?? String(format: "%.1f GB", f) } ?? "·", r.free_ram_gb.map { PLStatus.lowerIsWorse($0, warn: 1, bad: 0.5) })
                    stat("Disk free", icon: "internaldrive", r.disk_free_gb.map { "\(Int($0)) GB" } ?? "·", r.disk_free_gb.map { PLStatus.lowerIsWorse($0, warn: 10, bad: 3) })
                    stat("Up", icon: "clock", r.uptime_h.map { $0 >= 48 ? "\(Int($0 / 24)) d" : "\(Int($0)) h" } ?? "·", nil)
                    stat("Battery", icon: "battery.75percent", r.battery_pct.map { "\($0)%" } ?? "·", r.battery_pct.map { PLStatus.lowerIsWorse(Double($0), warn: 30, bad: 15) })
                }
            } else if let e = pc?.r1?.error {
                Text("\(e). It may be off, asleep, or off the tailnet.").font(Font.pl(.callout)).foregroundStyle(.secondary)
            } else if pcFailed {
                Text("The PC did not answer, so the R1 could not be read.").font(Font.pl(.callout)).foregroundStyle(.secondary)
            } else {
                PLLoader().frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .plGlass(in: RoundedRectangle(cornerRadius: PLRadius.card, style: .continuous))
    }

    // MARK: the house

    private var houseCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ThemeFeed.text("home.card.house", "The house")).plHand(20)
            if let h = house {
                HStack(alignment: .top) {
                    door("house/founder") { stat("Needs you", icon: "exclamationmark.circle", "\(h.needs)", PLStatus.waiting(h.needs, whenAny: .bad)) }   // a tap opens what needs him (his note 11-13)
                    door("house/approvals") { stat("Approve", icon: "checkmark.seal", "\(h.approve)", PLStatus.waiting(h.approve)) }   // drafts waiting on his tap: none is clear, any is amber
                    stat("In the drip", icon: "drop", "\(h.queued)", nil)
                    stat("Standing", icon: "chart.bar", "\(h.standing)", nil)
                }
                Text("\(h.week) drafts made this week").font(Font.pl(.caption)).foregroundStyle(.secondary)
            } else {
                Text("Not read yet. PLOS opens with the full console.").font(Font.pl(.callout)).foregroundStyle(.secondary)
            }
            door("house") {   // the card's foot opens the whole room, like a widget's "see trends" (11-13)
                HStack(spacing: 4) { Text("Open the house").plLabel(10); Image(systemName: "arrow.right").font(Font.pl(size: 10, weight: .bold)) }
                    .foregroundStyle(Color.primary.opacity(0.9)).padding(.top, 2)   // white on the Today page: the key colour is the wallpaper's own (11-13)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)   // full width whatever the text (11-13: a short line shrank the card)
        .padding(14)
        .plGlass(in: RoundedRectangle(cornerRadius: PLRadius.card, style: .continuous))
    }

    @Environment(\.openURL) private var openURL
    private func door<V: View>(_ path: String, @ViewBuilder _ content: () -> V) -> some View {
        Button { if let u = URL(string: "pldev://section/" + path) { openURL(u) } } label: { content().contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    /// A tile the way the tile dashboards draw one (How We Feel, Bevel on Mobbin, 11-13): the icon, the number, the word. A known
    /// good or bad (his note 11-14) tints the number, washes the tile and hints the name; no level, no tint.
    // MARK: PL DRIVE (S352, his ask 11-22, OI-073): replaces the Drive tile. Every problem by name; red when unplugged, a folder failed,
    // a copy was cut off partway, or 15 days pass with no good run; amber at 8 days.
    private var driveCard: some View {
        let days = pc?.drive_days, failed = pc?.drive_failed ?? [], cut = pc?.drive_cut == true, up = pc?.drive_up != false
        let level: PLStatus = (!up || cut || !failed.isEmpty || pc?.drive_ok == false || days == nil) ? .bad : PLStatus.higherIsWorse(Double(days ?? 0), warn: 8, bad: 15)
        var problems: [String] = []
        if !up { problems.append("Not plugged in. Plug in the PL DRIVE; the next refresh copies everything since.") }
        if cut { problems.append("The last copy started but never finished (cut off partway).") }
        problems += failed.map { "Failed: \($0)" }
        if days == nil { problems.append("No refresh has ever finished on this PC.") }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "externaldrive").foregroundStyle(level.tone)
                Text("PL DRIVE").plLabel(11).plStatusName(level)
                Spacer()
                Text(days.map { $0 == 0 ? "last run today" : "last run \($0) d ago" } ?? "never run").font(Font.pl(.caption).monospacedDigit()).foregroundStyle(level.tone)
            }
            if problems.isEmpty {
                Text("Plugged in. Every folder copied on the last run.").font(Font.pl(.caption)).foregroundStyle(.secondary)
            } else {
                ForEach(problems, id: \.self) { Text($0).font(Font.pl(.caption)).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .plStatusTile(level)
        .accessibilityElement(children: .combine)
    }

    private func stat(_ name: String, icon: String, _ value: String, _ level: PLStatus?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Image(systemName: icon).font(Font.pl(size: 13, weight: .semibold)).foregroundStyle(level?.tone ?? PLTone.accent).frame(height: 16)
            Text(value).font(Font.pl(.title3, design: .monospaced).weight(.semibold)).monospacedDigit().plStatusValue(level)
                .lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            Text(name).plLabel(10).plStatusName(level).lineLimit(1).minimumScaleFactor(0.6)   // "Standing" kept its g on one line (11-13)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 6)   // every tile the same box (his ask 12-10: bare and tinted tiles side by side read as broken)
        .background { if level == nil { RoundedRectangle(cornerRadius: PLRadius.row, style: .continuous).fill(Color.primary.opacity(0.06)) } }
        .plStatusTile(level)
        .accessibilityElement(children: .combine)
        .accessibilityValue(level.map { $0 == .good ? "fine" : $0 == .warn ? "watch" : "needs you" } ?? "")
    }

    // MARK: reads

    private func load() async {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "simDemo") { demoFixtures(); return }   // the screenshots workflow has no key: fixed numbers, one of each level
        #endif
        async let p: Void = loadPC()
        async let h: Void = loadHouse()
        _ = await (p, h)
    }

    #if targetEnvironment(simulator)
    /// Simulator only, never in a device build: numbers that show every level (green, amber, red) so the tints can be looked at in a screenshot.
    private func demoFixtures() {
        let now = ISO8601DateFormatter().string(from: .now.addingTimeInterval(-4 * 60))
        func r(_ t: Int, _ cpu: Int, _ ram: Double, _ at: String) -> PCStats.Reading { .init(time: at, temp_c: "\(t)", cpu_pct: "\(cpu)", clock_pct: "100", free_ram_gb: String(ram), battery_pct: "100", on_ac: "True") }
        var rows: [PCStats.Reading] = []
        for i in 0..<12 { rows.append(r(60 + i * 2, 40 + (i % 5) * 9, 5.2 - Double(i) * 0.15, ISO8601DateFormatter().string(from: .now.addingTimeInterval(Double(-(60 - i * 5)) * 60)))) }
        rows.append(r(78, 93, 1.6, now))
        pc = PCStats(thermal: rows, disk_free_gb: 412, disk_total_gb: 953, uptime_h: 61, sessions: 3, pool: [.init(time: now, nonpaged_mb: 1800, paged_mb: 1700)], drive_up: true, drive_days: 3, drive_at: nil, drive_ok: false, drive_failed: ["PL WIP/Vault: FAILED (robocopy exit 8)"], drive_cut: false)
        house = HouseGlanceNumbers(needs: 0, approve: 230, standing: 71, queued: 38, week: 142)
        pcFailed = false
    }
    #endif

    // MARK: Game Mode (S367, his ask 12-08: "Add a game mode on to pl dev PC Card")

    private var gameModeButton: some View {
        let on = pc?.game_mode == true
        return VStack(alignment: .leading, spacing: 6) {
            SwiftUI.Button { if on { Task { await setGame(false) } } else { gameAsk = true } } label: {
                Label(gameBusy ? (on ? "Turning Game Mode off" : "Turning Game Mode on") : (on ? "Game Mode is on. Turn it off" : "Game Mode on"),
                      systemImage: gameBusy ? "hourglass" : "gamecontroller.fill")
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent).tint(on ? PLTone.good : .accentColor)
            .disabled(gameBusy || pc == nil)
            if let n = gameNote { Text(n).font(Font.pl(.caption)).foregroundStyle(.secondary) }
        }
        .confirmationDialog("Turn on Game Mode?", isPresented: $gameAsk, titleVisibility: .visible) {
            SwiftUI.Button("Game Mode on") { Task { await setGame(true) } }
            SwiftUI.Button("Not now", role: .cancel) {}
        } message: {
            Text("Closes Chrome, Slack, VSCodium and Phone Link on the PC, and pauses the board. PL Call stays up. Turn it off here or with Game Mode Off on the desktop.")
        }
    }

    private func setGame(_ on: Bool) async {
        guard let http = model.http, let key = model.config?.key("call"), !key.isEmpty else { gameNote = "This phone has no PL Call key. Add it in Settings, Keys."; return }
        struct Answer: Decodable { let ok: Bool?; let on: Bool?; let said: [String]?; let error: String? }
        gameBusy = true; gameNote = nil
        defer { gameBusy = false }
        do {
            // never retried: a second run would close apps again
            let d = try await http.send(RequestPlan(origin: "call", method: "POST", path: "gamemode", query: ["on": on ? "1" : "0"]),
                                        idempotent: false, extraHeaders: ["X-Call-Key": key], timeout: 160, cache: false)
            let a = try JSONDecoder().decode(Answer.self, from: d)
            gameNote = a.ok == true ? a.said?.last : "The PC did not switch: \(a.said?.last ?? a.error ?? "no reason given")."
            if let o = a.on { pc?.game_mode = o }
        } catch HTTPClient.Failure.http(504) {
            gameNote = "The PC is waiting on an admin prompt. Tap Yes on the PC, or double-click Game Mode On there."
        } catch {
            gameNote = "PL Call did not answer. The PC may be asleep or off Tailscale."
        }
        await loadPC()
    }

    private func loadPC() async {
        guard let http = model.http, let key = model.config?.key("call"), !key.isEmpty else { pcFailed = true; return }
        do {
            let d = try await http.send(RequestPlan(origin: "call", path: "pcstats"), extraHeaders: ["X-Call-Key": key], timeout: 12, cache: false)
            pc = try JSONDecoder().decode(PCStats.self, from: d); pcFailed = false
        } catch { pcFailed = pc == nil }
    }

    private func loadHouse() async {
        guard model.config?.origins["console"] != nil else { return }
        let stats = try? await Console.q("draftstats", HouseModel.DraftStats.self, model: model)
        let standing = await HouseModel.standingRead(model: model)
        let counts = try? await Console.q("counts", HouseModel.Counts.self, model: model)
        var h = HouseGlanceNumbers()
        h.approve = stats?.pending ?? 0; h.queued = stats?.queued ?? 0; h.week = stats?.week_total ?? 0
        h.standing = standing?.total ?? 0
        h.needs = (counts?.desiresPending ?? 0) + (counts?.captures ?? 0)
        if stats != nil || standing != nil { house = h }
    }
}


/// Status as one strip on Home (his mockup 11-13: the Status tile crossed out, its checks shown in a row): a green check for each
/// address that answers, red for one that does not, and a gold check for each key that is set. Tap it for the full Status screen.
struct HomeStatusStrip: View {
    let model: AppModel
    private var state: StatusModel { StatusSection.state }
    /// The strip's wash: green while every address answers, red when one does not, none until the first check is back.
    private var stripTone: Color? { state.checkedAt == nil ? nil : state.downCount == 0 ? PLTone.good : PLTone.bad }

    var body: some View {
        let origins = model.config?.origins.keys.sorted() ?? []
        let keys = (model.config?.keys ?? [:]).sorted { $0.key < $1.key }
        NavigationLink { StatusSection.makeRoot(model: model) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Status").plHand(18)
                    Spacer()
                    let down = state.downCount
                    Text(state.checkedAt == nil ? "checking" : down == 0 ? "all answering" : "\(down) not answering")
                        .plLabel(10).foregroundStyle(down == 0 ? PLTone.good : PLTone.bad)
                }
                // a signal per address and a key per key (his note 11-13: checkmarks said nothing about what they were)
                HStack(spacing: 8) {
                    Image(systemName: "antenna.radiowaves.left.and.right").font(Font.pl(size: 12, weight: .semibold)).foregroundStyle(.secondary).frame(width: 18)
                    FlowRow {
                        ForEach(origins, id: \.self) { name in mark(reach: state.reach[name]).accessibilityLabel("\(name): \(label(state.reach[name]))") }
                    }
                }
                HStack(spacing: 8) {
                    Image(systemName: "key.horizontal").font(Font.pl(size: 12, weight: .semibold)).foregroundStyle(.secondary).frame(width: 18)
                    FlowRow {
                        ForEach(keys, id: \.key) { k in
                            Image(systemName: k.value.isEmpty ? "key.slash" : "key.fill")
                                .font(Font.pl(size: 17)).foregroundStyle(k.value.isEmpty ? Color.secondary : Color(hex: 0xc9a84c))
                                .accessibilityLabel("\(k.key) key \(k.value.isEmpty ? "not set" : "set")")
                        }
                    }
                }
            }
            .padding(14)
            .plGlass(tint: stripTone.map { $0.opacity(0.14) }, in: RoundedRectangle(cornerRadius: PLRadius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .task { if state.checkedAt == nil { await state.check(model: model) } }
    }

    private func mark(reach: OriginReach?) -> some View {
        let (symbol, tint): (String, Color) = {
            switch reach { case .up?: return ("cellularbars", PLTone.good); case .down?: return ("antenna.radiowaves.left.and.right.slash", PLTone.bad); default: return ("cellularbars", Color.secondary) }
        }()
        return Image(systemName: symbol).font(Font.pl(size: 18)).foregroundStyle(tint)
    }

    private func label(_ r: OriginReach?) -> String {
        switch r { case .up?: return "answering"; case .down(let why)?: return "not answering, \(why)"; default: return "not asked yet" }
    }
}

/// Wraps its marks onto as many lines as they need.
struct FlowRow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 320; var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for v in subviews { let s = v.sizeThatFits(.unspecified); if x + s.width > w, x > 0 { x = 0; y += line + spacing; line = 0 }; x += s.width + spacing; line = max(line, s.height) }
        return CGSize(width: w, height: y + line)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, line: CGFloat = 0
        for v in subviews { let s = v.sizeThatFits(.unspecified); if x + s.width > b.maxX, x > b.minX { x = b.minX; y += line + spacing; line = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: .unspecified); x += s.width + spacing; line = max(line, s.height) }
    }
}
