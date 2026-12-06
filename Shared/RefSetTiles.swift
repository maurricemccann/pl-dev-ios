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
    static let seat = Color(red: 0x2f / 255, green: 0x2b / 255, blue: 0x24 / 255)
    static let pad: CGFloat = 17   // measured on the reference: 18-19 px at 1.094 px a point

    static func jost(_ size: CGFloat, _ weight: Int = 400) -> Font {
        .custom(weight >= 700 ? "Jost-Bold" : weight >= 600 ? "Jost-Semi" : weight >= 500 ? "Jost-Medium" : "Jost-Book", size: size)
    }

    static var backdrop: some View { LinearGradient(colors: [groundTop, ground], startPoint: .top, endPoint: .bottom) }

    /// The reference's red airline chip, in gold.
    static func chip(_ s: String) -> some View {
        Text(s).font(jost(13, 600)).foregroundStyle(ground).padding(.horizontal, 6).padding(.vertical, 2)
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
                Text("Today's piece").font(RefSet.jost(17)).foregroundStyle(RefSet.text).lineLimit(1)
                Spacer(minLength: 4)
                RefSet.chip("Day \(g?.streak ?? 0)")
            }
            ZStack {
                RadialGradient(colors: [RefSet.gold.opacity(0.45), .clear], center: .center, startRadius: 2, endRadius: 52)
                if let image { image.resizable().scaledToFit().frame(maxHeight: 54) }
                else { Image(systemName: "scribble.variable").font(.system(size: 30)).foregroundStyle(RefSet.gold) }
            }
            .frame(maxWidth: .infinity).frame(height: 66)
            Spacer(minLength: 0)
            RefSet.label("Last mark")
            HStack(alignment: .firstTextBaseline) {
                let t = RefSet.time(g?.lastAt)
                RefSet.value(t.0, unit: t.1)
                Spacer(minLength: 4)
                RefSet.value("\(g?.works ?? 0)", size: 19)
            }
        }
        .padding(RefSet.pad)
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
            .padding(.horizontal, RefSet.pad).padding(.top, RefSet.pad)
            Spacer(minLength: 0)
            // 4 rows of 8 in groups of 2 | 4 | 2, the outer groups cut by the edge as in the reference
            VStack(spacing: 3) {
                ForEach(0..<4, id: \.self) { r in
                    HStack(spacing: 14) {
                        ForEach([0..<2, 2..<6, 6..<8], id: \.lowerBound) { cols in
                            HStack(spacing: 3) {
                                ForEach(cols, id: \.self) { c in
                                    let day = r * 8 + c + 1
                                    UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 6)
                                        .fill(day == today ? RefSet.gold : day > daysInMonth ? .clear : marked.contains(day) ? RefSet.goldDim : RefSet.seat)
                                        .frame(width: 13, height: 14)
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
    static let capture = CaptureGlance(drafts: 12, pins: 2, tasks: 3, shiftOpen: 1, captures: 0, queued: 0, lastLabel: "GlyphBot answers", updatedAt: .now)

    /// Each tile as the widget draws it: the family's size, the corner, the ground. The renderer and the widgets share this frame.
    @MainActor static var tiles: [(String, CGSize, AnyView)] {
        [("piece-small", RefSetSize.small, AnyView(RefPieceTile(g: paint, image: nil))),
         ("month-small", RefSetSize.small, AnyView(RefMonthTile(g: paint, today: 4, daysInMonth: 31))),
         ("approve-medium", RefSetSize.medium, AnyView(RefApproveTile(g: apple))),
         ("waiting-large", RefSetSize.large, AnyView(RefWaitingTile(g: capture)))]
    }
}
