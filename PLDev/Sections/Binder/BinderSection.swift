import SwiftUI
import UserNotifications
import WebKit

/// PL Binder (his ask 11-27: "all my cards should be saved into a display PL BINDER"): every card he has earned, from the
/// Practice evening, Practice lessons, PL Prod beats, PL Prog lessons and Gate sittings, kept by the practice Worker
/// (`GET /api/collection`, each card naming the pack key that dealt it). Read only: the cards are earned in the apps.
@MainActor enum BinderSection: PLSection {
    static let manifest = SectionManifest(id: "binder", title: "PL Binder", symbol: "books.vertical", needsKeys: [], needsOrigins: ["practice"])
    static func makeRoot(model: AppModel) -> AnyView { AnyView(BinderView(model: model)) }
    static func probes(model: AppModel) -> [ProbeModel.Item] { [] }
    static func settingsRows(model: AppModel) -> AnyView? { nil }
    static func notificationCategories() -> Set<UNNotificationCategory> { [] }
    static func handle(link: DeepLink, model: AppModel) -> Bool { true }
    static func refresh(model: AppModel) async -> SectionRefresh { SectionRefresh(badge: nil, notify: []) }

    /// The app a card came from, by its pack key.
    static func shelf(_ from: String?) -> String {
        guard let f = from else { return "Practice" }
        if f == "evening" { return "Practice evenings" }
        if f.hasPrefix("lesson-") || f.hasPrefix("gold-") { return "Practice lessons" }
        if f.hasPrefix("prod-") { return "PL Prod" }
        if f.hasPrefix("prog-") { return "PL Prog" }
        if f.hasPrefix("gate-") { return "Gate" }
        return "Other"
    }
}

struct BinderView: View {
    let model: AppModel
    @State private var collection: PracticeCollection?
    @State private var failed = false
    @State private var open: PracticeEarned?

    /// The shelves, always in this order (his pick 11-29: the black lacquer shelf, mockup B). The main apps always show a
    /// shelf, empty or not, so an empty one can say what fills it; "Practice" and "Other" only appear when they hold cards.
    private static let fixed: [(String, String)] = [
        ("PL Prod", "Finish a beat in PL Prod to fill this shelf."),
        ("PL Prog", "Mark a PL Prog lesson done to fill this shelf."),
        ("Gate", "Finish a Gate sitting to fill this shelf."),
        ("Practice lessons", "Finish a Practice lesson to fill this shelf."),
        ("Practice evenings", "Finish a Practice evening to fill this shelf.")
    ]

    private var shelves: [(name: String, reason: String, cards: [PracticeEarned])] {
        let g = Dictionary(grouping: collection?.cards ?? []) { BinderSection.shelf($0.from) }
        let newestFirst: (String) -> [PracticeEarned] = { k in (g[k] ?? []).sorted { $0.earned_at > $1.earned_at } }
        var rows = Self.fixed.map { (name: $0.0, reason: $0.1, cards: newestFirst($0.0)) }
        for extra in ["Practice", "Other"] where !(g[extra] ?? []).isEmpty {
            rows.append((name: extra, reason: "", cards: newestFirst(extra)))
        }
        return rows
    }

    private let gold = Color(hex: 0xe9cb63)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let c = collection {
                    Text(c.count == 1 ? "1 card" : "\(c.count) cards · newest on the left")
                        .font(Font.pl(.subheadline)).foregroundStyle(Color(hex: 0xb8ae96))
                    if let games = c.games, !games.isEmpty {
                        Text("Games unlocked: " + games.joined(separator: ", ")).font(Font.pl(.subheadline)).foregroundStyle(Color(hex: 0xb8ae96))
                    }
                    ForEach(shelves, id: \.name) { shelf in
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(shelf.name.uppercased()).font(Font.pl(.caption).weight(.semibold)).tracking(2).foregroundStyle(gold)
                                Spacer()
                                Text(shelf.cards.isEmpty ? "empty" : (shelf.cards.count == 1 ? "1 card" : "\(shelf.cards.count) cards"))
                                    .font(Font.pl(.caption)).foregroundStyle(Color(hex: 0xb8ae96))
                            }
                            .padding(.horizontal).padding(.bottom, 8)
                            if shelf.cards.isEmpty {
                                Text(shelf.reason).font(Font.pl(.subheadline)).multilineTextAlignment(.center).foregroundStyle(Color(hex: 0xb8ae96))
                                    .frame(maxWidth: .infinity, minHeight: 110).padding(.horizontal, 24)
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(gold.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                                    .padding(.horizontal)
                            } else {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(alignment: .bottom, spacing: 14) {
                                        ForEach(shelf.cards) { card in
                                            Button { open = card } label: { SlabThumb(model: model, card: card) }
                                                .buttonStyle(.plain)
                                                .accessibilityLabel("Card from \(shelf.name), \(card.date). Opens the graded slab")
                                        }
                                    }
                                    .padding(.horizontal).padding(.top, 4)
                                }
                            }
                            // the glass shelf: a gold edge, a soft gold glow below it
                            Rectangle()
                                .fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                                .frame(height: 10)
                                .overlay(alignment: .top) { Rectangle().fill(gold).frame(height: 1) }
                                .shadow(color: gold.opacity(0.22), radius: 11, y: 8)
                                .padding(.top, -3)
                                .accessibilityHidden(true)
                        }
                    }
                } else if failed {
                    Text("Could not read your binder: the practice did not answer. Your cards are kept.").font(Font.pl(.body)).foregroundStyle(.secondary)
                        .padding(.horizontal)
                    Button("Try again") { Task { await load() } }.buttonStyle(.bordered).frame(minHeight: 44).padding(.horizontal)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(.vertical)
        }
        .background {
            // black lacquer, lit softly from above (mockup B)
            ZStack {
                LinearGradient(colors: [Color(hex: 0x121110), Color(hex: 0x0a0a09), Color(hex: 0x070706)], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Color(hex: 0xd9b13b).opacity(0.18), .clear], center: .top, startRadius: 0, endRadius: 320)
            }
            .ignoresSafeArea()
        }
        .plScreenTitle("PL Binder")
        .refreshable { await load() }
        .task { await load() }
        .fullScreenCover(item: $open) { card in BinderSlab(model: model, card: card) { open = nil } }
    }

    private func load() async {
        failed = false
        collection = await PracticeCards.load(model: model)
        failed = collection == nil
    }
}

