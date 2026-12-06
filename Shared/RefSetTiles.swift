import AppIntents
import SwiftUI
import WidgetKit

// The reference set (S365, his flight-widget reference 12-05, spec vault Plans/SPEC — COMPARE LOOP (S365).md):
// the reference's layout, sizes and type 1:1, in the house colours (obsidian gold, Design Kit tokens.css) and Jost
// (his rule: never Apple's fonts). Shared by the widgets and the simulator renderer, so the compare loop measures what ships.

enum RefSet {
    static let ground = Color(red: 0x0e / 255, green: 0x0c / 255, blue: 0x08 / 255)       // --pl-obsidian
    static let groundTop = Color(red: 0x22 / 255, green: 0x1e / 255, blue: 0x17 / 255)    // the reference's lighter top edge, warmed
    static let text = Color(red: 0xef / 255, green: 0xe9 / 255, blue: 0xdc / 255)         // --pl-pal-obsidian-gold-text
    static let gold = Color(red: 0xc9 / 255, green: 0xa8 / 255, blue: 0x4c / 255)         // --pl-gold
    static let goldDim = Color(red: 0x8a / 255, green: 0x72 / 255, blue: 0x35 / 255)      // --pl-gold-dim
    static let muted = text.opacity(0.55)
    static let seat = Color(red: 0x3a / 255, green: 0x35 / 255, blue: 0x2c / 255)   // stands ~39 levels above the card, as the reference's seats do (round 3)
    static let pad: CGFloat = 17   // measured on the reference: 18-19 px at 1.094 px a point

    static func jost(_ size: CGFloat, _ weight: Int = 400) -> Font {
        .custom(weight >= 700 ? "Jost-Bold" : weight >= 600 ? "Jost-Semi" : weight >= 500 ? "Jost-Medium" : "Jost-Book", size: size)
    }

    static var backdrop: some View { LinearGradient(colors: [groundTop, ground], startPoint: .top, endPoint: .bottom) }

    /// The reference's red airline chip, in gold.
    static func chip(_ s: String) -> some View {
        Text(s).font(jost(11, 600)).foregroundStyle(ground).padding(.horizontal, 6).padding(.vertical, 0)   // 16 pt tall, the reference's logo (round 1)
            .background(gold, in: RoundedRectangle(cornerRadius: 2))
    }

    static func label(_ s: String) -> some View {
        Text(s.uppercased()).font(jost(11, 500)).tracking(0.6).foregroundStyle(muted)
    }

    /// A value with a small unit after it ("12:45 PM").
    static func value(_ v: String, unit: String? = nil, size: CGFloat = 21) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(v).font(jost(size, 500)).foregroundStyle(text)
            if let unit { Text(unit).font(jost(size * 0.62, 400)).foregroundStyle(muted) }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }

    static func time(_ d: Date?) -> (String, String) {
        guard let d else { return ("--", "") }
        let f = DateFormatter(); f.dateFormat = "h:mm"
        let a = DateFormatter(); a.dateFormat = "a"
        return (f.string(from: d), a.string(from: d))
    }

    static var pieceURL: URL? { SharedState.containerURL?.appendingPathComponent("piece-today.png") }
}

// MARK: - small: today's piece (the reference's "Your flight")

struct RefPieceTile: View {
    let g: PaintGlance?
    var image: Image? = RefPieceTile.stored()

