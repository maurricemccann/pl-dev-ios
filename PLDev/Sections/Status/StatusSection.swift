import SwiftUI
import UserNotifications

/// The placeholder section, and the pattern every later section follows: a manifest, a root view, and a refresh.
/// It shows each configured address as reachable or not and each key as Set or Not set. It needs no key itself.
@MainActor enum StatusSection: PLSection {
    static let manifest = SectionManifest(id: "status", title: "Status", symbol: "waveform.path.ecg")

    /// Address name -> a health path to GET. This build knows none, so every address is asked with a HEAD of its base.
    /// The feed's links.healthPaths move a path (paths only, never an address; S353·7b1e).
    nonisolated static var healthPaths: [String: String] {
        ["cron": "health", "paint": "index"].merging((ThemeFeed.feed?.links?.healthPaths ?? [:]).filter { $0.value.range(of: "^[a-z0-9/_-]{1,60}$", options: .regularExpression) != nil }) { _, new in new }
    }   // paint: the door has no root page (a HEAD of it is 404); its work list answers with the key

    static let state = StatusModel()

    static func makeRoot(model: AppModel) -> AnyView {
        AnyView(StatusView(model: model, state: state))
    }

    static func probes(model: AppModel) -> [ProbeModel.Item] { [] }   // the shell already has one probe per address

    static func settingsRows(model: AppModel) -> AnyView? { nil }

    static func notificationCategories() -> Set<UNNotificationCategory> { [] }

    static func handle(link: DeepLink, model: AppModel) -> Bool { true }   // one screen: nothing deeper to open

    static func refresh(model: AppModel) async -> SectionRefresh {
        await state.check(model: model)
        return SectionRefresh(badge: state.downCount > 0 ? state.downCount : nil, notify: [])
    }
}

/// What the Status screen shows. The last answers stay on screen while new ones come in.
@MainActor @Observable final class StatusModel {
    private(set) var reach: [String: OriginReach] = [:]
    private(set) var checkedAt: Date?
    private(set) var checking = false

    var downCount: Int {
        reach.values.filter { if case .down = $0 { return true }; if case .up(let st) = $0, st >= 500 { return true }; return false }.count   // a 5xx is broken too
    }

    /// Asks every configured address at once. One slow address does not hold the others back.
    func check(model: AppModel) async {
        guard !checking, let config = model.config else { return }
        checking = true
        defer { checking = false }
        let names = config.origins.keys.sorted()
        for name in reach.keys where !names.contains(name) { reach[name] = nil }
        await withTaskGroup(of: (String, OriginReach).self) { group in
            for name in names {
                group.addTask { (name, await model.reach(name)) }
            }
            for await (name, answer) in group {
                // a check stopped part way (the screen closed, a display was unplugged) is not an answer: every address
                // read "certificate did not match" on his display 12-14 because the stopped requests were kept as failures
                if !Task.isCancelled { reach[name] = answer }
            }
        }
        if Task.isCancelled { return }
        checkedAt = Date()
    }
}

struct StatusView: View {
    let model: AppModel
    let state: StatusModel
    @State private var doneTick = 0

    init(model: AppModel, state: StatusModel) {
        self.model = model
        self.state = state
    }

    private var origins: [String] { model.config?.origins.keys.sorted() ?? [] }
    private var keyNames: [String] { model.config?.keys.keys.sorted() ?? [] }

    private var allDown: Bool {
        !origins.isEmpty && state.checkedAt != nil && state.downCount == origins.count
    }