/// One card standing on its shelf in a small graded slab (his pick 11-29, mockup B): the clear case, the label the 3D slab
/// carries (house name, tier, date) and the card's piece. A tap opens the full slab (BinderSlab), which turns with a finger.
struct SlabThumb: View {
    let model: AppModel
    let card: PracticeEarned
    @State private var url: URL?
    @State private var looked = false
    private let gold = Color(hex: 0xe9cb63)

    /// The same tier rule as BinderSlab: older cards without a dealt tier keep their old look.
    private var tierName: String {
        let f = card.from ?? ""
        let t = card.tier ?? (f == "evening" ? "common" : f.hasPrefix("gold-") ? "exclusive" : "legendary")
        switch t {
        case "common": return "OBSIDIAN"
        case "exclusive": return "PRISM"
        default: return "CHAMPAGNE"
        }
    }

    var body: some View {
        VStack(spacing: 5) {
            VStack(alignment: .leading, spacing: 1) {
                Text("PSYCHED LUXURIES").font(Font.pl(size: 11, weight: .semibold))
                Text(tierName).font(Font.pl(size: 11, weight: .semibold))
                Text(card.date).font(Font.pl(size: 11, weight: .regular).monospacedDigit())
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .foregroundStyle(gold)
            .padding(.horizontal, 5).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: 0x121110), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(gold.opacity(0.6), lineWidth: 1))
            ZStack {
                Color.black.opacity(0.35)
                if let url {
                    AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { ProgressView() }
                } else if looked {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
            .frame(width: 104, height: 146)
            .clipShape(RoundedRectangle(cornerRadius: 3))
        }
        .padding(6)
        .frame(width: 116)
        .background(LinearGradient(colors: [.white.opacity(0.20), .white.opacity(0.04), .white.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(hex: 0xf6e39a).opacity(0.45), lineWidth: 1))
        .shadow(color: Color(hex: 0xd9b13b).opacity(0.28), radius: 11, y: 10)
        .task(id: card.piece) { url = await PracticeCards.still(for: card.piece, model: model); looked = true }
    }
}

/// One card in its graded slab, to turn with a finger (his ask 11-27: "the pl binder should hold the spinnable graded card"): the pack
/// page's own three.js slab (`/pack/?binder`), so the case, label and back are the ones the pack deals. Close leaves.
struct BinderSlab: View {
    let model: AppModel
    let card: PracticeEarned
    let close: () -> Void
    @State private var url: URL?
    @State private var failed = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let url { SlabWeb(url: url).ignoresSafeArea() }
            else if failed { Text("This card has no picture to put in the slab.").font(Font.pl(.body)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            Button(action: close) { Image(systemName: "xmark").font(Font.pl(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 44, height: 44).background(.black.opacity(0.4), in: Circle()) }
                .accessibilityLabel("Close").padding(.leading, 16).padding(.top, 8)
        }
        .task { await build() }
    }

    /// The tier the server dealt; a card from before 11-28 has none and keeps the old look (evening Obsidian, gold unit Prism, lesson Champagne).
    private var tier: String {
        if let t = card.tier { return t }
        let f = card.from ?? ""
        return f == "evening" ? "common" : f.hasPrefix("gold-") ? "exclusive" : "legendary"
    }

    private func build() async {
        url = await PracticeCards.packPage(piece: card.piece, tier: tier, name: (card.from ?? "practice").replacingOccurrences(of: "-", with: " "),
                                           date: card.date, earned: false, model: model)
        failed = url == nil
    }
}

struct SlabWeb: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true   // a Champagne card's video plays in its window
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.load(URLRequest(url: url))
        return web
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