    static func stored() -> Image? {
        guard let u = RefSet.pieceURL, let i = UIImage(contentsOfFile: u.path) else { return nil }
        return Image(uiImage: i)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text("Your piece").font(RefSet.jost(17)).foregroundStyle(RefSet.text).lineLimit(1)   // "Today's piece" truncated beside the chip (compare round 1)
                Spacer(minLength: 4)
                RefSet.chip("Day \(g?.streak ?? 0)")
            }
            ZStack {
                RadialGradient(colors: [RefSet.gold.opacity(0.45), .clear], center: .center, startRadius: 2, endRadius: 44)
                if let image { image.resizable().scaledToFit().frame(maxHeight: 54) }
                else { Image(systemName: "scribble.variable").font(.system(size: 30)).foregroundStyle(RefSet.gold) }
            }
            .frame(maxWidth: .infinity).frame(height: 66).padding(.top, 4)
            Spacer(minLength: 0)
            RefSet.label("Last mark")
            HStack(alignment: .firstTextBaseline) {
                let t = RefSet.time(g?.lastAt)
                RefSet.value(t.0, unit: t.1, size: 18)   // the reference's value row is 13 pt of ink (round 3)
                Spacer(minLength: 4)
                RefSet.value("\(g?.works ?? 0)", size: 18)
            }
        }
        .padding([.horizontal, .top], RefSet.pad).padding(.bottom, RefSet.pad - 5)   // Jost's descender space: the reference's values sit 21 pt off the bottom edge (round 1)
    }
}

// MARK: - small: the month (the reference's seat map)

struct RefMonthTile: View {
    let g: PaintGlance?
    var today = Calendar.current.component(.day, from: .now)
    var daysInMonth = Calendar.current.range(of: .day, in: .month, for: .now)?.count ?? 31

    var body: some View {
        let marked = Set(g?.marked ?? [])
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("This month").font(RefSet.jost(17)).foregroundStyle(RefSet.text).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "paintbrush.pointed.fill").font(.system(size: 16)).foregroundStyle(RefSet.text)
            }
            .padding(.horizontal, RefSet.pad).padding(.top, RefSet.pad - 3)
            Spacer(minLength: 0)
            // 4 rows of 8 in groups of 2 | 4 | 2, the outer groups cut by the edge as in the reference
            VStack(spacing: 6) {   // the reference's 18 pt row pitch (round 1)
                ForEach(0..<4, id: \.self) { r in
                    HStack(spacing: 14) {
                        ForEach([0..<2, 2..<6, 6..<8], id: \.lowerBound) { cols in
                            HStack(spacing: 3) {
                                ForEach(cols, id: \.self) { c in
                                    let day = r * 8 + c + 1
                                    UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 6)
                                        .fill(day == today ? RefSet.gold : day > daysInMonth ? .clear : marked.contains(day) ? RefSet.goldDim : RefSet.seat)
                                        .frame(width: 13, height: 12)
                                }
                            }
                        }
                    }
                }
            }
            .frame(width: 170, height: 66).clipped()
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline) {
                RefSet.value("\(g?.monthDays ?? 0)", size: 21)
                Spacer(minLength: 4)
                Text("days marked").font(RefSet.jost(13)).foregroundStyle(RefSet.muted)
            }
            .padding(.horizontal, RefSet.pad).padding(.bottom, RefSet.pad)
        }
    }
}

// MARK: - medium: approve or deny (the reference's boarding pass)

struct RefApproveTile: View {
    let g: AppleGlance?

