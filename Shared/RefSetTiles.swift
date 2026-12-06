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
    static let pad: CGFloat = 16   // Apple's standard widget margin (HIG Widgets, "16 points for most widgets"); was 17 off the reference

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

    /// "15:30" from the shift plan as "3:30 PM" (his rule: 12-hour times); anything else passes through.
    static func clock(_ s: String?) -> String? {
        guard let s else { return nil }
        let p = s.split(separator: ":")
        guard p.count == 2, let h = Int(p[0]), let m = Int(p[1]), (0..<24).contains(h), (0..<60).contains(m), p[1].count == 2 else { return s }
        return "\((h + 11) % 12 + 1):" + String(format: "%02d", m) + (h < 12 ? " AM" : " PM")
    }

    /// Each waiting draft's and Curate piece's picture, saved by id, so the next one is ready when the widget moves on (12-06).
    static func draftURL(_ id: String?) -> URL? { pic("draft", id) }
    static func curateURL(_ id: String?) -> URL? { pic("curate", id) }
    private static func pic(_ kind: String, _ id: String?) -> URL? {
        guard let id, !id.isEmpty else { return nil }
        let safe = String(id.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }.prefix(80))
        return SharedState.containerURL?.appendingPathComponent("\(kind)-\(safe).jpg")
    }
    static func dropURL(_ i: Int) -> URL? { SharedState.containerURL?.appendingPathComponent("drop-\(i).jpg") }       // the next drop's pieces (his pick S365)
    static func archiveURL(_ i: Int) -> URL? { SharedState.containerURL?.appendingPathComponent("archive-\(i).jpg") } // Your piece: six archive pieces a day, one an hour (his pick S365)
    static var archiveNamesURL: URL? { SharedState.containerURL?.appendingPathComponent("archive.json") }
    static func archiveNames() -> [String] { archiveNamesURL.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [] }
    static func stored(_ u: URL?) -> Image? { u.flatMap { UIImage(contentsOfFile: $0.path) }.map { Image(uiImage: $0) } }

    /// Why a card's picture is missing, written by the app when a save fails and cleared when one works (his rule 12-06:
    /// "I need these to fail loudly"). Keyed by the picture's file name, so each card reads its own.
    static func note(_ u: URL?) -> String? {
        guard let u, let id = SharedState.groupID else { return nil }
        return (UserDefaults(suiteName: id)?.dictionary(forKey: "picNotes") as? [String: String])?[u.lastPathComponent]
    }
    static func setNote(_ u: URL?, _ why: String?) {
        guard let u, let id = SharedState.groupID, let s = UserDefaults(suiteName: id) else { return }
        var all = s.dictionary(forKey: "picNotes") as? [String: String] ?? [:]
        let f = DateFormatter(); f.dateFormat = "h:mm a"
        all[u.lastPathComponent] = why.map { "\($0), \(f.string(from: .now))" }
        s.set(all, forKey: "picNotes")
    }
    /// What an empty picture seat says: the saved reason, else that the app has not tried yet.
    static func missing(_ u: URL?) -> String { note(u) ?? "No picture yet: open PL DEV" }
}

// MARK: - small: today's piece (the reference's "Your flight")

struct RefPieceTile: View {
    let g: PaintGlance?
    var slot = Calendar.current.component(.hour, from: .now)   // which of the day's archive pieces: a new one each hour
    var image: Image? = nil
    var name: String? = nil

    var body: some View {
        let names = RefSet.archiveNames()
        let i = names.isEmpty ? 0 : slot % names.count
        let art = image ?? RefSet.stored(RefSet.archiveURL(i))
        let title = name ?? (names.isEmpty ? nil : names[i])
        ZStack(alignment: .bottomLeading) {
            if let art { art.resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill() }
            else { RefSet.ground; Image(systemName: "scribble.variable").font(.system(size: 30)).foregroundStyle(RefSet.gold) }
            LinearGradient(colors: [.clear, RefSet.ground.opacity(0.85)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                RefSet.label("From the archive")
                Text(title ?? RefSet.missing(RefSet.archiveURL(i))).font(RefSet.jost(15, 500)).foregroundStyle(RefSet.text).lineLimit(2).minimumScaleFactor(0.85)
            }
            .padding(RefSet.pad)
        }
        .overlay(alignment: .topTrailing) { RefSet.chip("Day \(g?.streak ?? 0)").padding(RefSet.pad - 4) }
    }
}

// MARK: - small: the month (the reference's seat map)

struct RefCalendar: View {
    let marked: Set<Int>
    var month = Date.now
    var today = Calendar.current.component(.day, from: .now)
    var cell: CGFloat = 16
    var gap: CGFloat = 3
    var weekdays = true   // the small size drops the letters to keep 11 pt numbers inside 170 pt (Apple's floor, HIG Widgets)

    var body: some View {
        let cal = Calendar.current
        let first = cal.date(from: cal.dateComponents([.year, .month], from: month)) ?? month
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        let days = cal.range(of: .day, in: .month, for: first)?.count ?? 31
        let rows = (lead + days + 6) / 7
        VStack(spacing: gap) {
            if weekdays { HStack(spacing: gap) {
                ForEach(0..<7, id: \.self) { c in
                    Text(String(cal.veryShortStandaloneWeekdaySymbols[(c + cal.firstWeekday - 1) % 7]))
                        .font(RefSet.jost(11, 500)).foregroundStyle(RefSet.muted).frame(width: cell)
                }
            } }
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: gap) {
                    ForEach(0..<7, id: \.self) { c in
                        let d = r * 7 + c - lead + 1
                        ZStack {
                            if d >= 1 && d <= days {
                                RoundedRectangle(cornerRadius: cell * 0.25)
                                    .fill(d == today ? RefSet.gold : marked.contains(d) ? RefSet.goldDim : RefSet.seat)
                                Text("\(d)").font(RefSet.jost(max(11, cell * 0.58), d == today ? 600 : 400))
                                    .foregroundStyle(d == today ? RefSet.ground : marked.contains(d) ? RefSet.text : RefSet.muted)
                            }
                        }
                        .frame(width: cell, height: cell)
                    }
                }
            }
        }
    }
}