    var body: some View {
        List {
            if allDown {
                Section {
                    NoteLine(symbol: "wifi.slash", tint: PLTone.warn, text: "Nothing answered. This iPhone may be offline. Pull down to try again.")
                }
            }
            if !origins.isEmpty, state.checkedAt != nil {
                // the whole stack in one look (his ask 11-14): how many addresses answer, how many keys are set
                Section {
                    let up = origins.count - state.downCount
                    let set = keyNames.filter { model.config?.key($0) != nil }.count
                    HStack(alignment: .top) {
                        PLRing(value: Double(up) / Double(max(origins.count, 1)), center: "\(up)/\(origins.count)", label: "Answering",
                               tint: state.downCount == 0 ? PLTone.good : PLTone.bad).frame(maxWidth: .infinity)
                        if !keyNames.isEmpty {
                            PLRing(value: Double(set) / Double(keyNames.count), center: "\(set)/\(keyNames.count)", label: "Keys set",
                                   tint: set == keyNames.count ? PLTone.good : PLTone.warn).frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.vertical, PLSpace.tight)
                }
            }
            Section {
                if origins.isEmpty {
                    EmptyNote(symbol: "network.slash", title: "No addresses", detail: "Your config names no address yet.")
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(origins, id: \.self) { name in
                        if let answer = state.reach[name] {
                            originRow(name, answer)
                                .listRowBackground(rowWash(answer))
                        } else {
                            SkeletonRow()
                        }
                    }
                }
            } header: {
                Text("Addresses").plFont(.footnote)
            } footer: {
                Text(footer).plFont(.footnote)
            }
            Section {
                if keyNames.isEmpty {
                    Text("Your config holds no keys.")
                        .plFont(.body)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(keyNames, id: \.self) { name in
                        KeyRow(name: name, isSet: model.config?.key(name) != nil)
                            .listRowBackground(model.config?.key(name) != nil ? nil : PLTone.warn.opacity(0.10))   // a key the config lists but leaves empty
                    }
                }
            } header: {
                Text("Keys").plFont(.footnote)
            } footer: {
                Text("A key shows as Set when the config gives it a value. The value itself is never shown.")
                    .plFont(.footnote)
            }
        }
        .refreshable { await refresh() }
        .task {
            if state.checkedAt == nil { await refresh() }   // first visit: ask once; later visits show the last answers at once
        }
        .plScreenTitle("Status")
        .sensoryFeedback(PLHaptic.commit, trigger: doneTick)
    }

    private var footer: String {
        guard let at = state.checkedAt else { return "Asking each address for an answer. Only its name is shown, never where it is." }
        return "Checked at \(at.formatted(date: .omitted, time: .shortened)). Green = answering, amber = answering but the key or page is wrong, red = down or broken. Pull down to ask again."
    }

    /// A faint wash of the row's state (his note 11-14): green when the address answers, red when it does not, none while unknown.
    private func rowWash(_ answer: OriginReach) -> Color? {
        switch answer { case .up: return PLTone.good.opacity(0.10); case .down: return PLTone.bad.opacity(0.12); case .unknown, .checking: return nil }
    }

    private func refresh() async {
        await state.check(model: model)
        model.setBadge(state.downCount > 0 ? state.downCount : nil, for: StatusSection.manifest.id)
        doneTick += 1
    }

    private func originRow(_ name: String, _ answer: OriginReach) -> some View {
        let (symbol, tint, words): (String, Color, String) = {
            switch answer {
            // 11-14 sweep: a 401 showed a green tick; it means the key was refused, and a 5xx means the address answers but is broken
            case .up(let status) where status == 401 || status == 403: return ("key.slash", PLTone.warn, "Reachable, but the key was refused (\(status)). Load your config again.")
            case .up(let status) where status >= 500: return ("exclamationmark.triangle.fill", PLTone.bad, "Answers with an error (\(status))")
            case .up(let status) where status == 404: return ("questionmark.circle.fill", PLTone.warn, "Reachable, but that page is not there (404)")
            case .up(let status): return ("checkmark.circle.fill", PLTone.good, "Reachable (\(status))")
            case .down(let reason): return ("xmark.circle.fill", PLTone.bad, reason)
            case .unknown, .checking: return ("circle.dashed", PLTone.quiet, "Not asked yet")
            }
        }()
        return VStack(alignment: .leading, spacing: PLSpace.tight) {
            Text(name)
                .plFont(.body)
            NoteLine(symbol: symbol, tint: tint, text: words)
        }
        .padding(.vertical, PLSpace.hair)
        .accessibilityElement(children: .combine)
    }
}