    var body: some View {
        let g = g ?? AppleGlance()
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                RefSet.chip("Drafts")
                Text("\(g.draftCount) waiting").font(RefSet.jost(17)).foregroundStyle(RefSet.text)
                Spacer(minLength: 4)
                Image(systemName: "paperplane.fill").font(.system(size: 15)).foregroundStyle(RefSet.text)
                Text((g.draftPlatform ?? "queue").capitalized).font(RefSet.jost(17)).foregroundStyle(g.draftID == nil ? RefSet.muted : RefSet.text).lineLimit(1)
            }
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 0)
                    RefSet.label("On top")
                    Text(g.draftCaption ?? "Nothing waits for your word.")
                        .font(RefSet.jost(15)).foregroundStyle(g.draftCaption == nil ? RefSet.muted : RefSet.text).lineLimit(2).padding(.top, 2)
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 2) { RefSet.label("Platform"); Text((g.draftPlatform ?? "-").capitalized).font(RefSet.jost(17)).foregroundStyle(RefSet.text) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) { RefSet.label("Queued"); Text("\(g.queued)").font(RefSet.jost(17)).foregroundStyle(RefSet.text) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                // where the reference keeps its QR code: the two decisions, each a full-width thumb target
                VStack(spacing: 6) {
                    if let id = g.draftID {
                        Button(intent: ApproveDraftIntent(draft: id)) { decision("Approve", "checkmark", filled: true) }.buttonStyle(.plain)
                            .accessibilityLabel("Approve this draft")
                        Button(intent: DenyDraftIntent(draft: id)) { decision("Deny", "xmark", filled: false) }.buttonStyle(.plain)
                            .accessibilityLabel("Deny this draft")
                    } else {
                        Image(systemName: "checkmark.seal").font(.system(size: 34)).foregroundStyle(RefSet.goldDim)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(width: 102, height: 102)
            }
            .padding(.top, 8)
        }
        .padding(RefSet.pad)
    }

    private func decision(_ s: String, _ icon: String, filled: Bool) -> some View {
        Label(s, systemImage: icon).font(RefSet.jost(15, 600))
            .foregroundStyle(filled ? RefSet.ground : RefSet.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(filled ? RefSet.gold : RefSet.seat, in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - large: waiting on you (the reference's "Gates Open", grown)

struct RefWaitingTile: View {
    let g: CaptureGlance?

    var body: some View {
        let g = g ?? CaptureGlance(drafts: 0, pins: 0, tasks: 0, shiftOpen: 0, captures: 0, queued: 0, lastLabel: nil, updatedAt: .now)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Waiting on you").font(RefSet.jost(17)).foregroundStyle(RefSet.text)
                Spacer()
                Image(systemName: g.owed == 0 ? "lock.open.fill" : "lock.fill").font(.system(size: 17)).foregroundStyle(RefSet.text)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                RefSet.chip("PL")
                Text("\(g.owed)").font(RefSet.jost(28, 500)).foregroundStyle(RefSet.text)
            }
            .padding(.top, 14)
            Text(g.owed == 0 ? "Nothing waits on you." : "Things that need your word across the house.")
                .font(RefSet.jost(15)).foregroundStyle(RefSet.muted).padding(.top, 8)
            Spacer(minLength: 10)
            VStack(spacing: 0) {
                row("Drafts", g.drafts, "pldev://section/house/approvals")
                row("Pins", g.pins, "pldev://section/house/approvals")
                row("Tasks", g.tasks, "pldev://section/house/founder")
                row("Shift", g.shiftOpen, "pldev://section/house")
                row("Captures", g.captures, "pldev://section/capture")
            }
            Spacer(minLength: 10)
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "square.and.pencil").font(.system(size: 15)).foregroundStyle(RefSet.text)
                Text(g.lastLabel ?? "Capture a thought").font(RefSet.jost(17)).foregroundStyle(RefSet.text).lineLimit(1)
                Spacer(minLength: 4)
                let t = RefSet.time(g.updatedAt)
                RefSet.value(t.0, unit: t.1, size: 17)
            }
        }
        .padding(RefSet.pad)
    }

    private func row(_ name: String, _ n: Int, _ link: String) -> some View {
        Link(destination: URL(string: link)!) {
            HStack {
                Text(name).font(RefSet.jost(15)).foregroundStyle(n == 0 ? RefSet.muted : RefSet.text)
                Spacer()
                Text("\(n)").font(RefSet.jost(17, 500)).monospacedDigit().foregroundStyle(n == 0 ? RefSet.muted : RefSet.gold)
            }
            .padding(.vertical, 6)
            .overlay(alignment: .bottom) { Rectangle().fill(RefSet.text.opacity(0.08)).frame(height: 1) }
        }
    }
}

// MARK: - the year's pace and the next drop (from pl-cron api/widget/performance, sums only; the lines come from the server)

