import SwiftUI

/// Whether one configured address answered. The address itself is never part of this.
enum OriginReach: Equatable {
    case unknown, checking, up(Int), down(String)
}

/// The one model the shell binds to: the loaded config, the sections it allows, where a link wants to go, and what waits to be sent.
@MainActor @Observable final class AppModel {
    static let shared = AppModel()

    var config: PLDevConfig?                 // nil = show the config gate
    var configError: String?
    var sections: [SectionEntry] = []        // registered sections in the config's order, each with its readiness
    var route: DeepLink?                     // set by onOpenURL, intents and notifications
    var inboxCount = 0                       // items waiting in the shared inbox / offline queue
    var lastError: String?
    var restoring = true                     // the saved config is still being read back from the Keychain

    let probes = ProbeModel()
    let debug = DebugLog()

    @ObservationIgnored private let store = ConfigStore()
    @ObservationIgnored private(set) var http: HTTPClient?   // exists only while a config is loaded
    @ObservationIgnored private var restoreTask: Task<Void, Never>?

    private init() {
        restoreTask = Task { await restore() }
    }

    // MARK: config

    /// A background launch waits here so a refresh never runs before the saved config is back.
    func restoreIfNeeded() async {
        await restoreTask?.value
    }

    private func restore() async {
        if let saved = await store.saved() { apply(saved) }
        restoring = false
    }

    func loadConfig(from url: URL) async {
        do {
            let loaded = try await store.load(from: url)
            apply(loaded)
            debug.note("config", "loaded: \(loaded.sections.count) sections, \(loaded.origins.count) addresses")
        } catch {
            configError = plainSentence(error)
        }
    }

    #if targetEnvironment(simulator)
    /// Simulator only (screens workflow): an unsigned simulator build has no Keychain entitlement (-34018), so the
    /// public test config is read straight from the file and never stored. Device builds never compile this.
    func loadConfigForSimulator(from url: URL) {
        do { apply(try JSONDecoder().decode(PLDevConfig.self, from: Data(contentsOf: url))) }
        catch { configError = plainSentence(error) }
    }
    #endif

    func forgetConfig() {
        Task { await store.forget() }
        SharedState.clearPublicConfig()   // the extensions lose their keyless copy too
        OfflineCache.clearAll()            // and every saved copy of what the config could read
        config = nil
        http = nil
        configError = nil
        lastError = nil
        route = nil
        sections = []
        probes.rebuild(model: self)
        debug.note("config", "forgotten")
    }

    private func apply(_ loaded: PLDevConfig) {
        config = loaded
        configError = nil
        http = HTTPClient(config: loaded)
        if UserDefaults.standard.object(forKey: "pldev.font") == nil, loaded.theme?.fontFamily?.lowercased() == "jost" {
            UserDefaults.standard.set("jost", forKey: "pldev.font")   // the config may suggest the text face; a choice made in Settings wins
        }
        ThemePack.shared.titleAllowed = loaded.theme?.handTitle ?? true
        rebuildSections()
        probes.rebuild(model: self)
        SharedState.writePublicConfig(loaded.publicCopy)   // the keyless copy: the only form that leaves the Keychain
        inboxCount = InboxDrain.waiting
        writeSnapshot()
    }

    /// The theme feed changed Home's order or names (ThemeFeed, 11-24).
    func reloadHome() { rebuildSections() }