struct RefMonthTile: View {
    let g: PaintGlance?
    var today = Calendar.current.component(.day, from: .now)
    var daysInMonth = Calendar.current.range(of: .day, in: .month, for: .now)?.count ?? 31

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(Date.now.formatted(.dateTime.month(.wide))).font(RefSet.jost(15)).foregroundStyle(RefSet.text).lineLimit(1)
                Spacer(minLength: 4)
                RefSet.value("\(g?.monthDays ?? 0)", size: 15)
            }
            RefCalendar(marked: Set(g?.marked ?? []), today: today, cell: 19, gap: 2, weekdays: false)
        }
        .padding(RefSet.pad - 4)
    }
}

// MARK: - medium: this month, a real calendar (his pick S365: "Real calendar")

struct RefMonthWideTile: View {
    let g: PaintGlance?
    var today = Calendar.current.component(.day, from: .now)
    var daysInMonth = Calendar.current.range(of: .day, in: .month, for: .now)?.count ?? 31

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            RefCalendar(marked: Set(g?.marked ?? []), today: today, cell: 18, gap: 3)
            VStack(alignment: .trailing, spacing: 0) {
                Text("This month").font(RefSet.jost(17)).foregroundStyle(RefSet.text).lineLimit(1)
                Text(Date.now.formatted(.dateTime.month(.wide))).font(RefSet.jost(13)).foregroundStyle(RefSet.muted)
                Spacer(minLength: 0)
                RefSet.value("\(g?.monthDays ?? 0)", size: 28)
                Text("days marked").font(RefSet.jost(13)).foregroundStyle(RefSet.muted)
                RefSet.label("Day \(g?.streak ?? 0)").padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(RefSet.pad - 3)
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
                    Text(g.draftCaption ?? (g.draftCount > 0 ? "Open PL DEV to load the top draft." : "Nothing waits for your word."))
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
    var tall = false            // tall size: the top item under each row that has one (his pick S365)
    var apple: AppleGlance? = nil   // drafts: the top draft's caption
    var house: HouseGlance? = nil   // tasks and shift: the next task and its time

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
            .padding(.top, tall ? 14 : 8)
            // the description line came out: the large tile overflowed its 382 pt (round 5); tall: rows sit under the total (round 7)
            if tall { Color.clear.frame(height: 18) } else { Spacer(minLength: 6) }
            VStack(spacing: 0) {
                let next = house?.upcoming?.first
                row("Drafts", g.drafts, "pldev://section/house/approvals", detail: tall ? apple?.draftCaption : nil)
                row("Pins", g.pins, "pldev://section/house/approvals")
                row("Tasks", g.tasks, "pldev://section/house/founder", detail: tall ? next.map { [$0.title, RefSet.clock($0.time)].compactMap { $0 }.joined(separator: " · ") } : nil)
                row("Shift", g.shiftOpen, "pldev://section/house", detail: tall && house?.next != next?.title ? house?.next.map { [$0, RefSet.clock(house?.nextTime)].compactMap { $0 }.joined(separator: " · ") } : nil)   // not a repeat of Tasks' line (render 2)
                row("Captures", g.captures, "pldev://section/capture")
            }
            HStack(spacing: 8) {   // capture, moved here from the old Waiting on you widget (his "replace with new", S365)
                capture("Thought", "bubble.left", "thought"); capture("Task", "checklist", "task"); capture("Quote", "quote.opening", "quote")
            }
            .padding(.top, 8)
            Spacer(minLength: 6)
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

    private func capture(_ title: String, _ symbol: String, _ mode: String) -> some View {
        Link(destination: URL(string: "pldev://section/capture/add?mode=\(mode)")!) {
            Label(title, systemImage: symbol).font(RefSet.jost(13, 600)).foregroundStyle(RefSet.ground)
                .frame(maxWidth: .infinity, minHeight: tall ? 40 : 30).background(RefSet.gold, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func row(_ name: String, _ n: Int, _ link: String, detail: String? = nil) -> some View {
        Link(destination: URL(string: link)!) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(name).font(RefSet.jost(15)).foregroundStyle(n == 0 ? RefSet.muted : RefSet.text)
                    Spacer()
                    Text("\(n)").font(RefSet.jost(17, 500)).monospacedDigit().foregroundStyle(n == 0 ? RefSet.muted : RefSet.gold)
                }
                if let detail, n > 0 { Text(detail).font(RefSet.jost(13)).foregroundStyle(RefSet.muted).lineLimit(1) }
            }
            .padding(.vertical, tall ? 9 : 4)   // 338 x 354 on his 15 Pro: 6 overflowed and cut the title off (12-06); tall has room to breathe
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

/// The next drop's piece pictures, saved by the app (RefSetFeed); an empty seat where Square had none.
struct RefDropPictures: View {
    let count: Int
    var height: CGFloat              // the side of each square
    var images: [Image]? = nil
    var perRow = 3
    var names: [String]? = nil   // tall drop: the piece's name under its square
    var body: some View {   // his ruling round 5: no boxes; each piece its own square, up to 6, rows of perRow
        // only pieces with a saved picture show (round 6: missing ones left empty squares); none saved yet = plain seats
        let found = (0..<min(6, count)).compactMap { images?[safe: $0] ?? RefSet.stored(RefSet.dropURL($0)) }
        let pics: [Image?] = found.isEmpty ? Array(repeating: nil, count: max(1, min(6, count))) : found
        let n = pics.count
        VStack(alignment: .leading, spacing: 8) {
            ForEach(0..<((n + perRow - 1) / perRow), id: \.self) { r in
                HStack(spacing: 8) {
                    ForEach((r * perRow)..<min(n, (r + 1) * perRow), id: \.self) { i in
                        VStack(alignment: .leading, spacing: 6) {
                            Group {
                                if let img = pics[i] { img.resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill() }
                                else { RefSet.seat }
                            }
                            .frame(width: height, height: height).clipShape(RoundedRectangle(cornerRadius: 10))
                            if let name = names?[safe: i] { Text(name).font(RefSet.jost(12)).foregroundStyle(RefSet.text).lineLimit(2).fixedSize(horizontal: false, vertical: true).frame(width: height, alignment: .leading) }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            if found.isEmpty && count > 0 { Text(RefSet.missing(RefSet.dropURL(0))).font(RefSet.jost(12)).foregroundStyle(RefSet.muted).lineLimit(2) }   // fail loud (12-06)
        }
    }
}

extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

struct RefDropTile: View {
    let g: RefMoneyGlance?
    var tall = false   // tall size: each piece's name under its picture (his pick S365)
    var medium = false   // the sheet's route card (his ruling 12-06): no pictures, the day and week along the bottom
    var pictures: [Image]? = nil   // the simulator render's stand-ins; the widget reads the saved files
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
                Text("STUDIO").font(RefSet.jost(medium ? 24 : 28, 600)).foregroundStyle(RefSet.text).fixedSize()   // the words keep their width; the dashed lines give way (round 2)
                Circle().fill(RefSet.text).frame(width: 4, height: 4)
                Line().stroke(RefSet.muted, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1)
                Image(systemName: "hanger").font(.system(size: 18, weight: .semibold)).foregroundStyle(RefSet.text)
                Line().stroke(RefSet.muted, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1)
                Circle().fill(RefSet.text).frame(width: 4, height: 4)
                Text("SHOP").font(RefSet.jost(medium ? 24 : 28, 600)).foregroundStyle(RefSet.text).fixedSize()   // the words keep their width; the dashed lines give way (round 2)
            }
            .padding(.top, 4)
            ZStack {
                Rectangle().fill(RefSet.text.opacity(0.12)).frame(height: 1)
                Button(intent: FollowDropIntent()) {   // tap: the countdown follows on the Lock Screen and in StandBy (Drop day, S365)
                    HStack(spacing: 0) {
                        Text(at == nil ? "Not set" : RefSet.until(at, from: now)).font(RefSet.jost(17, 500)).padding(.horizontal, 12)
                        Rectangle().fill(RefSet.ground.opacity(0.3)).frame(width: 1, height: 18)
                        Text(g?.dropProducts.first ?? "Shop").font(RefSet.jost(17, 500)).lineLimit(1).padding(.horizontal, 12)
                    }
                    .foregroundStyle(RefSet.ground)
                    .frame(height: 32)
                    .background(RefSet.gold, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain).accessibilityLabel("Follow the drop on the Lock Screen")
            }
            .padding(.top, 8)
            if medium {
                Spacer(minLength: 4)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(at == nil ? "No drop set" : day).font(RefSet.jost(15)).foregroundStyle(RefSet.text)
                    Spacer(minLength: 4)
                    if at != nil { RefSet.value(t.0, unit: t.1, size: 15) }
                    Text(g?.dropWeek.map { "W\($0)" } ?? "").font(RefSet.jost(15)).foregroundStyle(RefSet.text)
                    Text("\(g?.dropProducts.count ?? 0) pieces").font(RefSet.jost(15)).foregroundStyle(RefSet.muted)
                }
            } else {
            let oneRow = tall || (g?.dropProducts.count ?? 0) <= 3   // large with two rows has no room for names or the gap (354 pt)
            Color.clear.frame(height: oneRow ? 22 : 6)   // pieces sit under the countdown, every size (round 7; large too, his pick 12-06)
            if (g?.dropProducts.count ?? 0) > 0 { RefDropPictures(count: g?.dropProducts.count ?? 0, height: tall ? 94 : (oneRow ? 96 : 92), images: pictures, names: oneRow ? g?.dropProducts : nil) }   // three across inside 338 pt (iPhone 15 Pro, Apple's size table)
            else {   // no drop set: say so and where to set it, not an empty tile (his 12-06 shot)
                VStack(spacing: 8) {
                    Image(systemName: "hanger").font(.system(size: 30, weight: .light)).foregroundStyle(RefSet.goldDim)
                    Text("No drop set").font(RefSet.jost(17, 500)).foregroundStyle(RefSet.text)
                    Text("Set the next Friday drop in the Shop.").font(RefSet.jost(13)).foregroundStyle(RefSet.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Spacer(minLength: 0)
            if oneRow && !tall && at != nil {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(day).font(RefSet.jost(15)).foregroundStyle(RefSet.text)
                    Spacer(minLength: 4)
                    RefSet.value(t.0, unit: t.1, size: 15)
                    Text("\(g?.dropProducts.count ?? 0) pieces").font(RefSet.jost(15)).foregroundStyle(RefSet.muted)
                }
            }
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
            HStack(spacing: 6) {   // arrow beside its number, not above it (round 5)
                Image(systemName: "triangle.fill").font(.system(size: 9)).foregroundStyle(RefSet.gold)
                Text(share.formatted(.number.precision(.significantDigits(1...2))) + "%").font(RefSet.jost(17, 500)).foregroundStyle(RefSet.gold)
            }
            .padding(.top, 14)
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

// MARK: - the Tick button on Today's tasks

struct TaskDoneIntent: AppIntent {
    static let title: LocalizedStringResource = "Tick a Task on Today's Shift"
    static let description: IntentDescription? = "Marks the task done. The app sends it at its next refresh."
    @Parameter(title: "Task") var task: String
    init() {}
    init(task: String) { self.task = task }
    func perform() async throws -> some IntentResult {
        AppleActionQueue.add(kind: "task.done", target: task)
        if var h = SharedState.readHouse() {   // the row leaves the widget at once
            h.upcoming?.removeAll { $0.id == task }; h.done = min(h.total, h.done + 1); SharedState.writeHouse(h)
        }
        return .result()
    }
}

// MARK: - large: approve or deny with the draft's picture (his "bigger widget, I should see the images", S365)

struct RefApproveLargeTile: View {
    let g: AppleGlance?
    var image: Image? = nil   // the simulator render's stand-in; the widget reads the saved file

    var body: some View {
        let g = g ?? AppleGlance()
        let image = image ?? RefSet.stored(RefSet.draftURL(g.draftID))
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                RefSet.chip("Drafts")
                Text("\(g.draftCount) waiting").font(RefSet.jost(17)).foregroundStyle(RefSet.text)
                Spacer(minLength: 4)
                Text((g.draftPlatform ?? "queue").capitalized).font(RefSet.jost(15)).foregroundStyle(RefSet.muted).lineLimit(1)
            }
            RefSet.seat.overlay {   // overlay: the picture fills the frame without sizing it (render 2, 12-06)
                if let image, g.draftID != nil { image.resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill() }
                else {
                    VStack(spacing: 8) {
                        Image(systemName: g.draftID == nil ? "checkmark.seal" : "photo").font(.system(size: 30)).foregroundStyle(RefSet.goldDim)
                        if g.draftID != nil { Text(RefSet.missing(RefSet.draftURL(g.draftID))).font(RefSet.jost(12)).foregroundStyle(RefSet.muted).multilineTextAlignment(.center).lineLimit(3) }   // fail loud (12-06)
                    }
                    .padding(12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(ContainerRelativeShape()).padding(.top, 12)   // the rest of the height, any phone; corners concentric with the widget's (HIG)
            Text(g.draftCaption ?? (g.draftCount > 0 ? "Open PL DEV to load the top draft." : "Nothing waits for your word."))
                .font(RefSet.jost(15)).foregroundStyle(g.draftCaption == nil ? RefSet.muted : RefSet.text).lineLimit(2).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            if g.draftID != nil { Color.clear.frame(height: 8) }
            if let id = g.draftID {
                HStack(spacing: 10) {
                    Button(intent: DenyDraftIntent(draft: id)) { decision("Deny", "xmark", filled: false) }.buttonStyle(.plain)
                        .accessibilityLabel("Deny this draft")
                    Button(intent: ApproveDraftIntent(draft: id)) { decision("Approve", "checkmark", filled: true) }.buttonStyle(.plain)
                        .accessibilityLabel("Approve this draft")
                }
                .frame(height: 48)
            }
        }
        .padding(RefSet.pad)
    }

    private func decision(_ s: String, _ icon: String, filled: Bool) -> some View {
        Label(s, systemImage: icon).font(RefSet.jost(17, 600))
            .foregroundStyle(filled ? RefSet.ground : RefSet.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(filled ? RefSet.gold : RefSet.seat, in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Curate: the next piece, Keep or Cut on the widget (his "Larger", S365). Medium and large.

struct RefCurateTile: View {
    let g: AppleGlance?
    let lib: LibraryGlance?
    var large = true
    var tall = false   // tall size: the piece near poster size (his pick S365)
    var image: Image? = nil   // the simulator render's stand-in; the widget reads the saved file

    var body: some View {
        let g = g ?? AppleGlance()
        let image = image ?? RefSet.stored(RefSet.curateURL(g.curateID))
        let waiting = lib?.unmarked ?? 0
        let art = RefSet.seat.overlay {   // overlay: the picture fills the frame without sizing it (it pushed past the tile top)
            if let image, g.curateID != nil { image.resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill() }
            else {
                VStack(spacing: 8) {
                    Image(systemName: g.curateID == nil ? "checkmark.seal" : "photo").font(.system(size: 28)).foregroundStyle(RefSet.goldDim)
                    if g.curateID != nil { Text(RefSet.missing(RefSet.curateURL(g.curateID))).font(RefSet.jost(12)).foregroundStyle(RefSet.muted).multilineTextAlignment(.center).lineLimit(3) }   // fail loud (12-06)
                }
                .padding(12)
            }
        }.clipShape(ContainerRelativeShape())   // concentric with the widget's corner (HIG Widgets)
        let buttons = Group {
            if let id = g.curateID {
                Button(intent: MarkCurateCardIntent(card: id, verdict: "cut")) { decision("Cut", "xmark", filled: false) }.buttonStyle(.plain)
                Button(intent: MarkCurateCardIntent(card: id, verdict: "keep")) { decision("Keep", "checkmark", filled: true) }.buttonStyle(.plain)
            }
        }
        if large {
            VStack(alignment: .leading, spacing: 0) {
                header(waiting)
                art.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, 12)   // the rest of the height, any phone (214 fixed overflowed 354, 12-06)
                Text(g.curateLabel ?? "Nothing waits for your mark.").font(RefSet.jost(15)).foregroundStyle(g.curateID == nil ? RefSet.muted : RefSet.text).lineLimit(1).padding(.top, 10)
                Color.clear.frame(height: 8)
                HStack(spacing: 10) { buttons }.frame(height: 48)
            }
            .padding(RefSet.pad)
        } else {
            HStack(spacing: 12) {
                art.frame(width: 136)
                VStack(alignment: .leading, spacing: 0) {
                    header(waiting)
                    Text(g.curateLabel ?? "Nothing waits.").font(RefSet.jost(15)).foregroundStyle(g.curateID == nil ? RefSet.muted : RefSet.text).lineLimit(2).padding(.top, 8)
                    Spacer(minLength: 6)
                    HStack(spacing: 8) { buttons }.frame(height: 40)
                }
            }
            .padding(RefSet.pad)
        }
    }

    private func header(_ waiting: Int) -> some View {
        HStack(spacing: 10) {
            Text("Curate").font(RefSet.jost(17)).foregroundStyle(RefSet.text)
            Spacer(minLength: 4)
            RefSet.value("\(waiting)", unit: "waiting", size: 17)
        }
    }

    private func decision(_ s: String, _ icon: String, filled: Bool) -> some View {
        Label(s, systemImage: icon).font(RefSet.jost(16, 600))
            .foregroundStyle(filled ? RefSet.ground : RefSet.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(filled ? RefSet.gold : RefSet.seat, in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - medium: today's tasks, tick from the widget (his pick, S365)

struct RefTasksTile: View {
    let g: HouseGlance?
    var limit = 3   // tall size: the whole shift (his pick S365, the Apple Music way)

    var body: some View {
        let lines = g?.upcoming ?? []
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Today's tasks").font(RefSet.jost(17)).foregroundStyle(RefSet.text)
                Spacer(minLength: 4)
                RefSet.value("\(g?.done ?? 0)", unit: "of \(g?.total ?? 0)", size: 17)
            }
            if limit > 3 { Color.clear.frame(height: 22) } else { Spacer(minLength: 6) }   // tall: the list starts under the header (round 7)
            if lines.isEmpty {
                Text(g == nil ? "Open PL DEV to load the shift." : "Every task is done.").font(RefSet.jost(15)).foregroundStyle(RefSet.muted)
                Spacer(minLength: 0)
            } else {
                VStack(spacing: limit > 3 ? 14 : 8) {
                    ForEach(lines.prefix(limit), id: \.id) { t in
                        HStack(spacing: 10) {
                            Button(intent: TaskDoneIntent(task: t.id)) {
                                Circle().strokeBorder(RefSet.gold, lineWidth: 1.5).frame(width: 22, height: 22)
                            }
                            .buttonStyle(.plain).accessibilityLabel("Mark \(t.title) done")
                            Text(t.title).font(RefSet.jost(15)).foregroundStyle(RefSet.text).lineLimit(1)
                            Spacer(minLength: 4)
                            if let time = RefSet.clock(t.time) { Text(time).font(RefSet.jost(13)).foregroundStyle(RefSet.muted).lineLimit(1) }
                        }
                    }
                }
                if limit > 3 { Spacer(minLength: 0) }
            }
        }
        .padding(RefSet.pad)
    }
}

// MARK: - Act from here, restyled, small to large (his "restyle and add a larger one", S365)

struct RefActTile: View {
    enum Size { case small, medium, large }
    let g: AppleGlance?
    var size: Size = .medium

    var body: some View {
        let g = g ?? AppleGlance()
        VStack(alignment: .leading, spacing: size == .large ? 14 : 10) {
            HStack {
                Text("Act from here").font(RefSet.jost(17)).foregroundStyle(RefSet.text).lineLimit(1)
                Spacer(minLength: 4)
                if g.queued > 0 { RefSet.label("\(g.queued) sending") }
            }
            row("Drafts", g.draftCount > 0 ? "\(g.draftCount)" : nil, g.draftCaption ?? "Nothing waits for your word.", g.draftID.map { id in
                AnyView(HStack(spacing: 8) {
                    Button(intent: HoldDraftIntent(draft: id)) { pill("Hold", filled: false) }.buttonStyle(.plain).accessibilityLabel("Hold this draft")
                    Button(intent: ApproveDraftIntent(draft: id)) { pill("Approve", filled: true) }.buttonStyle(.plain).accessibilityLabel("Approve this draft")
                })
            })
            if size != .small {
                Rectangle().fill(RefSet.seat).frame(height: 1)
                HStack(alignment: .top, spacing: 14) {
                    row("Curate", nil, g.curateLabel ?? "Nothing waits.", g.curateID.map { id in
                        AnyView(HStack(spacing: 8) {
                            Button(intent: MarkCurateCardIntent(card: id, verdict: "cut")) { pill("Cut", filled: false) }.buttonStyle(.plain)
                            Button(intent: MarkCurateCardIntent(card: id, verdict: "keep")) { pill("Keep", filled: true) }.buttonStyle(.plain)
                        })
                    })
                    if size == .medium { habit(g) }
                }
                if size == .large { Rectangle().fill(RefSet.seat).frame(height: 1); habit(g) }
            }
            Spacer(minLength: 0)
        }
        .padding(RefSet.pad)
    }

    private func habit(_ g: AppleGlance) -> some View {
        row("Practice", g.habitsLeft > 0 ? "\(g.habitsLeft)" : nil, g.habitLabel ?? (g.habitsLeft == 0 ? "Every habit is ticked." : "Open Practice once."), g.habitID.map { id in
            AnyView(Button(intent: TickHabitIntent(habit: id)) { pill("Tick", filled: true) }.buttonStyle(.plain))
        })
    }

    private func row(_ name: String, _ count: String?, _ line: String, _ buttons: AnyView?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) { RefSet.label(name); if let count { Text(count).font(RefSet.jost(13, 600)).foregroundStyle(RefSet.gold) } }
            Text(line).font(RefSet.jost(size == .large ? 15 : 13)).foregroundStyle(RefSet.text).lineLimit(size == .large ? 2 : 1)
            if let buttons { buttons.frame(height: size == .large ? 38 : 30) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pill(_ s: String, filled: Bool) -> some View {
        Text(s).font(RefSet.jost(13, 600)).foregroundStyle(filled ? RefSet.ground : RefSet.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(filled ? RefSet.gold : RefSet.seat, in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - the restyled glances (his "restyle" on PL DEV, Practice, GlyphBot, Colourway vote, S365): one shape in the house set

struct RefGlanceTile<Art: View>: View {
    let title: String
    let value: String
    let unit: String
    var progress: Double? = nil          // 0...1, a gold bar
    var progressLabel: String? = nil
    var line: String? = nil
    var wide = false
    @ViewBuilder var art: () -> Art

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(RefSet.jost(17)).foregroundStyle(RefSet.text).lineLimit(1)
                Spacer(minLength: 6)
                RefSet.value(value, unit: unit, size: wide ? 34 : 28)
                if let progress {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(RefSet.seat)
                            Capsule().fill(RefSet.gold).frame(width: max(6, geo.size.width * min(1, max(0, progress))))
                        }
                    }
                    .frame(height: 6).padding(.top, 8)
                }
                if let progressLabel { RefSet.label(progressLabel).padding(.top, 6) }
                if wide, let line { Text(line).font(RefSet.jost(13)).foregroundStyle(RefSet.muted).lineLimit(2).padding(.top, 8) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if wide { art() }
        }
        .padding(RefSet.pad)
    }
}

extension RefGlanceTile where Art == EmptyView {
    init(title: String, value: String, unit: String, progress: Double? = nil, progressLabel: String? = nil, line: String? = nil, wide: Bool = false) {
        self.init(title: title, value: value, unit: unit, progress: progress, progressLabel: progressLabel, line: line, wide: wide) { EmptyView() }
    }
}

enum RefGlances {
    static func snapshot(_ s: WidgetSnapshot?) -> some View {
        let n = s?.inboxCount ?? 0
        let t = RefSet.time(s?.updatedAt)
        return RefGlanceTile(title: "PL DEV", value: "\(n)", unit: "waiting", progressLabel: s == nil ? "Open to start" : "Updated \(t.0) \(t.1)",
                             line: s?.statusLine)
    }
    static func practice(_ g: PracticeGlance?, wide: Bool) -> some View {
        let total = 2 + (g?.habitsTotal ?? 0)
        let done = (g?.morning == true ? 1 : 0) + (g?.evening == true ? 1 : 0) + (g?.habitsDone ?? 0)
        return RefGlanceTile(title: "Practice", value: "\(g?.monthDays ?? 0)", unit: "days", progress: g == nil ? nil : Double(done) / Double(max(total, 1)),
                             progressLabel: g == nil ? "Open Practice once" : "Today \(done) of \(total)", line: g?.line ?? g?.lessonTitle, wide: wide)
    }
    static func glyphbot(_ g: GlyphBotGlance?, wide: Bool) -> some View {
        RefGlanceTile(title: "GlyphBot", value: "\(g?.answers ?? 0)", unit: "answers", progress: g.map { Double($0.asked) / Double(max($0.total, 1)) },
                      progressLabel: g.map { "Bank \($0.asked) of \($0.total)" } ?? "Open GlyphBot once",
                      line: g?.thinnest.map { "Thinnest: \($0), \(g?.thinnestCount ?? 0) answers" }, wide: wide)
    }
    static func pick(_ g: PickGlance?, wide: Bool) -> some View {
        RefGlanceTile(title: "Colourway", value: g?.leader ?? "None", unit: g?.leader == nil ? "" : "leads",
                      progress: g.map { Double($0.leaderVotes) / Double(max($0.total, 1)) },
                      progressLabel: g.map { "\($0.leaderVotes) of \($0.total) picks" } ?? "Open Pick once",
                      line: g?.mine.map { "You picked \($0)." }, wide: wide) {
            if let g, let gr = g.ground, let k = g.key, let a = g.accent, let t = g.text {
                PickSwatchArt(ground: gr, text: t, key: k, accent: a).frame(width: 110).clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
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

// MARK: - the sheet's own sizes (his ruling 12-06, "Add sheet sizes"): Gates Open, the route card, Price Alert, 1:1

/// Small: the sheet's "Gates Open". Waiting on you as one number with what it is made of.
struct RefWaitingSmallTile: View {
    let g: CaptureGlance?
    var body: some View {
        let g = g ?? CaptureGlance(drafts: 0, pins: 0, tasks: 0, shiftOpen: 0, captures: 0, queued: 0, lastLabel: nil, updatedAt: .now)
        let parts = [(g.drafts, "drafts"), (g.shiftOpen, "shift"), (g.tasks, "tasks"), (g.pins, "Pins"), (g.captures, "captures")].filter { $0.0 > 0 }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Waiting").font(RefSet.jost(15)).foregroundStyle(RefSet.text)
                Spacer(minLength: 4)
                Image(systemName: g.owed == 0 ? "lock.open.fill" : "lock.fill").font(.system(size: 15)).foregroundStyle(RefSet.text)
            }
            HStack(alignment: .center, spacing: 8) {
                RefSet.chip("PL")
                Text("\(g.owed)").font(RefSet.jost(21, 500)).foregroundStyle(RefSet.text).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.top, 8)
            Text(parts.isEmpty ? "Nothing waits for your word." : parts.prefix(3).map { "\($0.0) \($0.1)" }.joined(separator: ", "))
                .font(RefSet.jost(13)).foregroundStyle(RefSet.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            Spacer(minLength: 4)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "square.and.pencil").font(.system(size: 13)).foregroundStyle(RefSet.text)
                let t = RefSet.time(g.updatedAt)
                RefSet.value(t.0, unit: t.1, size: 15)
                Spacer(minLength: 2)
                Text("PL").font(RefSet.jost(15)).foregroundStyle(RefSet.text)
            }
        }
        .padding(RefSet.pad)
    }
}

/// Small: the sheet's "Price Alert". The year so far, toward the line.
struct RefPaceSmallTile: View {
    let g: RefMoneyGlance?
    var body: some View {
        let ytd = g?.ytd ?? 0, pace = g?.pace() ?? 0, line = g?.lineAmount ?? 0
        let share = line > 0 ? pace / line * 100 : 0
        VStack(alignment: .leading, spacing: 0) {
            Text("Year pace").font(RefSet.jost(15)).foregroundStyle(RefSet.text)
            HStack(spacing: 6) {
                Text(RefSet.money(ytd)).font(RefSet.jost(19, 600)).foregroundStyle(RefSet.text).lineLimit(1).minimumScaleFactor(0.7)
                Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(RefSet.muted)
                Text(line > 0 ? RefSet.money(line) : "-").font(RefSet.jost(19, 600)).foregroundStyle(RefSet.text).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.top, 10)
            Image(systemName: "triangle.fill").font(.system(size: 9)).foregroundStyle(RefSet.gold).padding(.top, 8)
            Text(share.formatted(.number.precision(.significantDigits(1...2))) + "%").font(RefSet.jost(15, 500)).foregroundStyle(RefSet.gold).padding(.top, 2)
            Spacer(minLength: 4)
            RefSet.value(RefSet.money(pace), unit: "a year", size: 17)
        }
        .padding(RefSet.pad)
    }
}

// MARK: - the families, at the reference's sizes, and sample data for the simulator renderer

enum RefSetSize {
    // his iPhone 15 Pro, 393 x 852 pt: Apple's HIG Widgets size table (was the 430 pt Pro Max row, so every tile overflowed on his phone, 12-06)
    static let small = CGSize(width: 158, height: 158)
    static let medium = CGSize(width: 338, height: 158)
    static let large = CGSize(width: 338, height: 354)
    static let tall = CGSize(width: 338, height: 549)   // systemExtraLargePortrait: Apple iOS 27 UI Kit XL is 350 x 566 beside Large 350 x 365, scaled to his 354 pt large
}

enum RefSetSample {
    static let paint = PaintGlance(today: 4, monthDays: 4, works: 24, updatedAt: .now, marked: [1, 2, 3, 4], streak: 4,
                                   lastAt: Calendar.current.date(bySettingHour: 4, minute: 12, second: 0, of: .now))
    static let apple = AppleGlance(draftCount: 12, draftID: "sample", draftPlatform: "instagram",
                                   draftCaption: "Creation precedes visibility. What is made becomes real. Watch this.",
                                   curateID: "sample-curate", curateLabel: "Gold Line, study 3", habitID: "h1", habitLabel: "Read ten pages", habitsLeft: 2, queued: 0)
    /// A stand-in picture for the simulator render (his art never ships in this public repo): warm ground, gold rings.
    static var art: Image {
        let size = CGSize(width: 600, height: 600)
        let ui = UIGraphicsImageRenderer(size: size).image { c in
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [UIColor(red: 0.29, green: 0.2, blue: 0.11, alpha: 1).cgColor, UIColor(red: 0.07, green: 0.06, blue: 0.04, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
            c.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 600, y: 600), options: [])
            UIColor(red: 0.79, green: 0.66, blue: 0.3, alpha: 1).setStroke()
            for r in stride(from: 60.0, through: 260.0, by: 40.0) { let p = UIBezierPath(ovalIn: CGRect(x: 300 - r, y: 300 - r, width: r * 2, height: r * 2)); p.lineWidth = 6; p.stroke() }
        }
        return Image(uiImage: ui)
    }
    static let money = RefMoneyGlance(ytd: 49.99, month: 0, ordersYTD: 1, lineAmount: 65000, lineLabel: "Toward $65k",
                                      dropAt: Calendar.current.date(byAdding: .hour, value: 137, to: .now), dropWeek: 2,
                                      dropProducts: ["Black Field Hoodie", "Gold Line Hoodie", "Curve Jersey", "Field Tee", "Mend Cap"], updatedAt: .now)
    static let capture = CaptureGlance(drafts: 12, pins: 2, tasks: 3, shiftOpen: 1, captures: 0, queued: 0, lastLabel: "GlyphBot answers", updatedAt: .now)

    /// Each tile as the widget draws it: the family's size, the corner, the ground. The renderer and the widgets share this frame.
    @MainActor static var tiles: [(String, CGSize, AnyView)] {
        [("piece-small", RefSetSize.small, AnyView(RefPieceTile(g: paint, image: art, name: "Gold Line, study 3"))),
         ("month-small", RefSetSize.small, AnyView(RefMonthTile(g: paint, today: 4, daysInMonth: 31))),
         ("approve-medium", RefSetSize.medium, AnyView(RefApproveTile(g: apple))),
         ("waiting-large", RefSetSize.large, AnyView(RefWaitingTile(g: capture))),
         ("drop-large", RefSetSize.large, AnyView(RefDropTile(g: money, pictures: [art, art, art, art, art]))),
         ("drop-large-3", RefSetSize.large, AnyView(RefDropTile(g: { var m = money; m.dropProducts = Array(m.dropProducts.prefix(3)); return m }(), pictures: [art, art, art]))),   // his phone 12-06: three pieces, names under
         ("pace-large", RefSetSize.large, AnyView(RefPaceTile(g: money))),
         ("approve-large", RefSetSize.large, AnyView(RefApproveLargeTile(g: apple, image: art))),
         ("curate-large", RefSetSize.large, AnyView(RefCurateTile(g: apple, lib: LibraryGlance(unmarked: 37, kept: 210, batch: "Dec 5", batchNew: 12, updatedAt: .now), image: art))),
         ("curate-medium", RefSetSize.medium, AnyView(RefCurateTile(g: apple, lib: LibraryGlance(unmarked: 37, kept: 210, batch: "Dec 5", batchNew: 12, updatedAt: .now), large: false, image: art))),
         ("tasks-medium", RefSetSize.medium, AnyView(RefTasksTile(g: HouseGlance(drafts: 12, done: 3, total: 7, next: nil, nextTime: nil, updatedAt: .now,
             upcoming: [.init(id: "a", title: "Fold the week 2 hoodies", time: "9:30 PM"), .init(id: "b", title: "Post the drop preview", time: "10:15 PM"), .init(id: "c", title: "Paint the daily mark", time: "11:00 PM")])))),
         ("month-medium", RefSetSize.medium, AnyView(RefMonthWideTile(g: paint))),
         ("tasks-tall", RefSetSize.tall, AnyView(RefTasksTile(g: HouseGlance(drafts: 12, done: 3, total: 10, next: "Fold the week 2 hoodies", nextTime: "9:30 PM", updatedAt: .now,
             upcoming: [.init(id: "a", title: "Fold the week 2 hoodies", time: "9:30 PM"), .init(id: "b", title: "Post the drop preview", time: "10:15 PM"), .init(id: "c", title: "Paint the daily mark", time: "11:00 PM"),
                        .init(id: "d", title: "Pack the Etsy order", time: "11:45 PM"), .init(id: "e", title: "Answer the drop questions", time: "12:30 AM"), .init(id: "f", title: "Curate tonight's batch", time: "1:15 AM"), .init(id: "g", title: "Write the Friday note", time: "2:00 AM")]), limit: 8))),
         ("waiting-tall", RefSetSize.tall, AnyView(RefWaitingTile(g: capture, tall: true, apple: apple, house: HouseGlance(drafts: 12, done: 3, total: 10, next: "Fold the week 2 hoodies", nextTime: "9:30 PM", updatedAt: .now,
             upcoming: [.init(id: "a", title: "Fold the week 2 hoodies", time: "9:30 PM"), .init(id: "b", title: "Post the drop preview", time: "10:15 PM"), .init(id: "c", title: "Paint the daily mark", time: "11:00 PM"),
                        .init(id: "d", title: "Pack the Etsy order", time: "11:45 PM"), .init(id: "e", title: "Answer the drop questions", time: "12:30 AM"), .init(id: "f", title: "Curate tonight's batch", time: "1:15 AM"), .init(id: "g", title: "Write the Friday note", time: "2:00 AM")])))),
         ("drop-tall", RefSetSize.tall, AnyView(RefDropTile(g: money, tall: true, pictures: [art, art, art, art, art]))),
         ("curate-tall", RefSetSize.tall, AnyView(RefCurateTile(g: apple, lib: LibraryGlance(unmarked: 37, kept: 210, batch: "Dec 5", batchNew: 12, updatedAt: .now), tall: true, image: art))),
         ("dropday-standby", CGSize(width: 364, height: 160), AnyView(RefDropDayTile(week: 2, at: .now.addingTimeInterval(9 * 3600 + 1320), products: money.dropProducts, live: false, pictures: [art, art, art]))),
         ("act-small", RefSetSize.small, AnyView(RefActTile(g: apple, size: .small))),
         ("act-medium", RefSetSize.medium, AnyView(RefActTile(g: apple, size: .medium))),
         ("act-large", RefSetSize.large, AnyView(RefActTile(g: apple, size: .large))),
         ("snapshot-small", RefSetSize.small, AnyView(RefGlances.snapshot(WidgetSnapshot(updatedAt: .now, inboxCount: 12, badges: [:], statusLine: "12 drafts, 2 Pins")))),
         ("practice-medium", RefSetSize.medium, AnyView(RefGlances.practice(PracticeGlance(monthDays: 4, totalDays: 62, weekDays: 4, morning: true, evening: false, habitsDone: 1, habitsTotal: 3,
             lessonTitle: "Prepared for Luxury", line: "I am prepared for every opportunity that comes my way now.", updatedAt: .now), wide: true))),
         ("glyphbot-small", RefSetSize.small, AnyView(RefGlances.glyphbot(GlyphBotGlance(asked: 118, total: 501, answers: 342, thinnest: "Legacy", thinnestCount: 9, waiting: 0, updatedAt: .now), wide: false))),
         ("pick-medium", RefSetSize.medium, AnyView(RefGlances.pick(PickGlance(leader: "ember", leaderVotes: 7, total: 19, ground: "#0e0c08", key: "#c9a84c", accent: "#d9702a", text: "#efe6d2", mine: nil, updatedAt: .now), wide: true))),
         ("shift-standby", CGSize(width: 364, height: 160), AnyView(RefShiftTile(task: "Fold the week 2 hoodies", time: "9:30 PM", done: 3, total: 7))),
         // his real shapes off his Home Screen 12-06: counts with no top draft, 24-hour task times, no drop set, no archive yet
         ("real-waiting-large", RefSetSize.large, AnyView(RefWaitingTile(g: CaptureGlance(drafts: 53, pins: 0, tasks: 3, shiftOpen: 4, captures: 0, queued: 0, lastLabel: "Custom Procreate brushes", updatedAt: .now)))),
         ("real-waiting-tall", RefSetSize.tall, AnyView(RefWaitingTile(g: CaptureGlance(drafts: 53, pins: 0, tasks: 3, shiftOpen: 4, captures: 0, queued: 0, lastLabel: "Custom Procreate brushes", updatedAt: .now), tall: true, apple: AppleGlance(draftCount: 53), house: HouseGlance(drafts: 53, done: 0, total: 4, next: "Clear the queue · 0 desk items", nextTime: "15:30", updatedAt: .now,
             upcoming: [.init(id: "a", title: "Clear the queue · 0 desk items", time: "15:30"), .init(id: "b", title: "Craft 3 PL Feed drafts + 1 Pin", time: "17:00"), .init(id: "c", title: "Deep work: top founder item", time: "23:30")])))),
         ("real-tasks-medium", RefSetSize.medium, AnyView(RefTasksTile(g: HouseGlance(drafts: 53, done: 0, total: 4, next: "Clear the queue · 0 desk items", nextTime: "15:30", updatedAt: .now,
             upcoming: [.init(id: "a", title: "Clear the queue · 0 desk items", time: "15:30"), .init(id: "b", title: "Craft 3 PL Feed drafts + 1 Pin", time: "17:00"), .init(id: "c", title: "Deep work: top founder item", time: "23:30")])))),
         ("real-approve-large", RefSetSize.large, AnyView(RefApproveLargeTile(g: AppleGlance(draftCount: 33), image: nil))),
         ("real-drop-large", RefSetSize.large, AnyView(RefDropTile(g: RefMoneyGlance(ytd: 49.99, month: 0, ordersYTD: 1, lineAmount: 65000, lineLabel: "Toward $65k", dropAt: nil, dropWeek: nil, updatedAt: .now)))),
         ("sheet-waiting-small", RefSetSize.small, AnyView(RefWaitingSmallTile(g: CaptureGlance(drafts: 53, pins: 0, tasks: 3, shiftOpen: 4, captures: 0, queued: 0, lastLabel: nil, updatedAt: .now)))),
         ("sheet-drop-medium", RefSetSize.medium, AnyView(RefDropTile(g: money, medium: true))),
         ("sheet-drop-medium-unset", RefSetSize.medium, AnyView(RefDropTile(g: RefMoneyGlance(ytd: 49.99, month: 0, ordersYTD: 1, lineAmount: 65000, lineLabel: "Toward $65k", dropAt: nil, dropWeek: nil, updatedAt: .now), medium: true))),
         ("sheet-pace-small", RefSetSize.small, AnyView(RefPaceSmallTile(g: money))),
         ("buddy-small-thinking", RefSetSize.small, AnyView(BuddyTile(mood: .thinking, frame: 2))),
         ("buddy-small-sleepy", RefSetSize.small, AnyView(BuddyTile(mood: .sleepy, frame: 3))),
         ("buddy-medium-starstruck", RefSetSize.medium, AnyView(BuddyTile(mood: .starstruck, frame: 4, detail: "Nothing waits on you.", wide: true))),
         ("buddy-medium-thinking", RefSetSize.medium, AnyView(BuddyTile(mood: .thinking, frame: 1, detail: "60 waiting on you. Tap the tile to see them.", wide: true))),
         ("reading-small", RefSetSize.small, AnyView(RefReadingTile(g: CourseGlance(unit: 2, unitTitle: "Prepared for Luxury", next: "The first truth, read slowly", reading: true, done: 43, total: 96, updatedAt: .now)))),
         ("reading-medium", RefSetSize.medium, AnyView(RefReadingTile(g: CourseGlance(unit: 2, unitTitle: "Prepared for Luxury", next: "Lesson 3", reading: false, done: 43, total: 96, updatedAt: .now), wide: true))),
         ("reading-small-empty", RefSetSize.small, AnyView(RefReadingTile(g: nil))),
         ("real-piece-small", RefSetSize.small, AnyView(RefPieceTile(g: PaintGlance(today: 0, monthDays: 0, works: 0, updatedAt: .now, marked: [], streak: 0, lastAt: nil))))]
    }
}