struct RefMoneyGlance: Codable, Equatable, Sendable {
    var ytd: Double
    var month: Double
    var ordersYTD: Int
    var lineAmount: Double?
    var lineLabel: String?
    var dropAt: Date?
    var dropWeek: Int?
    var dropProducts: [String] = []
    var updatedAt: Date

    /// The year's total at this rate, the same sum as the board's daily-numbers feed (ytd / day of year * 365).
    func pace(on d: Date = .now) -> Double {
        let day = Double(Calendar.current.ordinality(of: .day, in: .year, for: d) ?? 1)
        return ytd / max(day, 1) * 365
    }
}

extension SharedState {
    static func writeRefMoney(_ g: RefMoneyGlance) {
        guard let id = groupID, let store = UserDefaults(suiteName: id), let data = try? JSONEncoder().encode(g) else { return }
        var before = readRefMoney()
        before?.updatedAt = g.updatedAt
        store.set(data, forKey: "refMoney")
        if before != g { ["com.psychedluxuries.dev.ref.drop", "com.psychedluxuries.dev.ref.pace"].forEach { WidgetCenter.shared.reloadTimelines(ofKind: $0) } }
    }

    static func readRefMoney() -> RefMoneyGlance? {
        guard let id = groupID, let data = UserDefaults(suiteName: id)?.data(forKey: "refMoney") else { return nil }
        return try? JSONDecoder().decode(RefMoneyGlance.self, from: data)
    }
}

extension RefSet {
    static func money(_ v: Double) -> String {
        v >= 1000 ? "$" + (v / 1000).formatted(.number.precision(.fractionLength(v >= 10000 ? 0 : 1))) + "k" : "$" + v.formatted(.number.precision(.fractionLength(v.rounded() == v ? 0 : 2)))
    }

    /// "5d 17h" until a date, "now" once it has passed.
    static func until(_ d: Date?, from now: Date = .now) -> String {
        guard let d, d > now else { return "now" }
        let m = Int(d.timeIntervalSince(now) / 60), days = m / 1440, h = (m % 1440) / 60
        return days > 0 ? "\(days)d \(h)h" : h > 0 ? "\(h)h \(m % 60)m" : "\(m)m"
    }
}

// MARK: - medium: the drop (the reference's route card)

struct RefDropTile: View {
    let g: RefMoneyGlance?
    var now = Date.now

    var body: some View {
        let at = g?.dropAt
        let t = RefSet.time(at)
        let day = at.map { d -> String in
            let f = DateFormatter(); f.dateFormat = "EEE"
            return Calendar.current.isDateInTomorrow(d) ? "Tomorrow" : Calendar.current.isDateInToday(d) ? "Today" : f.string(from: d)
        } ?? "No drop set"
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                RefSet.label(at == nil ? "Drop: not set" : "Drop: \(day) \(t.0) \(t.1)")
                Spacer()
                RefSet.label(g?.dropWeek.map { "Week \($0)" } ?? "")
            }
            HStack(alignment: .center, spacing: 8) {
                Text("STUDIO").font(RefSet.jost(28, 600)).foregroundStyle(RefSet.text).fixedSize()   // the words keep their width; the dashed lines give way (round 2)
                Circle().fill(RefSet.text).frame(width: 4, height: 4)
                Line().stroke(RefSet.muted, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1)
                Image(systemName: "hanger").font(.system(size: 18, weight: .semibold)).foregroundStyle(RefSet.text)
                Line().stroke(RefSet.muted, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1)
                Circle().fill(RefSet.text).frame(width: 4, height: 4)
                Text("SHOP").font(RefSet.jost(28, 600)).foregroundStyle(RefSet.text).fixedSize()   // the words keep their width; the dashed lines give way (round 2)
            }
            .padding(.top, 4)
            HStack {
                RefSet.label("\(g?.dropProducts.count ?? 0) pieces")
                Spacer()
                RefSet.label("psychedluxuries.com")
            }
            ZStack {
                Rectangle().fill(RefSet.text.opacity(0.12)).frame(height: 1)
                HStack(spacing: 0) {
                    Text(RefSet.until(at, from: now)).font(RefSet.jost(17, 500)).padding(.horizontal, 12)
                    Rectangle().fill(RefSet.ground.opacity(0.3)).frame(width: 1, height: 18)
                    Text(g?.dropProducts.first ?? "Shop").font(RefSet.jost(17, 500)).lineLimit(1).padding(.horizontal, 12)
                }
                .foregroundStyle(RefSet.ground)
                .frame(height: 32)
                .background(RefSet.gold, in: RoundedRectangle(cornerRadius: 9))
            }
            .padding(.top, 10)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(day).font(RefSet.jost(17)).foregroundStyle(RefSet.text)
                Spacer()
                RefSet.value(t.0, unit: t.1, size: 17)
                Text("PT").font(RefSet.jost(17)).foregroundStyle(RefSet.text)
            }
        }
        .padding(RefSet.pad)
    }

    private struct Line: Shape {
        func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: 0, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
    }
}