    private func rebuildSections() {
        guard let config else {
            sections = []
            return
        }
        var badges: [String: Int] = [:]
        for entry in sections { badges[entry.id] = entry.badge }
        var seen = Set<String>()
        var built: [SectionEntry] = []
        // S353·7b1e: the Calendar (his ask 11-24) shows second on Home even when the loaded config predates it
        var order = config.sections
        if !order.contains("needs") { order.insert("needs", at: 0) }   // "Needs you" leads Home (his ask 11-25)
        if !order.contains("calendar") { order.insert("calendar", at: min(1, order.count)) }
        if !order.contains("gate") { order.insert("gate", at: min(2, order.count)) }   // the Gate (his ask 11-26)
        // Composer is back in the registry, off Home by default; the feed's home.hidden turns it on (config over the air, S353·7b1e)
        if !order.contains("composer") { order.append("composer") }
        if !order.contains("prog") { order.insert("prog", at: order.firstIndex(of: "school").map { $0 + 1 } ?? order.count) }   // PL Prog shows without a new config (his 11-27 screenshot)
        if !order.contains("binder") { order.insert("binder", at: order.firstIndex(of: "prog").map { $0 + 1 } ?? order.count) }   // PL Binder (his ask 11-27)
        if !order.contains("curveslibrary") { order.insert("curveslibrary", at: order.firstIndex(of: "library").map { $0 + 1 } ?? order.count) }   // Curves Library, after Gallery (OI-199)
        if !order.contains("jarvis") { order.insert("jarvis", at: order.firstIndex(of: "house").map { $0 + 1 } ?? order.count) }   // Jarvis on the phone (his ask 12-02, S361)
        if !order.contains("plworld") { order.insert("plworld", at: order.firstIndex(of: "town").map { $0 + 1 } ?? order.count) }   // PL World is a game now (S366)
        if !order.contains("desktop") { order.insert("desktop", at: order.firstIndex(of: "binder").map { $0 + 1 } ?? order.count) }   // PL Desktop (his ask 12-13, S368)
        if !order.contains("figuide") { order.insert("figuide", at: order.firstIndex(of: "gate").map { $0 + 1 } ?? order.count) }   // Fi Guide, after the Gate (his ask 12-22, S368)
        var listed = config
        listed.sections = order   // the readiness check counts the added Calendar as listed (his 11-24 screenshot: "does not list this section")
        for id in ThemeFeed.homeOrder(order) where seen.insert(id).inserted {
            guard let section = SectionRegistry.section(id) else { continue }   // a section this build does not have yet
            var manifest = section.manifest
            manifest.title = ThemeFeed.sectionName(id, manifest.title)
            manifest.symbol = ThemeFeed.sectionSymbol(id, manifest.symbol)
            built.append(SectionEntry(manifest: manifest, readiness: manifest.readiness(in: listed),
                                      makeRoot: { SectionRegistry.section(id)?.makeRoot(model: AppModel.shared) ?? AnyView(EmptyView()) },
                                      badge: badges[id]))
        }
        sections = built
    }

    /// Every key name a registered section declared, for the Keys rows in Settings.
    var neededKeys: [String] {
        var names = Set<String>()
        for section in SectionRegistry.all { names.formUnion(section.manifest.needsKeys) }
        return names.sorted()
    }

    // MARK: routes

    func open(_ link: DeepLink) {
        route = link
        debug.note("route", "open \(link.url.host ?? "")")
    }

    // MARK: inbox, badges, widget

    /// Sends what the extensions dropped into the App Group, through the offline queue.
    func drainInbox() async {
        await InboxDrain.run(model: self)
    }

    func setBadge(_ badge: Int?, for id: String) {
        guard let index = sections.firstIndex(where: { $0.id == id }), sections[index].badge != badge else { return }
        sections[index].badge = badge
    }

    /// What the widget shows. Counts and a short line only.
    func writeSnapshot() {
        var badges: [String: Int] = [:]
        for entry in sections {
            if let badge = entry.badge, badge > 0 { badges[entry.id] = badge }
        }
        let line = inboxCount > 0 ? "\(inboxCount) waiting to send" : (CaptureSection.state.waitingLine ?? "Up to date")
        SharedState.writeSnapshot(WidgetSnapshot(updatedAt: Date(), inboxCount: inboxCount, badges: badges, statusLine: line))
    }

    // MARK: reachability

    /// One request to a configured address: its health path when the Status section knows one, else a HEAD of the base.
    /// Any answer at all, whatever the status code, means the address is reachable.
    func reach(_ name: String) async -> OriginReach {
        guard let http else { return .down("Load your config first.") }
        let health = StatusSection.healthPaths[name]
        let plan = RequestPlan(origin: name, method: health == nil ? "HEAD" : "GET", path: health ?? "")
        do {
            return .up(try await http.status(plan))
        } catch {
            return .down(plainSentence(error))
        }
    }
}
