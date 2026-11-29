import SwiftUI
import UserNotifications

/// The rooms of the curves library that had no native home (`Plans/SPEC — CURVES LIBRARY NATIVE IN PL DEV (S350).md`).
/// Its own section; each room is a file in this folder. No network, no keys: a room that needs data says so itself.
@MainActor enum CurvesLibrarySection: PLSection {
    static let manifest = SectionManifest(id: "curveslibrary", title: "Curves Library", symbol: "scribble.variable", needsKeys: [], needsOrigins: [])

    static func makeRoot(model: AppModel) -> AnyView { AnyView(CurvesLibraryRooms(model: model)) }
    static func probes(model: AppModel) -> [ProbeModel.Item] { [] }
    static func settingsRows(model: AppModel) -> AnyView? { nil }
    static func notificationCategories() -> Set<UNNotificationCategory> { [] }
    static func handle(link: DeepLink, model: AppModel) -> Bool { true }
    static func refresh(model: AppModel) async -> SectionRefresh { SectionRefresh(badge: nil, notify: []) }
}

/// The section's list of rooms.
private struct CurvesLibraryRooms: View {
    let model: AppModel
    var body: some View {
        List {
            NavigationLink { PrivateBoardRoom() } label: {
                Label("Private board", systemImage: "chart.line.uptrend.xyaxis").frame(minHeight: 44)
            }
            // moved here from Gallery > Rooms (his 11-29 "Move them")
            ForEach([GalleryRoom.vault, .tools]) { r in
                NavigationLink { r.view(model) } label: {
                    Label { VStack(alignment: .leading) { Text(r.title); Text(r.line).font(Font.pl(.caption)).foregroundStyle(.secondary) } } icon: { Image(systemName: r.symbol) }
                        .frame(minHeight: 44)
                }
            }
        }
        .gScreen()
        .navigationTitle("Curves Library")
    }
}