// MARK: - large: the year's pace (the reference's price alert, grown)

struct RefPaceTile: View {
    let g: RefMoneyGlance?

    var body: some View {
        let ytd = g?.ytd ?? 0, pace = g?.pace() ?? 0, line = g?.lineAmount ?? 0
        let share = line > 0 ? pace / line * 100 : 0
        VStack(alignment: .leading, spacing: 0) {
            Text("Year pace").font(RefSet.jost(17)).foregroundStyle(RefSet.text)
            HStack(spacing: 12) {
                Text(RefSet.money(ytd)).font(RefSet.jost(28, 600)).foregroundStyle(RefSet.text)
                Image(systemName: "arrow.right").font(.system(size: 18, weight: .semibold)).foregroundStyle(RefSet.muted)
                Text(line > 0 ? RefSet.money(line) : "-").font(RefSet.jost(28, 600)).foregroundStyle(RefSet.text)
            }
            .padding(.top, 14)
            Image(systemName: "triangle.fill").font(.system(size: 9)).foregroundStyle(RefSet.gold).padding(.top, 14)
            Text(share.formatted(.number.precision(.significantDigits(1...2))) + "%").font(RefSet.jost(17, 500)).foregroundStyle(RefSet.gold).padding(.top, 2)
            Text(g?.lineLabel ?? "Toward the line").font(RefSet.jost(13)).foregroundStyle(RefSet.muted).padding(.top, 2)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(RefSet.seat)
                    Capsule().fill(RefSet.gold).frame(width: max(4, geo.size.width * min(share / 100, 1)))
                }
            }
            .frame(height: 6).padding(.top, 12)
            Spacer(minLength: 12)
            VStack(spacing: 0) {
                row("This month", RefSet.money(g?.month ?? 0))
                row("Orders this year", "\(g?.ordersYTD ?? 0)")
            }
            Spacer(minLength: 12)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(RefSet.money(pace)).font(RefSet.jost(21, 500)).foregroundStyle(RefSet.text)
                Text("a year at this pace").font(RefSet.jost(13)).foregroundStyle(RefSet.muted)
            }
        }
        .padding(RefSet.pad)
    }

    private func row(_ name: String, _ v: String) -> some View {
        HStack {
            Text(name).font(RefSet.jost(15)).foregroundStyle(RefSet.text)
            Spacer()
            Text(v).font(RefSet.jost(17, 500)).monospacedDigit().foregroundStyle(RefSet.text)
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) { Rectangle().fill(RefSet.text.opacity(0.08)).frame(height: 1) }
    }
}

// MARK: - StandBy: the shift (the reference's progress line, as the Live Activity's Lock Screen and StandBy face)

struct RefShiftTile: View {
    let task: String
    let time: String?
    let done: Int
    let total: Int
    var stale = false

