import Foundation

/// Packs opened with no signal (his ruling 12-17, "right where you find it, offline too"): the Worker deals the real cards, so with no network the pack
/// opens on his own book plate for its page (a bundled picture, `PLWPackDeal` in PLDevCore) and the key waits here until the phone is online, when the
/// Worker is asked for it as it always was (one pack per key, for good), so nothing is lost and nothing is dealt twice.
enum PLWPackSync {
    private static let store = "plw.packsToSync"
    static var pending: [String] { UserDefaults.standard.stringArray(forKey: store) ?? [] }
    static func add(_ key: String) { var p = pending; if !p.contains(key) { p.append(key); UserDefaults.standard.set(p, forKey: store) } }
    static func remove(_ key: String) { UserDefaults.standard.set(pending.filter { $0 != key }, forKey: store) }

    /// The pack as dealt on the phone: one card, his plate for the key's page. Nil for a key that is not a PL World key.
    static func deal(_ key: String) -> PracticePack? {
        guard let page = PLWPackDeal.page(key: key), PLWBook.plateURL(page) != nil else { return nil }
        return PracticePack(key: key, cards: [PackCard(kind: "art", piece: PLWPackDeal.plateName(page: page), game: nil, tier: nil)], earned_at: "", new: true)
    }

    /// Ask the Worker for every pack opened offline, once there is signal. A key it will not take yet stays.
    @MainActor static func flush() async {
        for key in pending where (try? await Packs.open(key, model: AppModel.shared)) != nil { remove(key) }
    }
}
