import SwiftUI
import TipKit

@main
struct PLDevApp: App {
    @UIApplicationDelegateAdaptor(PLAppDelegate.self) private var appDelegate   // which ways the phone may turn (PLOrientation)
    init() {
        PLFonts.register()
        ThemePack.shared.load()            // optional look from the app's Documents folder; none is fine
        Poller.shared.registerProcessing() // the BGProcessingTask handler must exist before launch ends
        AppleActionQueue.onAdd = { Task { @MainActor in await AppleWatch.drain(model: AppModel.shared) } }   // a widget button run in the app's own process is sent at once
        NotificationHub.shared.start()     // the delegate and the sections' categories must exist before launch ends
        IntentBridge.open = { link in AppModel.shared.open(link) }   // intents and controls route through the same door as links
        WaitingBridge.answer = { id, kind, allow in kind == "run" && allow ? "This card spends. Open PL DEV to see its cost before you approve." : await Control.answer(id, kind: kind, allow: allow, model: AppModel.shared) }   // the Lock Screen's Approve / Deny: a spend never runs from here, the in-app confirm shows cost and reach
        _ = AppModel.shared                // starts reading the saved config back, also on a background launch
        HomePresence.shared.start()        // home or away: iOS relaunches the app here for an arrival or a departure
        if UserDefaults.standard.bool(forKey: "pldev.resetTips") {   // Settings asked for the tips again
            try? Tips.resetDatastore(); UserDefaults.standard.set(false, forKey: "pldev.resetTips")
        }
        try? Tips.configure([.displayFrequency(.daily)])   // tips only for gestures that cannot be seen, one a day at most
        _ = OfflineState.shared   // watches the network; sends the mark outbox when it is back
        _ = HouseKit.shared   // the PL remix: his palette and his hand applied before the first screen draws
        Task { await AppModel.shared.restoreIfNeeded(); await HouseKit.shared.refresh(model: AppModel.shared) }
        Task {   // every app's rooms in Spotlight, each in its own named index
            await HouseSpotlight.index(); await GallerySpotlight.index(); await ShopSpotlight.index(); await CongregationSpotlight.index()
            await PracticeSpotlight.index(); await GlyphBotSpotlight.index(); await CurateSpotlight.index(); await PickSpotlight.index(); await CaptureSpotlight.index(); await ComposerSpotlight.index(); await WorldsSpotlight.index()
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: AppModel.shared)
                .overlay { PhoneTourOverlay() }   // the cable tour's corner label and Stop (his pick 11-26)
                .overlay { LookReveal() }   // the new look revealed like a pack card after a check-in (his ask 11-26)
                .overlay { NightDim() }   // the 4 AM to 3 PM dim before his daytime sleep (Duet job 71)
                .background { DesktopAccessory().frame(width: 0, height: 0) }   // registers the display scene (iOS 27 scene accessory)
                .toolbar {   // every keyboard gets a way out, typed in or not (his report 11-14)
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                    }
                }
                .task { AppTour.start() }
                #if targetEnvironment(simulator)
                // Simulator only (the screens workflow): a config file and a link handed in at launch, so every screen can be
                // photographed without the system's "Open in PL DEV?" prompt. Never compiled into a device build.
                .task {
                    let d = UserDefaults.standard
                    if let path = d.string(forKey: "simConfig"), AppModel.shared.config == nil { AppModel.shared.loadConfigForSimulator(from: URL(fileURLWithPath: path)) }
                    if d.bool(forKey: "simSeedComposerPhoto") { ComposerExtras.shared.seedForSimulator() }   // composer-e2e test8: a generated picture on the piece, no picker
                    if d.bool(forKey: "simRenderWidgets") { RefSetRender.renderAll() }   // screens workflow: the reference set for the compare loop (S365)
                    if let s = d.string(forKey: "simLink"), let u = URL(string: s), let link = DeepLink(url: u) {
                        try? await Task.sleep(for: .seconds(2)); AppModel.shared.open(link)
                    }
                }
                #endif
                .onOpenURL { url in
                    if url.isFileURL {
                        Task { await AppModel.shared.loadConfig(from: url) }   // a .json opened into the app is a config to load
                    } else if let link = DeepLink(url: url) {
                        AppModel.shared.open(link)
                    }
                }
        }
        // the system's background refresh: registered here, requested by the poller each time the app leaves the front
        .backgroundTask(.appRefresh(Poller.taskID)) {
            await Poller.shared.backgroundRefresh()
        }
    }
}

/// The whole-app picture tour on his phone (his word 12-15: "all of PL DEV"): the screens workflow's job without the simulator.
/// A file app-shots/run.txt put in Documents from the computer, one pldev:// path per line. Each is opened, given 8 seconds to
/// draw and pictured from the window into app-shots; DONE holds one line per screen. 3D views come out black in a window
/// picture, so PL World has its own tour (PLWLaunch.tour).
@MainActor enum AppTour {
    private static var watch: Task<Void, Never>?
    static func start() {
        guard watch == nil else { return }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("app-shots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        watch = Task {
            let ask = dir.appendingPathComponent("run.txt")
            while !Task.isCancelled {
                if let text = try? String(contentsOf: ask, encoding: .utf8) {
                    try? FileManager.default.removeItem(at: ask)
                    try? FileManager.default.removeItem(at: dir.appendingPathComponent("DONE"))
                    var log = ""
                    for (i, line) in text.split(whereSeparator: \.isNewline).enumerated() {
                        guard let u = URL(string: "pldev://" + line), let link = DeepLink(url: u) else { log += "FAILED \(line): not a link\n"; continue }
                        AppModel.shared.open(link)
                        try? await Task.sleep(for: .seconds(8))
                        guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { log += "FAILED \(line): no window\n"; continue }
                        let png = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }.pngData()
                        let name = String(format: "%02d-%@", i + 1, String(line).replacingOccurrences(of: "/", with: "-")) + ".png"
                        do { try png?.write(to: dir.appendingPathComponent(name)); log += "shot \(name)\n" } catch { log += "FAILED \(line): \(error)\n" }
                    }
                    try? Data(log.utf8).write(to: dir.appendingPathComponent("DONE"))
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }
}