    var body: some View {
        let share = total > 0 ? min(Double(done) / Double(total), 1) : 0
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                RefSet.label(stale ? "Open PL DEV to refresh" : "The shift")
                Spacer()
                RefSet.label(time ?? "")
            }
            Text(task).font(RefSet.jost(21, 500)).foregroundStyle(RefSet.text).lineLimit(2)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(RefSet.seat).frame(height: 4)
                    Capsule().fill(RefSet.gold).frame(width: max(4, geo.size.width * share), height: 4)
                    Circle().fill(RefSet.gold).frame(width: 12, height: 12)
                        .offset(x: max(0, geo.size.width * share - 6))
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 14)
            HStack {
                RefSet.value("\(done)", unit: "of \(total) done", size: 17)
                Spacer()
                RefSet.label("\(max(total - done, 0)) to go")
            }
        }
        .padding(RefSet.pad)
    }
}

// MARK: - the Deny button's intent (the app sends it as a reject, the same as Deny inside PL DEV)

struct DenyDraftIntent: AppIntent {
    static let title: LocalizedStringResource = "Deny the Draft on Top"
    static let description: IntentDescription? = "Denies the draft the widget shows, so it never posts. Face ID first. The app sends it at its next refresh."
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Draft") var draft: String
    init() {}
    init(draft: String) { self.draft = draft }

    func perform() async throws -> some IntentResult {
        AppleActionQueue.add(kind: "draft.reject", target: draft)
        return .result()
    }
}

// MARK: - the families, at the reference's sizes, and sample data for the simulator renderer

enum RefSetSize {
    static let small = CGSize(width: 170, height: 170)
    static let medium = CGSize(width: 364, height: 170)
    static let large = CGSize(width: 364, height: 382)
}

enum RefSetSample {
    static let paint = PaintGlance(today: 4, monthDays: 4, works: 24, updatedAt: .now, marked: [1, 2, 3, 4], streak: 4,
                                   lastAt: Calendar.current.date(bySettingHour: 4, minute: 12, second: 0, of: .now))
    static let apple = AppleGlance(draftCount: 12, draftID: "sample", draftPlatform: "instagram",
                                   draftCaption: "Creation precedes visibility. What is made becomes real. Watch this.", queued: 0)
    static let money = RefMoneyGlance(ytd: 49.99, month: 0, ordersYTD: 1, lineAmount: 65000, lineLabel: "Toward $65k",
                                      dropAt: Calendar.current.date(byAdding: .hour, value: 137, to: .now), dropWeek: 2,
                                      dropProducts: ["Black Field Hoodie", "Gold Line Hoodie", "Curve Jersey"], updatedAt: .now)
    static let capture = CaptureGlance(drafts: 12, pins: 2, tasks: 3, shiftOpen: 1, captures: 0, queued: 0, lastLabel: "GlyphBot answers", updatedAt: .now)

    /// Each tile as the widget draws it: the family's size, the corner, the ground. The renderer and the widgets share this frame.
    @MainActor static var tiles: [(String, CGSize, AnyView)] {
        [("piece-small", RefSetSize.small, AnyView(RefPieceTile(g: paint, image: nil))),
         ("month-small", RefSetSize.small, AnyView(RefMonthTile(g: paint, today: 4, daysInMonth: 31))),
         ("approve-medium", RefSetSize.medium, AnyView(RefApproveTile(g: apple))),
         ("waiting-large", RefSetSize.large, AnyView(RefWaitingTile(g: capture))),
         ("drop-medium", RefSetSize.medium, AnyView(RefDropTile(g: money))),
         ("pace-large", RefSetSize.large, AnyView(RefPaceTile(g: money))),
         ("shift-standby", CGSize(width: 364, height: 160), AnyView(RefShiftTile(task: "Fold the week 2 hoodies", time: "9:30 PM", done: 3, total: 7)))]
    }
}
