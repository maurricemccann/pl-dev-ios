import AppIntents
import SwiftUI
import WidgetKit

// Buddy as a Home Screen widget (his ask 12-06: "Buddy as a regular animated face"). His drawn mood sequences, six frames
// each, stepped once a minute by the timeline with a crossfade (Apple gives widgets no running animation; timeline entries
// are free, only reloads cost). The mood follows the house; a tap gets a reaction at once.

enum BuddyMood: String, CaseIterable, Sendable {
    case sleepy, thinking, proudGrin, starstruck, calm, happy, bigLaugh, wink, tongue

    static let reactions: [BuddyMood] = [.bigLaugh, .wink, .tongue]

    /// The house's state, read the way he lives: asleep 6 AM to 2 PM (graveyard shift), then what waits on him, then what he made.
    static func now(at d: Date, owed: Int, drewToday: Bool, poke: (BuddyMood, Date)?) -> BuddyMood {
        if let poke, d.timeIntervalSince(poke.1) < 90, d >= poke.1 { return poke.0 }
        let h = Calendar.current.component(.hour, from: d)
        if (6..<14).contains(h) { return .sleepy }
        if drewToday { return .starstruck }
        if owed > 0 { return .thinking }
        return h % 2 == 0 ? .calm : .happy
    }

    var line: String {
        switch self {
        case .sleepy: return "Resting till 3 PM"
        case .thinking: return "Things wait on you"
        case .starstruck: return "Drawn today"
        case .calm, .happy: return "All clear"
        case .proudGrin: return "Proud of you"
        case .bigLaugh, .wink, .tongue: return "Hey."
        }
    }

    /// Frame k of 6: the widget's own small copy (bw-), or in the app the drawn original (the render).
    func frame(_ k: Int) -> Image {
        let k = ((k % 6) + 6) % 6
        if let u = Bundle.main.url(forResource: "bw-\(rawValue)-\(k)", withExtension: "png"), let i = UIImage(contentsOfFile: u.path) { return Image(uiImage: i) }
        let n = self == .wink ? 17 : 31
        let i = Int((Double(k) * Double(n - 1) / 5).rounded())
        if let u = Bundle.main.url(forResource: String(format: "buddy-st-%@-%02d", rawValue, i), withExtension: "png"), let img = UIImage(contentsOfFile: u.path) { return Image(uiImage: img) }
        return Image(systemName: "face.smiling")
    }
}

extension SharedState {
    static func writePoke(_ m: BuddyMood) {
        guard let id = groupID, let s = UserDefaults(suiteName: id) else { return }
        s.set(m.rawValue, forKey: "buddyPoke"); s.set(Date().timeIntervalSince1970, forKey: "buddyPokeAt")
    }
    static func readPoke() -> (BuddyMood, Date)? {
        guard let id = groupID, let s = UserDefaults(suiteName: id), let r = s.string(forKey: "buddyPoke"), let m = BuddyMood(rawValue: r) else { return nil }
        return (m, Date(timeIntervalSince1970: s.double(forKey: "buddyPokeAt")))
    }
}

/// Tap Buddy: he reacts for about a minute and a half.
struct PokeBuddyIntent: AppIntent {
    static let title: LocalizedStringResource = "Poke Buddy"
    static let description: IntentDescription? = "Buddy reacts on the widget."
    init() {}
    func perform() async throws -> some IntentResult {
        let last = SharedState.readPoke()?.0
        SharedState.writePoke(BuddyMood.reactions.filter { $0 != last }.randomElement() ?? .bigLaugh)
        WidgetCenter.shared.reloadTimelines(ofKind: "com.psychedluxuries.dev.ref.buddy")
        return .result()
    }
}

struct BuddyTile: View {
    let mood: BuddyMood
    let frame: Int
    var detail: String? = nil
    var wide = false

    var body: some View {
        let face = Button(intent: PokeBuddyIntent()) {
            mood.frame(frame).resizable().scaledToFit()
                .id("\(mood.rawValue)-\(frame)").transition(.opacity)   // the crossfade between the minute's frames
        }
        .buttonStyle(.plain).accessibilityLabel("Buddy, \(mood.line). Tap him.")
        if wide {
            HStack(spacing: 16) {
                face.frame(width: 110)
                VStack(alignment: .leading, spacing: 4) {
                    RefSet.chip("Buddy")
                    Spacer(minLength: 0)
                    Text(mood.line).font(RefSet.jost(19, 500)).foregroundStyle(RefSet.text).lineLimit(2)
                    if let detail { Text(detail).font(RefSet.jost(13)).foregroundStyle(RefSet.muted).lineLimit(2) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(RefSet.pad)
        } else {
            VStack(spacing: 6) {
                face.frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(mood.line).font(RefSet.jost(13, 500)).foregroundStyle(RefSet.muted).lineLimit(1).minimumScaleFactor(0.85)
            }
            .padding(RefSet.pad - 4)
        }
    }
}
