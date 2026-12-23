import SwiftUI
import UIKit
import AVFAudio
import GameController
import MediaPlayer
import Network
import UniformTypeIdentifiers
import UserNotifications
import WebKit

// PL Desktop (vault: Plans/SPEC - PL DEV DESKTOP MODE (S368), his asks 12-13 and 12-14).
// Plug the phone into a display and PL DEV draws its own desktop there: every app in its own window, a top bar with
// menus and a tray, a dock, a list of all apps, quarters and halves, a Settings app, a browser, files, passwords and
// the R1's Linux desktop. iOS gives that display a scene that takes no touches, so the pointer is ours: the phone as a
// trackpad, and a mouse where iOS hands one over. A press at the pointer is sent into the window as a real touch
// (`DeskTouch`), so every screen works as it does under a finger. With no display, the PL Desktop app turns the phone
// and draws the same desktop on the phone.

/// One app the desktop can open: a PL DEV section, or one of the desktop's own.
struct DeskApp: Identifiable, Equatable { let id: String; let title: String; let symbol: String }

/// One open window. `back` is where it sat before it was snapped or filled; `hidden` is minimised.
struct DeskWindow: Identifiable, Equatable, Codable {
    let id: String
    var frame: CGRect
    var z: Int
    var back: CGRect?
    var hidden = false
}

enum DeskSnap: String { case left, right, full, tl, tr, bl, br }
enum DeskSheet { case tasks, quick, notes }

/// One line of a menu: what it says, and the action it names (`DesktopState.perform`).
struct DeskRow: Equatable { let title: String; let action: String }
struct DeskPopup: Equatable { var at: CGPoint; var rows: [DeskRow]; var target: String? }
struct DeskNote: Identifiable, Equatable { let id = UUID(); let text: String; let at: Date }

/// One line of a tray panel. Only a line with an action can be clicked.
struct DeskPanelRow {
    enum Kind { case head, info, button, month }
    let kind: Kind
    let text: String
    let height: CGFloat
    var action: String?
}

/// What he has set in the desktop's Settings app. Kept on the phone.
struct DeskPrefs: Codable, Equatable {
    var wide = true
    var cards = true
    var icons = true
    var speed = 3.2
    var pins = ["needs", "calendar", "house", "jarvis", "curate", "practice", "status", "web", "files", "keys", "settings", "r1"]
    var wallpaper: String?
    var rotation = 0     // how the picture is turned on the display: 0, 90, 180 or 270
    var zoom = 1.0       // how large everything is drawn on the display
    var layout: String?  // the keyboard's layout; none is US
    var loose: Bool?     // true: an app's sheets are left to cover the whole desktop, as before build 613
    var mirror: Bool?    // true: the display shows the phone itself, not the desktop

    static func load() -> DeskPrefs {
        guard let data = UserDefaults.standard.data(forKey: "desktop.prefs"),
              let made = try? JSONDecoder().decode(DeskPrefs.self, from: data) else { return DeskPrefs() }
        return made
    }
    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: "desktop.prefs") }
    }
}

/// Sizes the drawing and the pointer both read, so a click lands on what is drawn.
enum Desk {
    static let bar: CGFloat = 32, title: CGFloat = 36, dock: CGFloat = 60, gap: CGFloat = 10, slot: CGFloat = 56
    static let cell = CGSize(width: 150, height: 118), icon: CGFloat = 96
    static let menuRow: CGFloat = 36, menuW: CGFloat = 240
    static let mark: CGFloat = 54, menus: [(String, CGFloat)] = [("File", 64), ("View", 64), ("Window", 84)]
    static let clockW: CGFloat = 200, quickW: CGFloat = 150, tasksW: CGFloat = 44
    static let panelW: CGFloat = 330
    static let card = CGSize(width: 240, height: 150), cardStep = CGSize(width: 256, height: 166)
}

@MainActor @Observable final class DesktopState {
    static let shared = DesktopState()

    var connected = false
    var size = CGSize(width: 1920, height: 1080)
    var cursor = CGPoint(x: 400, y: 300)
    var windows: [DeskWindow] = []
    var launcher = false           // the full-screen list of every app
    var popup: DeskPopup?          // a bar menu or a right-click menu
    var sheet: DeskSheet?          // all windows, quick settings or notifications
    var typed = ""                 // typed on the phone: filters the launcher
    var viewing: URL?              // the file open in the viewer window
    var r1Typed = UserDefaults.standard.string(forKey: "desktop.r1web") ?? ""   // typed once on the phone, when the config has none
    var prefs = DeskPrefs.load()
    var wall: UIImage?             // his own picture behind the desktop, chosen in Files
    var notes: [DeskNote] = []
    var unread = false
    var shots: [String: UIImage] = [:]   // each window as it last looked in front, for All windows
    var levels = 0                       // counts brightness and volume changes, so the panel reads them again
    @ObservationIgnored private let volumeView = MPVolumeView(frame: CGRect(x: -400, y: -400, width: 120, height: 40))
    var online = true
    var battery: Float = -1
    var charging = false
    var settingsFor: String?       // the Settings app is showing this one app's page
    var typing = false             // the small pad is showing its typing row
    var padInset: CGFloat = 0      // how much of the desktop's width the small pad covers, so the dock stays clear of it
    var touchWorks = true          // false once a sent touch was seen not to land: clicks then press buttons instead
    var demo: String?              // picture runs only: pldev://section/desktop/<name>
    var log: [String] = []
    var padShown = true
    var mice = 0
    var keyboard = false
    var mouseEvents = 0
    var appOpen = false            // the PL Desktop app is on the phone's screen: it carries the trackpad itself
    var previewing = false         // PL Desktop open with no display: the desktop drawn on the phone itself, in landscape

    private enum PressMode { case none, furniture, drag(String, Bool), content }

    @ObservationIgnored private var touring = false
    @ObservationIgnored private var tourWatch: Task<Void, Never>?
    @ObservationIgnored weak var canvas: UIView?   // the view the desktop is drawn in; pointer positions are in its coordinates
    @ObservationIgnored weak var stage: DeskStage?
    @ObservationIgnored weak var pointerStage: DeskStage?
    @ObservationIgnored private var previewPointer: UIWindow?
    @ObservationIgnored private var keysAttached = false
    @ObservationIgnored private var shift = false
    var displaySize = CGSize.zero                  // the display as iOS reports it, before turning or enlarging
    @ObservationIgnored weak var focus: UIView?    // the text box last clicked in a PL DEV screen
    @ObservationIgnored private var attached = Set<ObjectIdentifier>()
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var previewWindow: DesktopWindow?
    @ObservationIgnored private var padWindow: UIWindow?
    @ObservationIgnored private var zTop = 0
    @ObservationIgnored private var pressed = false
    @ObservationIgnored private var travel: CGFloat = 0
    @ObservationIgnored private var mode = PressMode.none
    @ObservationIgnored private var grip = (left: false, right: false, bottom: false)   // which sides a resize is pulling
    @ObservationIgnored private var parked: [Int: [DeskWindow]] = [:]                   // the windows of the desktops not in view
    var carrying: URL?                                                                  // a file from Files, held under the pointer
    @ObservationIgnored var pressedFile: URL?                                           // the Files row the press began on
    var space = 0                                                                       // which of the four desktops is in view
    @ObservationIgnored private var landedBefore = 0
    @ObservationIgnored private var monitor: NWPathMonitor?
    @ObservationIgnored private var onlineKnown = false
    @ObservationIgnored private var lowTold = false
    @ObservationIgnored private var webCount = 1

    /// The R1's web desktop: from the config when it names one, else what was typed on the phone.
    var r1Address: String {
        let fromConfig = AppModel.shared.config?.desktop?.r1 ?? ""
        return fromConfig.isEmpty ? r1Typed : fromConfig
    }

    /// The PL Desktop app with no display connected: a desktop the size of the turned phone, drawn at phone size (no scaling, so
    /// text keeps its point size), in its own window. It ignores fingers the way the real display does, so the small trackpad
    /// (a second window) is the only way in.
    func setPreview(_ on: Bool) {
        if !on {
            guard previewing else { return }
            previewWindow?.isHidden = true; previewWindow = nil
            previewPointer?.isHidden = true; previewPointer = nil
            padWindow?.isHidden = true; padWindow = nil
            previewing = false; connected = false; typing = false; padInset = 0
            UIApplication.shared.isIdleTimerDisabled = false
            note("preview ended")
            return
        }
        guard !connected else { return }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.session.role == .windowApplication }) else { return }
        let screen = scene.coordinateSpace.bounds.size
        let canvas = screen
        let w = DesktopWindow(windowScene: scene)
        w.passFingers = true
        w.frame = CGRect(origin: .zero, size: canvas)
        let desk = UIHostingController(rootView: DesktopView())
        desk.safeAreaRegions = []
        w.rootViewController = desk
        w.windowLevel = .normal + 1
        w.isHidden = false
        let tip = UIWindow(windowScene: scene)   // the pointer, above anything an app presents and below the pad
        tip.isUserInteractionEnabled = false
        tip.backgroundColor = .clear
        let tipHost = UIHostingController(rootView: DeskPointerView())
        tipHost.safeAreaRegions = []
        tipHost.view.backgroundColor = .clear
        tip.rootViewController = tipHost
        tip.frame = CGRect(origin: .zero, size: canvas)
        tip.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1.5)
        tip.transform = w.transform
        tip.center = w.center
        tip.isHidden = false
        previewPointer = tip
        let pad = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: DesktopPad(compact: true))
        host.view.backgroundColor = .clear
        pad.rootViewController = host
        pad.backgroundColor = .clear
        pad.windowLevel = .normal + 2
        pad.isHidden = false
        previewWindow = w; padWindow = pad; self.canvas = w.rootViewController?.view
        size = canvas; cursor = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
        previewing = true; connected = true; padShown = true
        placePad()
        note("preview on, \(Int(canvas.width)) x \(Int(canvas.height))")
        watchDevices()
        Task { await runDemo() }
    }

    /// The pad's window is exactly the pad's size, so the rest of the screen stays the desktop's. While its typing row is
    /// up it sits at the top, clear of the phone's keyboard.
    func placePad() {
        guard let pad = padWindow, let scene = pad.windowScene else { return }
        let screen = scene.coordinateSpace.bounds.size
        let insets = scene.windows.first?.safeAreaInsets ?? .zero
        let box = !padShown ? CGSize(width: 140, height: 48) : typing ? CGSize(width: 244, height: 262) : CGSize(width: 244, height: 160)
        let right = max(insets.right, 10)
        let y = typing && padShown ? max(insets.top, 6) : screen.height - box.height - max(insets.bottom, 10)
        pad.frame = CGRect(x: screen.width - box.width - right, y: y, width: box.width, height: box.height)
        let scale = min(screen.width / size.width, screen.height / size.height)
        let side = (screen.width - size.width * scale) / 2
        padInset = padShown && !typing ? max(0, (box.width + right - side) / scale + 12) : 0
        if typing && padShown { pad.makeKey() }
    }

    static let builtIn = [DeskApp(id: "web", title: "Browser", symbol: "globe"), DeskApp(id: "files", title: "Files", symbol: "folder"),
                          DeskApp(id: "keys", title: "Passwords", symbol: "key"), DeskApp(id: "settings", title: "Settings", symbol: "gearshape"),
                          DeskApp(id: "r1", title: "R1 Linux", symbol: "desktopcomputer")]

    /// Every app the desktop can open: each PL DEV section, then the desktop's own.
    var apps: [DeskApp] {
        var list: [DeskApp] = []
        for section in SectionRegistry.all {
            let m = section.manifest
            if m.id != "desktop" { list.append(DeskApp(id: m.id, title: m.title, symbol: m.symbol)) }
        }
        return list + Self.builtIn
    }

    func app(_ id: String) -> DeskApp? {
        if id == "view" { return DeskApp(id: "view", title: viewing?.lastPathComponent ?? "Viewer", symbol: "doc") }
        if id.hasPrefix("web:") { return DeskApp(id: id, title: "Browser", symbol: "globe") }
        return apps.first { $0.id == id }
    }

    var pinned: [DeskApp] { prefs.pins.compactMap { app($0) } }
    /// The dock: the pinned apps, then anything else that is open.
    var dockItems: [DeskApp] {
        var list = pinned
        for w in windows where !prefs.pins.contains(w.id) { if let a = app(w.id) { list.append(a) } }
        return list
    }
    var launcherApps: [DeskApp] {
        let q = typed.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? apps : apps.filter { $0.title.lowercased().contains(q) }
    }
    var front: DeskWindow? { windows.filter { !$0.hidden }.max { $0.z < $1.z } }
    var area: CGRect { CGRect(x: 0, y: Desk.bar, width: size.width, height: size.height - Desk.bar - Desk.dock - Desk.gap * 2) }
    var dockRect: CGRect {
        let w = CGFloat(dockItems.count + 1) * Desk.slot
        let mid = max(w / 2 + 6, (size.width - padInset) / 2)
        return CGRect(x: mid - w / 2, y: size.height - Desk.gap - Desk.dock, width: w, height: Desk.dock)
    }
    var taskList: [DeskWindow] { windows.sorted { $0.z > $1.z } }
    var launcherCols: Int { max(3, min(8, Int((size.width - 120) / Desk.cell.width))) }
    var iconRows: Int { max(1, Int((area.height - 20) / Desk.icon)) }
    /// The two cards top right: 0 the clock, 1 Needs you.
    func widgetRect(_ i: Int) -> CGRect {
        CGRect(x: size.width - 256, y: Desk.bar + 14 + CGFloat(i) * 122, width: 240, height: 110)
    }
    func taskRect(_ i: Int) -> CGRect {
        let cols = max(1, Int((size.width - 104) / Desk.cardStep.width))
        let shown = min(cols, max(1, windows.count))
        let x0 = (size.width - CGFloat(shown) * Desk.cardStep.width + 16) / 2
        return CGRect(x: x0 + CGFloat(i % cols) * Desk.cardStep.width, y: Desk.bar + 90 + CGFloat(i / cols) * Desk.cardStep.height,
                      width: Desk.card.width, height: Desk.card.height)
    }
    func popupRect(_ p: DeskPopup) -> CGRect {
        let h = CGFloat(p.rows.count) * Desk.menuRow
        return CGRect(x: min(max(p.at.x, 0), size.width - Desk.menuW), y: max(Desk.bar, min(p.at.y, size.height - h - 4)), width: Desk.menuW, height: h)
    }
    func panelRect(_ rows: [DeskPanelRow]) -> CGRect {
        CGRect(x: size.width - Desk.panelW - 8, y: Desk.bar + 6, width: Desk.panelW, height: rows.reduce(0) { $0 + $1.height })
    }

    var displayLine: String {
        if previewing { return "Display \(Int(size.width)) x \(Int(size.height)), drawn on the phone" }
        var line = "Display \(Int(displaySize.width)) x \(Int(displaySize.height))"
        if prefs.rotation != 0 { line += prefs.rotation == 180 ? ", upside down" : ", turned" }
        if prefs.zoom != 1 { line += ", \(Int(prefs.zoom * 100))% size" }
        return line
    }

    var trayText: String {
        var text = online ? "Online" : "Offline"
        if battery >= 0 { text += " · \(Int((battery * 100).rounded()))%" + (charging ? " ⚡" : "") }
        return text
    }

    /// The apps with something waiting: each app's own badge, the number its phone icon carries.
    var waitingApps: [(id: String, count: Int)] {
        AppModel.shared.sections.filter { ($0.badge ?? 0) > 0 }.map { (id: $0.id, count: $0.badge ?? 0) }
    }

    /// The phone's own screen (the display has no brightness an app can set).
    var phoneScreen: UIScreen? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.session.role == .windowApplication }?.screen
    }

    /// Volume has no setter an app may call; the system's own volume slider does, so this moves that slider.
    private func volume(by step: Float) {
        if volumeView.superview == nil { volumeView.alpha = 0.01; phoneScreenWindow?.addSubview(volumeView) }
        let to = min(max(AVAudioSession.sharedInstance().outputVolume + step, 0), 1)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))   // the slider appears a beat after the view joins a window
            guard let slider = self.volumeView.subviews.compactMap({ $0 as? UISlider }).first else { self.note("volume: no slider to move"); return }
            slider.setValue(to, animated: false)
            slider.sendActions(for: .valueChanged)
            try? await Task.sleep(for: .milliseconds(120))
            self.levels += 1
        }
    }

    private var phoneScreenWindow: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.session.role == .windowApplication }?.windows.first
    }

    /// Keeps the front window's picture for All windows. Only while nothing is drawn over the windows.
    private func snapFront() {
        guard let canvas, sheet == nil, popup == nil, !launcher, let w = front else { return }
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        shots[w.id] = UIGraphicsImageRenderer(bounds: w.frame, format: format).image { _ in
            canvas.drawHierarchy(in: canvas.bounds, afterScreenUpdates: false)
        }
    }

    /// What a tray panel holds, top to bottom. The view draws these and a click reads the same list.
    func panelRows(_ kind: DeskSheet) -> [DeskPanelRow] {
        if kind == .quick {
            let power = battery < 0 ? "Battery: not read yet" : "Battery \(Int((battery * 100).rounded()))%" + (charging ? ", charging" : "")
            var rows = [DeskPanelRow(kind: .head, text: "Quick settings", height: 42),
                        DeskPanelRow(kind: .info, text: online ? "Connected" : "No connection", height: 26),
                        DeskPanelRow(kind: .info, text: power, height: 26),
                        DeskPanelRow(kind: .info, text: displayLine, height: 26),
                        DeskPanelRow(kind: .info, text: "Mouse: \(mice) · keyboard: \(keyboard ? "yes" : "no")", height: 26),
                        DeskPanelRow(kind: .info, text: touchWorks ? "Clicks arrive as touches" : "Clicks press buttons only", height: 30)]
            for (name, value) in size.height < 900 ? [] : [("Slow", 1.8), ("Normal", 3.2), ("Fast", 5.0)] {   // the small preview has no room; Settings has them
                rows.append(DeskPanelRow(kind: .button, text: "Pointer: \(name)" + (prefs.speed == value ? "  ●" : ""), height: 38, action: "speed:\(value)"))
            }
            if !previewing {
                rows.append(DeskPanelRow(kind: .button, text: prefs.rotation == 180 ? "Display is upside down  ●  click to turn back" : "Turn the display upside down", height: 38, action: "flip"))
            }
            _ = levels
            let bright = Int(((phoneScreen?.brightness ?? 0) * 100).rounded()), loud = Int((AVAudioSession.sharedInstance().outputVolume * 100).rounded())
            rows.append(DeskPanelRow(kind: .button, text: "Phone brightness \(bright)%: lower", height: 34, action: "bright:-0.1"))
            rows.append(DeskPanelRow(kind: .button, text: "Phone brightness \(bright)%: raise", height: 34, action: "bright:0.1"))
            rows.append(DeskPanelRow(kind: .button, text: "Volume \(loud)%: lower", height: 34, action: "volume:-0.1"))
            rows.append(DeskPanelRow(kind: .button, text: "Volume \(loud)%: raise", height: 34, action: "volume:0.1"))
            let tune = MPMediaLibrary.authorizationStatus() == .authorized ? (MPMusicPlayerController.systemMusicPlayer.nowPlayingItem?.title ?? "nothing playing") : "Apple Music"
            rows.append(DeskPanelRow(kind: .button, text: "Play or pause: \(tune)", height: 30, action: "music:toggle"))
            rows.append(DeskPanelRow(kind: .button, text: "Next track", height: 30, action: "music:next"))
            rows.append(DeskPanelRow(kind: .button, text: "Desktop \(space + 1) of 4: next", height: 34, action: "space:\((space + 1) % 4)"))
            rows.append(DeskPanelRow(kind: .button, text: prefs.mirror == true ? "Mirror the phone next time  ●" : "Mirror the phone next time", height: 34, action: "mirror"))
            rows.append(DeskPanelRow(kind: .button, text: "Show desktop", height: 38, action: "showDesktop"))
            rows.append(DeskPanelRow(kind: .button, text: "Settings", height: 38, action: "settings"))
            return rows
        }
        var rows = [DeskPanelRow(kind: .head, text: "Notifications", height: 42)]
        for entry in waitingApps.prefix(5) {
            rows.append(DeskPanelRow(kind: .button, text: "\(app(entry.id)?.title ?? entry.id): \(entry.count) waiting", height: 36, action: "open:" + entry.id))
        }
        if notes.isEmpty {
            if waitingApps.isEmpty { rows.append(DeskPanelRow(kind: .info, text: "Nothing yet. Connection and battery changes show here.", height: 44)) }
        } else {
            for n in notes.prefix(6) {
                rows.append(DeskPanelRow(kind: .button, text: n.at.formatted(date: .omitted, time: .shortened) + "  " + n.text, height: 36, action: "quick"))
            }
            rows.append(DeskPanelRow(kind: .button, text: "Clear all", height: 36, action: "clear"))
        }
        rows.append(DeskPanelRow(kind: .month, text: "", height: 214))
        rows.append(DeskPanelRow(kind: .button, text: "Open Calendar", height: 40, action: "open:calendar"))
        return rows
    }

    private func barMenu(_ name: String) -> [DeskRow] {
        switch name {
        case "File":
            return [DeskRow(title: "New Browser window", action: "newweb"), DeskRow(title: "Close window", action: "close"), DeskRow(title: "Take a screenshot", action: "shot")]
        case "View":
            var rows = Self.shapeRows
            if prefs.wallpaper != nil { rows.append(DeskRow(title: "House background", action: "plain")) }
            return rows
        default:
            var rows = [DeskRow(title: "Minimise", action: "minimise"), DeskRow(title: "Next window", action: "next"), DeskRow(title: "All windows", action: "tasks"),
                        DeskRow(title: "Show desktop", action: "showDesktop"), DeskRow(title: "All apps", action: "launcher")]
            for w in taskList { rows.append(DeskRow(title: app(w.id)?.title ?? w.id, action: "front:" + w.id)) }
            for n in 0..<4 { rows.append(DeskRow(title: "Desktop \(n + 1)" + (n == space ? "  ●" : ""), action: "space:\(n)")) }
            return rows
        }
    }
    private static let shapeRows = [DeskRow(title: "Left half", action: "snap:left"), DeskRow(title: "Right half", action: "snap:right"),
                                    DeskRow(title: "Fill the screen", action: "snap:full"), DeskRow(title: "Top left quarter", action: "snap:tl"),
                                    DeskRow(title: "Top right quarter", action: "snap:tr"), DeskRow(title: "Bottom left quarter", action: "snap:bl"),
                                    DeskRow(title: "Bottom right quarter", action: "snap:br")]

    // MARK: windows

    private func raise(_ id: String) {
        zTop += 1
        if let i = windows.firstIndex(where: { $0.id == id }) { windows[i].z = zTop }
    }

    /// Opens an app in its own window, or brings its window to the front.
    func show(_ id: String) {
        snapFront()
        launcher = false; popup = nil; sheet = nil
        if let home = parked.first(where: { $0.value.contains { $0.id == id } })?.key { goSpace(home) }
        if let i = windows.firstIndex(where: { $0.id == id }) { windows[i].hidden = false; raise(id); return }
        zTop += 1
        let wide = id != "curate" && (prefs.wide || ["web", "r1", "view", "plworld", "settings"].contains(id) || id.hasPrefix("web:"))
        let w = min(wide ? 960 : 480, area.width - 40), h = min(wide ? 600 : 780, area.height - 20)
        let step = CGFloat(windows.count % 6) * 28
        let x = min(max(10, area.midX - w / 2 - 70 + step), area.maxX - w - 10)
        let y = min(area.minY + 10 + step, area.maxY - h)
        windows.append(DeskWindow(id: id, frame: CGRect(x: x, y: y, width: w, height: h), z: zTop))
        note("opened \(app(id)?.title ?? id)")
        if id == "prog", !r1Address.isEmpty, !windows.contains(where: { $0.id == "r1" }) {   // his ask: PL Prog opens with the R1's Linux desktop beside it
            show("r1"); snap("prog", .left); snap("r1", .right)
        }
    }

    func newBrowser() { webCount += 1; show("web:\(webCount)") }

    func close(_ id: String) {
        shots[id] = nil
        windows.removeAll { $0.id == id }
        if id.hasPrefix("web:") { DeskWeb.extra[id] = nil }
        if id == "keys" { DeskVault.shared.lock() }
        if id == "settings" { settingsFor = nil }
    }
    func minimise(_ id: String) { if let i = windows.firstIndex(where: { $0.id == id }) { windows[i].hidden = true } }
    func showDesktop() { for i in windows.indices { windows[i].hidden = true } }

    private func place(_ id: String, _ rect: CGRect) {
        guard let i = windows.firstIndex(where: { $0.id == id }) else { return }
        if windows[i].back == nil { windows[i].back = windows[i].frame }
        windows[i].frame = rect
    }
    func snap(_ id: String, _ to: DeskSnap) {
        let a = area, w = a.width / 2, h = a.height / 2
        switch to {
        case .left: place(id, CGRect(x: a.minX, y: a.minY, width: w, height: a.height))
        case .right: place(id, CGRect(x: a.midX, y: a.minY, width: w, height: a.height))
        case .full: place(id, a)
        case .tl: place(id, CGRect(x: a.minX, y: a.minY, width: w, height: h))
        case .tr: place(id, CGRect(x: a.midX, y: a.minY, width: w, height: h))
        case .bl: place(id, CGRect(x: a.minX, y: a.midY, width: w, height: h))
        case .br: place(id, CGRect(x: a.midX, y: a.midY, width: w, height: h))
        }
    }
    /// Fills the screen, or puts the window back where it was.
    func fill(_ id: String) {
        guard let i = windows.firstIndex(where: { $0.id == id }) else { return }
        if windows[i].frame == area, let b = windows[i].back { windows[i].frame = b; windows[i].back = nil } else { place(id, area) }
    }

    private func top(at p: CGPoint) -> DeskWindow? {
        windows.filter { !$0.hidden && $0.frame.contains(p) }.max { $0.z < $1.z }
    }

    /// One named action, from a menu row, a panel row or a button on the phone.
    func perform(_ action: String, target: String? = nil) {
        defer { saveLayout() }
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        let value = parts.count > 1 ? parts[1] : ""
        let id = target ?? front?.id
        switch parts[0] {
        case "newweb": newBrowser()
        case "close": if let id { close(id) }
        case "minimise": if let id { minimise(id) }
        case "snap": if let id, let to = DeskSnap(rawValue: value) { if to == .full { fill(id) } else { snap(id, to); pair(id, to) } }
        case "space": goSpace(Int(value) ?? 0)
        case "music": music(value)
        case "layout": prefs.layout = value == "US" ? nil : value; prefs.save()
        case "send": if let id { sendOn(id) }
        case "mirror": prefs.mirror = !(prefs.mirror ?? false); prefs.save(); addNote(prefs.mirror == true ? "Mirror is set. Unplug the display and plug it in again." : "Desktop is set. Unplug the display and plug it in again.")
        case "front", "open": show(value)
        case "tasks": snapFront(); launcher = false; sheet = .tasks
        case "quick": sheet = .quick
        case "bright": if let screen = phoneScreen { screen.brightness = min(max(screen.brightness + CGFloat(Double(value) ?? 0), 0.05), 1); levels += 1 }
        case "volume": volume(by: Float(value) ?? 0)
        case "launcher": sheet = nil; typed = ""; launcher = true
        case "showDesktop": sheet = nil; showDesktop()
        case "settings": settingsFor = value.isEmpty ? nil : value; show("settings")
        case "clear": notes = []
        case "speed": prefs.speed = Double(value) ?? 3.2; prefs.save()
        case "plain": setWallpaper(nil)
        case "flip": prefs.rotation = (prefs.rotation + 180) % 360; prefs.save(); applyDisplay()
        case "turn": prefs.rotation = Int(value) ?? 0; prefs.save(); applyDisplay()
        case "zoom": prefs.zoom = Double(value) ?? 1; prefs.save(); applyDisplay()
        case "next": nextWindow()
        case "shot": screenshot()
        default: break
        }
    }

    /// The phone's Music app, from the tray. iOS lets an app steer Apple Music only, and asks him once.
    private func music(_ what: String) {
        MPMediaLibrary.requestAuthorization { status in
            Task { @MainActor in
                let state = DesktopState.shared
                guard status == .authorized else { state.addNote("Music: allow Media and Apple Music for PL DEV in the phone's Settings."); return }
                let player = MPMusicPlayerController.systemMusicPlayer
                if what == "next" { player.skipToNextItem() } else if player.playbackState == .playing { player.pause() } else { player.play() }
                state.levels += 1
            }
        }
    }

    /// A file carried out of Files and let go: on a Browser window it opens there, on the bare desktop a picture becomes
    /// the background, anywhere else it opens in the viewer.
    private func drop(_ file: URL) {
        let target = top(at: cursor)
        if target?.id == "files" || (try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { return }
        let name = file.lastPathComponent
        if let id = target?.id, id == "web" || id.hasPrefix("web:") {
            raise(id)
            DeskWeb.of(id).view.loadFileURL(file, allowingReadAccessTo: DeskFiles.root)
            note("dropped \(name) on Browser")
        } else if target == nil, ["png", "jpg", "jpeg", "heic", "webp"].contains(file.pathExtension.lowercased()) {
            setWallpaper(DeskFiles.relative(file))
            addNote("Background set to \(name).")
        } else {
            viewing = file
            DeskWeb.viewer.view.loadFileURL(file, allowingReadAccessTo: DeskFiles.root)
            show("view")
        }
    }

    /// One window sent to a half with exactly one other window open: the other takes the free half.
    private func pair(_ id: String, _ to: DeskSnap) {
        guard to == .left || to == .right else { return }
        let others = windows.filter { !$0.hidden && $0.id != id }
        if others.count == 1 { snap(others[0].id, to == .left ? .right : .left) }
    }

    /// Four desktops. The windows of the ones not in view wait in `parked`.
    /// shortcut: a parked window's screen is rebuilt when its desktop comes back, so a half-typed box there is lost; keep the views alive if that bites.
    func goSpace(_ n: Int) {
        guard n != space, (0..<4).contains(n) else { return }
        snapFront()
        popup = nil; sheet = nil; launcher = false
        parked[space] = windows
        windows = parked[n] ?? []
        parked[n] = nil
        space = n
        note("desktop \(n + 1) of 4")
    }
    private func sendOn(_ id: String) {
        guard let i = windows.firstIndex(where: { $0.id == id }) else { return }
        let n = (space + 1) % 4
        parked[n, default: []].append(windows.remove(at: i))
        shots[id] = nil
        addNote("Moved to desktop \(n + 1).")
    }

    /// Files picked on the phone (a plugged-in drive, iCloud, another app) are copied into Files, Brought in.
    func bringIn(_ urls: [URL]) {
        let folder = DeskFiles.root.appendingPathComponent("Brought in", isDirectory: true)
        var done = 0, failed = ""
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: url, to: DeskFiles.free(url.lastPathComponent, in: folder))
                done += 1
            } catch { failed = error.localizedDescription }
        }
        addNote(failed.isEmpty ? "\(done) brought in. Open Files, Brought in." : "\(done) brought in, some not: \(failed)")
        if done > 0 { show("files") }
    }

    /// The window furthest back comes to the front, so repeating it walks through them all.
    private func nextWindow() {
        let open = taskList.filter { !$0.hidden }
        if open.count > 1, let last = open.last { show(last.id) }
    }

    /// The whole desktop as a picture, kept in Files under Screenshots.
    private func screenshot() {
        guard let canvas else { return }
        popup = nil
        let image = UIGraphicsImageRenderer(bounds: canvas.bounds).image { _ in canvas.drawHierarchy(in: canvas.bounds, afterScreenUpdates: false) }
        let folder = DeskFiles.root.appendingPathComponent("Screenshots", isDirectory: true)
        let format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let stamp = format.string(from: Date())
        do {
            guard let data = image.pngData() else { addNote("Screenshot not saved: no picture came back."); return }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appendingPathComponent("Desktop \(stamp).png"))
            addNote("Screenshot saved. Open Files, Screenshots.")
        } catch { addNote("Screenshot not saved: \(error.localizedDescription)") }
    }

    /// Which windows are open and where, kept on the phone so the desktop comes back as he left it. Passwords and the
    /// file viewer are left out: one must ask for Face ID again, the other needs its file.
    private func saveLayout() {
        guard demo == nil, connected else { return }
        let keep = (windows + parked.values.flatMap { $0 }).filter { !$0.id.hasPrefix("web:") && $0.id != "view" && $0.id != "keys" }
        if let data = try? JSONEncoder().encode(keep) { UserDefaults.standard.set(data, forKey: "desktop.windows") }
    }
    private func restoreLayout() {
        guard windows.isEmpty, demo == nil, let data = UserDefaults.standard.data(forKey: "desktop.windows"),
              let kept = try? JSONDecoder().decode([DeskWindow].self, from: data) else { return }
        let a = area
        windows = kept.filter { app($0.id) != nil }.map { w in
            var w = w
            w.back = nil
            w.frame.size = CGSize(width: min(max(w.frame.width, 320), a.width), height: min(max(w.frame.height, 240), a.height))   // a smaller display than last time
            w.frame.origin = CGPoint(x: min(max(w.frame.minX, a.minX), a.maxX - w.frame.width), y: min(max(w.frame.minY, a.minY), a.maxY - w.frame.height))
            return w
        }
        zTop = windows.map(\.z).max() ?? 0
    }

    /// Turns and sizes the picture on the display to match the settings, then keeps the pointer and every window on it.
    func applyDisplay() {
        guard !previewing else { return }
        stage?.arrange()
        pointerStage?.arrange()
        cursor = CGPoint(x: min(cursor.x, size.width), y: min(cursor.y, size.height))
        let a = area
        for i in windows.indices {
            if windows[i].back != nil { windows[i].back = nil; windows[i].frame = a; continue }   // a snapped window fills the new shape; View puts it back in a half or a quarter
            var f = windows[i].frame
            f.size.width = min(f.width, a.width); f.size.height = min(f.height, a.height)
            f.origin.x = min(max(f.minX, a.minX), a.maxX - f.width); f.origin.y = min(max(f.minY, a.minY), a.maxY - f.height)
            windows[i].frame = f
        }
    }

    func setWallpaper(_ name: String?) {
        prefs.wallpaper = name; prefs.save()
        loadWallpaper()
    }
    private func loadWallpaper() {
        guard let name = prefs.wallpaper else { wall = nil; return }
        wall = UIImage(contentsOfFile: DeskFiles.root.appendingPathComponent(name).path)
        if wall == nil { note("that picture is gone: house background") }
    }

    // MARK: the pointer

    /// The pointer goes down: a title bar starts a move, the bottom right corner a resize, and inside a window a touch begins.
    func press() {
        pressed = true; travel = 0; mode = .furniture
        pressedFile = nil; carrying = nil
        guard popup == nil, sheet == nil, !launcher, cursor.y > Desk.bar, !dockRect.contains(cursor), let w = top(at: cursor) else { return }
        raise(w.id)
        let x = cursor.x - w.frame.minX, r = w.frame.maxX - cursor.x, b = w.frame.maxY - cursor.y
        if r < 26, b < 26 { grip = (left: false, right: true, bottom: true); mode = .drag(w.id, true); return }
        if x < 8 || r < 8 || b < 8 { grip = (left: x < 8, right: r < 8, bottom: b < 8); mode = .drag(w.id, true); return }
        if cursor.y - w.frame.minY < Desk.title {
            if x > 86, r > 108 { mode = .drag(w.id, false) }
            return
        }
        guard touchWorks, let canvas else { return }
        landedBefore = DeskTouch.landed
        focus = DeskTouch.textInput(at: cursor, in: canvas)
        if DeskTouch.send(.down, at: cursor, in: canvas) { mode = .content }
    }

    /// The pointer comes up: a press that did not travel is a click; a window dropped on an edge or a corner snaps there.
    func release() {
        guard pressed else { return }
        defer { saveLayout() }
        pressed = false
        let was = mode
        mode = .none
        switch was {
        case .content:
            if let canvas { DeskTouch.send(.up, at: cursor, in: canvas) }
            checkLanded(after: landedBefore, at: cursor, tap: travel < 6)
            if let file = carrying { carrying = nil; drop(file) }
            pressedFile = nil
        case .drag(let id, let resize):
            if travel < 6 { click(); return }
            if resize { return }
            let high = cursor.y < Desk.bar + 90, low = cursor.y > size.height - 170
            if cursor.x <= 2 { let to: DeskSnap = high ? .tl : low ? .bl : .left; snap(id, to); pair(id, to) }
            else if cursor.x >= size.width - 2 { let to: DeskSnap = high ? .tr : low ? .br : .right; snap(id, to); pair(id, to) }
            else if cursor.y <= Desk.bar { place(id, area) }
        default:
            if travel < 6 { click() }
        }
    }

    /// A sent touch that reached the window raises `DeskTouch.landed`. If it did not, this iOS is not taking them: say so
    /// once, and press buttons through the screen's own list of controls from then on.
    private func checkLanded(after before: Int, at p: CGPoint, tap: Bool) {
        Task {
            try? await Task.sleep(for: .milliseconds(700))   // 180 ms called it too early: the touches arrived after the verdict (run 49346802610)
            guard DeskTouch.landed == before, touchWorks else { return }
            touchWorks = false
            note("touches do not land here: pressing buttons instead")
            if tap { pressButton(at: p) }
        }
    }

    func note(_ line: String) {
        log.insert(line, at: 0)
        if log.count > 24 { log.removeLast() }
    }

    func addNote(_ text: String) {
        notes.insert(DeskNote(text: text, at: Date()), at: 0)
        if notes.count > 20 { notes.removeLast() }
        if sheet != .notes { unread = true }
    }

    func move(dx: CGFloat, dy: CGFloat) {
        let before = cursor
        cursor.x = min(max(cursor.x + dx, 0), size.width)
        cursor.y = min(max(cursor.y + dy, 0), size.height)
        guard pressed else { return }
        travel += abs(dx) + abs(dy)
        switch mode {
        case .content:
            if let canvas { DeskTouch.send(.move, at: cursor, in: canvas) }
            if carrying == nil, travel > 30, let file = pressedFile { carrying = file }
        case .drag(let id, let resize):
            guard let i = windows.firstIndex(where: { $0.id == id }) else { return }
            let mx = cursor.x - before.x, my = cursor.y - before.y
            if resize {
                windows[i].back = nil
                var f = windows[i].frame
                if grip.left { let w = max(320, f.width - mx); f.origin.x += f.width - w; f.size.width = w }
                if grip.right { f.size.width = max(320, f.width + mx) }
                if grip.bottom { f.size.height = max(240, f.height + my) }
                windows[i].frame = f
            } else {
                if let b = windows[i].back {   // a snapped window comes off the edge at its own size, under the pointer
                    windows[i].frame = CGRect(x: cursor.x - b.width / 2, y: windows[i].frame.minY, width: b.width, height: b.height)
                    windows[i].back = nil
                }
                windows[i].frame.origin.x += mx
                windows[i].frame.origin.y = max(Desk.bar, windows[i].frame.origin.y + my)
            }
        default: break
        }
    }

    /// A click at the cursor. The desktop's own furniture (bar, dock, menus, panels, title bars, icons) is found by where it is
    /// drawn; what is inside a window gets a real touch.
    func click() {
        let p = cursor
        if let open = popup {
            popup = nil
            let rect = popupRect(open)
            if rect.contains(p) {
                let row = min(open.rows.count - 1, Int((p.y - rect.minY) / Desk.menuRow))
                if row >= 0 { perform(open.rows[row].action, target: open.target) }
            }
            return
        }
        if p.y < Desk.bar { barClick(p); return }
        if let kind = sheet { sheetClick(kind, p); return }
        if launcher {
            let list = launcherApps
            let cols = launcherCols
            let x0 = (size.width - CGFloat(cols) * Desk.cell.width) / 2, y0 = Desk.bar + 110
            let col = Int(floor((p.x - x0) / Desk.cell.width)), row = Int(floor((p.y - y0) / Desk.cell.height))
            launcher = false; typed = ""
            if col >= 0, col < cols, row >= 0, row * cols + col < list.count { show(list[row * cols + col].id) }
            return
        }
        let dock = dockRect
        if dock.contains(p) {
            let items = dockItems
            let i = Int(floor((p.x - dock.minX) / Desk.slot))
            if i == 0 { typed = ""; launcher = true } else if i > 0, i <= items.count {
                let id = items[i - 1].id
                if front?.id == id { minimise(id) } else { show(id) }   // the front app's own button puts it away
            }
            return
        }
        if let w = top(at: p) {
            raise(w.id)
            if p.y - w.frame.minY < Desk.title {
                let x = p.x - w.frame.minX, r = w.frame.maxX - p.x
                if x < 34 { close(w.id) } else if x < 60 { minimise(w.id) } else if x < 86 { fill(w.id) }
                else if r < 36 { snap(w.id, .right) } else if r < 72 { snap(w.id, .left) }
                else if r < 108 { perform("settings:" + w.id) }
                return
            }
            tapContent(at: p)
            return
        }
        if prefs.cards, widgetRect(1).contains(p) { show("needs"); return }
        if prefs.cards, widgetRect(0).contains(p) { sheet = .notes; unread = false; return }
        guard prefs.icons else { return }
        let rows = iconRows
        let col = Int(floor((p.x - 16) / Desk.icon)), row = Int(floor((p.y - Desk.bar - 14) / Desk.icon))
        if col >= 0, row >= 0, row < rows, col * rows + row < pinned.count { show(pinned[col * rows + row].id) }
    }

    private func barClick(_ p: CGPoint) {
        let was = sheet, listing = launcher
        sheet = nil; launcher = false
        if p.x < Desk.mark { typed = ""; launcher = !listing; return }
        var x = Desk.mark
        for (name, width) in Desk.menus {
            if p.x < x + width { popup = DeskPopup(at: CGPoint(x: x, y: Desk.bar), rows: barMenu(name), target: nil); return }
            x += width
        }
        if p.x >= size.width - Desk.clockW { sheet = was == .notes ? nil : .notes; unread = false }
        else if p.x >= size.width - Desk.clockW - Desk.quickW { sheet = was == .quick ? nil : .quick }
        else if p.x >= size.width - Desk.clockW - Desk.quickW - Desk.tasksW { sheet = was == .tasks ? nil : .tasks }
    }

    private func sheetClick(_ kind: DeskSheet, _ p: CGPoint) {
        if kind == .tasks {
            for (i, w) in taskList.enumerated() {
                let r = taskRect(i)
                guard r.contains(p) else { continue }
                if p.x > r.maxX - 40, p.y < r.minY + 34 { close(w.id); if windows.isEmpty { sheet = nil } } else { sheet = nil; show(w.id) }
                return
            }
            sheet = nil
            return
        }
        let rows = panelRows(kind), rect = panelRect(rows)
        guard rect.contains(p) else { sheet = nil; return }
        var y = rect.minY
        for row in rows {
            if p.y < y + row.height {
                if row.kind == .head { if p.x > rect.maxX - 48 { sheet = nil } }
                else if let action = row.action { if action.hasPrefix("open") { sheet = nil }; perform(action) }
                return
            }
            y += row.height
        }
    }

    /// The right button, or Right click on the phone: the window's own actions, or the desktop's.
    func context() {
        let p = cursor
        sheet = nil; launcher = false
        if p.y > Desk.bar, let w = top(at: p) {
            raise(w.id)
            // Inside the Linux picture a right click is Linux's own; the window's menu stays on its title bar.
            if w.id == "r1", let canvas, case let web = DeskWeb.r1.view, web.window != nil {
                let q = web.convert(p, from: canvas)
                if web.bounds.contains(q) { popup = nil; web.evaluateJavaScript(DeskWeb.rightClickScript(q), completionHandler: nil); return }
            }
            let rows = Array(Self.shapeRows.prefix(3)) + [DeskRow(title: "Minimise", action: "minimise"), DeskRow(title: "Close", action: "close"),
                                                          DeskRow(title: "Move to the next desktop", action: "send"),
                                                          DeskRow(title: "This app's settings", action: "settings:" + w.id)]
            popup = DeskPopup(at: p, rows: rows, target: w.id)
        } else {
            popup = DeskPopup(at: p, rows: [DeskRow(title: "All apps", action: "launcher"), DeskRow(title: "All windows", action: "tasks"),
                                            DeskRow(title: "New Browser window", action: "newweb"), DeskRow(title: "Files", action: "open:files"),
                                            DeskRow(title: "Settings", action: "settings")], target: nil)
        }
    }

    /// Escape: shuts whatever is open over the desktop, top first. In the Linux desktop it is the Esc key.
    func escape() {
        if popup != nil { popup = nil } else if sheet != nil { sheet = nil } else if launcher { launcher = false; typed = "" }
        else if front?.id == "r1" { DeskWeb.r1.linuxKey(0xFF1B) }
    }

    // MARK: inside a window

    /// A tap inside a window: a real touch down and up at the point. If touches do not land on this iOS, the control there is pressed instead.
    private func tapContent(at p: CGPoint) {
        guard let canvas else { note("click: no display window"); return }
        focus = DeskTouch.textInput(at: p, in: canvas)
        let before = DeskTouch.landed
        guard touchWorks, DeskTouch.send(.down, at: p, in: canvas) else { pressButton(at: p); return }
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            if let canvas = self.canvas { DeskTouch.send(.up, at: p, in: canvas) }
            checkLanded(after: before, at: p, tap: true)
        }
    }

    /// The older way in: press the control under the point through the page (a web view) or the screen's own list of controls.
    private func pressButton(at p: CGPoint) {
        guard let canvas, let window = canvas.window else { return }
        let hit = window.hitTest(canvas.convert(p, to: nil), with: nil) ?? canvas.hitTest(p, with: nil)   // the top thing first: a sheet lies above the desktop, and the room under it answered in its place
        var view = hit
        while let v = view {
            if let web = v as? WKWebView {
                web.evaluateJavaScript(DeskWeb.tapScript(web.convert(p, from: canvas)), completionHandler: nil)
                note("click \(Int(p.x)),\(Int(p.y)): page")
                return
            }
            view = v.superview
        }
        var found = 0
        let point = UIAccessibility.convertToScreenCoordinates(CGRect(origin: p, size: .zero), in: canvas).origin
        view = hit
        while let v = view {   // first only inside this window's own screen, so a click never lands on a window behind it
            if v.next is UINavigationController {
                if Self.activate(in: v, at: point, depth: 0, found: &found) { note("click \(Int(p.x)),\(Int(p.y)): pressed · \(found) readable items"); return }
                break
            }
            view = v.superview
        }
        let acted = Self.activate(in: window, at: point, depth: 0, found: &found)
        note("click \(Int(p.x)),\(Int(p.y)): \(acted ? "pressed" : "no answer") · \(found) readable items")
    }

    /// Walks the accessibility tree for the deepest element under the point and presses it.
    private static func activate(in object: NSObject, at point: CGPoint, depth: Int, found: inout Int) -> Bool {
        guard depth < 40 else { return false }
        var children: [NSObject] = (object.accessibilityElements as? [NSObject]) ?? []
        if children.isEmpty, let view = object as? UIView { children = view.subviews }
        for child in children.reversed() {
            if activate(in: child, at: point, depth: depth + 1, found: &found) { return true }
        }
        if object.isAccessibilityElement {
            found += 1
            if object.accessibilityFrame.contains(point), object.accessibilityActivate() { return true }
        }
        return false
    }

    /// A scroll at the cursor: moves the nearest scroll view under it.
    func scroll(dy: CGFloat) {
        guard let canvas else { return }
        var view = canvas.window?.hitTest(canvas.convert(cursor, to: nil), with: nil) ?? canvas.hitTest(cursor, with: nil)
        while let v = view {
            if let s = v as? UIScrollView, s.contentSize.height > s.bounds.height {
                let top = -s.adjustedContentInset.top
                let bottom = max(top, s.contentSize.height - s.bounds.height + s.adjustedContentInset.bottom)
                s.contentOffset.y = min(max(s.contentOffset.y + dy, top), bottom)
                return
            }
            if let web = v as? WKWebView {   // a page that does not scroll by itself: hand it the wheel (the Linux desktop)
                web.evaluateJavaScript(DeskWeb.wheelScript(web.convert(cursor, from: canvas), dy), completionHandler: nil)
                return
            }
            view = v.superview
        }
    }

    // MARK: words from the phone

    private var frontWeb: DeskWeb? {
        guard let id = front?.id, id == "web" || id.hasPrefix("web:") else { return nil }
        return DeskWeb.of(id)
    }

    /// Words typed on the phone go where the pointer last worked: the app list, the Linux desktop, a web page, Passwords, or a text box.
    @discardableResult func typeText(_ text: String) -> String? {
        guard !text.isEmpty else { return nil }
        if launcher { typed += text; return nil }
        if front?.id == "r1" { DeskWeb.r1.linuxType(text); return nil }
        if let web = frontWeb { web.insert(text); return nil }
        if front?.id == "keys", DeskVault.shared.open { DeskVault.shared.insert(text); return nil }
        if let focus, DeskTouch.type(text, into: focus) { return nil }
        return "Click a text box on the desktop first, then tap Type."
    }

    func enterKey() {
        if launcher { if let first = launcherApps.first { typed = ""; show(first.id) }; return }
        if front?.id == "r1" { DeskWeb.r1.linuxKey(0xFF0D, submit: true) }
        else if let web = frontWeb { web.enter() }
        else if front?.id == "keys", DeskVault.shared.open { DeskVault.shared.add() }
        else if let focus { DeskTouch.submit(focus) }
    }

    func deleteKey() {
        if launcher { typed = String(typed.dropLast()); return }
        if front?.id == "r1" { DeskWeb.r1.linuxKey(0xFF08) }
        else if let web = frontWeb { web.backspace() }
        else if front?.id == "keys", DeskVault.shared.open { DeskVault.shared.backspace() }
        else if let focus { DeskTouch.delete(from: focus) }
    }

    /// An address or a search, from the phone: opens in the Browser window in front, or in Browser.
    func go(_ text: String) {
        if launcher { if let first = launcherApps.first { typed = ""; show(first.id) }; return }
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if let web = frontWeb { web.go(text); return }
        show("web")
        DeskWeb.browser.go(text)
    }

    // MARK: a keyboard plugged into the phone

    /// One key of a hardware keyboard, by its standard key number. Where the phone is already typing into a box of its
    /// own, iOS has the key and this stays out of it. In the Linux window every key goes down and up as pressed, so
    /// Ctrl and Alt hold; elsewhere a key types where the phone's Type button would.
    func key(_ code: Int, _ down: Bool) {
        if code == 225 || code == 229 { shift = down; return }
        if code == 227 || code == 231 { return }
        // Command is read live, not remembered: a key-up missed while the phone was elsewhere would leave it stuck.
        let board = GCKeyboard.coalesced?.keyboardInput
        if board?.button(forKeyCode: .leftGUI)?.isPressed == true || board?.button(forKeyCode: .rightGUI)?.isPressed == true {
            if down { shortcut(code) }
            return
        }
        let linux = front?.id == "r1" && popup == nil && sheet == nil && !launcher
        // On a German, French or UK keyboard the right Alt picks a key's third character, so it is not sent on as Alt.
        let third = prefs.layout != nil && board?.button(forKeyCode: .rightAlt)?.isPressed == true
        if let held = [224: 0xFFE3, 228: 0xFFE4, 226: 0xFFE9, 230: 0xFFEA][code] {   // Ctrl and Alt
            if linux, !(code == 230 && prefs.layout != nil) { DeskWeb.r1.linuxKey(held, down: down) }
            return
        }
        if UIResponder.plFirst is UITextInput { return }
        if linux {
            let named = [40: 0xFF0D, 41: 0xFF1B, 42: 0xFF08, 43: 0xFF09, 76: 0xFFFF, 79: 0xFF53, 80: 0xFF51, 81: 0xFF54, 82: 0xFF52]
            if let symbol = named[code] { DeskWeb.r1.linuxKey(symbol, down: down) }
            else if let value = Self.character(code, shift, prefs.layout, third)?.unicodeScalars.first?.value { DeskWeb.r1.linuxKey(Int(value), down: down) }
            return
        }
        guard down else { return }
        switch code {
        case 40: enterKey()
        case 41: escape()
        case 42: deleteKey()
        case 81: scroll(dy: 60)
        case 82: scroll(dy: -60)
        default: if let c = Self.character(code, shift, prefs.layout, third) { typeText(String(c)) }
        }
    }

    /// Command with a key. Command with Tab, Space or H belongs to iOS, so the desktop uses its neighbours.
    static let shortcuts: [(String, String)] = [("Command `", "Next window"), ("Command W", "Close the window"), ("Command M", "Minimise"),
        ("Command F", "Fill the screen, or back"), ("Command Left / Right", "Left half / right half"), ("Command Up / Down", "Fill / minimise"),
        ("Command K", "All apps"), ("Command E", "All windows"), ("Command D", "Show the desktop"), ("Command N", "New Browser window"),
        ("Command R  [  ]", "Browser: load again, back, forward"), ("Command V", "Paste"), ("Command S", "Screenshot into Files"),
        ("Command ,", "Settings"), ("Command 1 to 4", "Desktop 1 to 4")]

    private func shortcut(_ code: Int) {
        switch code {
        case 53: perform("next")
        case 26: perform("close")
        case 16, 81: perform("minimise")
        case 9, 82: perform("snap:full")
        case 80: perform("snap:left")
        case 79: perform("snap:right")
        case 14: perform("launcher")
        case 8: perform("tasks")
        case 7: perform("showDesktop")
        case 17: perform("newweb")
        case 22: perform("shot")
        case 54: perform("settings")
        case 30...33: perform("space:\(code - 30)")
        case 21: frontWeb?.view.reload()
        case 47: frontWeb?.view.goBack()
        case 48: frontWeb?.view.goForward()
        case 25:
            if UIResponder.plFirst is UITextInput { return }   // the phone's own box pastes by itself
            if let text = UIPasteboard.general.string { typeText(text) }
        default: break
        }
    }

    /// The keys that differ from a US keyboard, by layout: plain, then with Shift.
    static let layouts = ["US", "UK", "German", "French"]
    private static let other: [String: [Int: (Character, Character)]] = [
        "UK": [31: ("2", "\""), 32: ("3", "£"), 52: ("'", "@"), 50: ("#", "~"), 53: ("`", "¬"), 100: ("\\", "|")],
        "German": [28: ("z", "Z"), 29: ("y", "Y"), 31: ("2", "\""), 32: ("3", "§"), 35: ("6", "&"), 36: ("7", "/"), 37: ("8", "("), 38: ("9", ")"), 39: ("0", "="),
                   45: ("ß", "?"), 46: ("´", "`"), 47: ("ü", "Ü"), 48: ("+", "*"), 50: ("#", "'"), 51: ("ö", "Ö"), 52: ("ä", "Ä"), 53: ("^", "°"),
                   54: (",", ";"), 55: (".", ":"), 56: ("-", "_"), 100: ("<", ">")],
        "French": [4: ("q", "Q"), 20: ("a", "A"), 26: ("z", "Z"), 29: ("w", "W"), 16: (",", "?"), 51: ("m", "M"),
                   30: ("&", "1"), 31: ("é", "2"), 32: ("\"", "3"), 33: ("'", "4"), 34: ("(", "5"), 35: ("-", "6"), 36: ("è", "7"), 37: ("_", "8"), 38: ("ç", "9"), 39: ("à", "0"),
                   45: (")", "°"), 46: ("=", "+"), 47: ("^", "¨"), 48: ("$", "£"), 50: ("*", "µ"), 52: ("ù", "%"), 53: ("²", "²"),
                   54: (";", "."), 55: (":", "/"), 56: ("!", "§"), 100: ("<", ">")]]

    /// The third character of a key, made with the right Alt held.
    private static let thirds: [String: [Int: Character]] = [
        "UK": [33: "€"],
        "German": [20: "@", 8: "€", 16: "µ", 31: "²", 32: "³", 36: "{", 37: "[", 38: "]", 39: "}", 45: "\\", 48: "~", 100: "|"],
        "French": [8: "€", 31: "~", 32: "#", 33: "{", 34: "[", 35: "|", 36: "`", 37: "\\", 38: "^", 39: "@", 45: "]", 46: "}", 48: "¤"]]

    /// The character a key makes, with or without Shift, on the layout chosen in Settings (US when none).
    /// With the right Alt held, a key that has no third character makes nothing.
    static func character(_ code: Int, _ shift: Bool, _ layout: String? = nil, _ third: Bool = false) -> Character? {
        if third { return thirds[layout ?? "US"]?[code] }
        if let pair = other[layout ?? "US"]?[code] { return shift ? pair.1 : pair.0 }
        if code >= 4, code <= 39 {
            return Array(shift ? "ABCDEFGHIJKLMNOPQRSTUVWXYZ!@#$%^&*()" : "abcdefghijklmnopqrstuvwxyz1234567890")[code - 4]
        }
        if code == 44 { return " " }
        let marks: [Int: (Character, Character)] = [45: ("-", "_"), 46: ("=", "+"), 47: ("[", "{"), 48: ("]", "}"), 49: ("\\", "|"), 51: (";", ":"),
                                                    52: ("'", "\""), 53: ("`", "~"), 54: (",", "<"), 55: (".", ">"), 56: ("/", "?")]
        return marks[code].map { shift ? $0.1 : $0.0 }
    }

    // MARK: picture runs

    /// Picture runs only: sets the desktop up for one picture and writes what happened to the log the run keeps.
    func runDemo() async {
        guard ProcessInfo.processInfo.arguments.contains("-simLink") else { return }
        for _ in 0..<30 where demo == nil { try? await Task.sleep(for: .milliseconds(100)) }   // the link can arrive after the preview is up (run 49278540390)
        guard let demo else { return }
        self.demo = nil
        switch demo {
        case "launcher": launcher = true
        case "tasks": show("status"); show("files"); show("web"); sheet = .tasks
        case "quick": show("status"); sheet = .quick
        case "notes": addNote("Connection is back."); sheet = .notes; unread = false
        case "settings": show("settings")
        case "keys": show("keys")
        case "menu": show("status"); popup = DeskPopup(at: CGPoint(x: Desk.mark + 64, y: Desk.bar), rows: barMenu("View"), target: nil)
        case "quarters": show("status"); snap("status", .tl); show("files"); snap("files", .bl); show("web"); snap("web", .right)
        case "tour": await tour()
        case "apps": await appsTour()
        default: await touchDemo()
        }
        NSLog("route: desktop %@, windows %ld, size %ld x %ld, touches %@", demo, windows.count, Int(size.width), Int(size.height), touchWorks ? "land" : "do not land")
    }

    /// Opens every app in a window, one at a time, clicks in its middle and keeps a picture of each (his word 12-14:
    /// "I need everything and every app to work"). The log says which apps drew a screen and which said what they lack.
    private func appsTour() async {
        let dir = DeskFiles.root.appendingPathComponent("desk-shots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var lines: [String] = []
        for (n, item) in apps.enumerated() {
            windows = []; sheet = nil; popup = nil; launcher = false
            show(item.id)
            if item.id == "prog" { close("r1") }
            fill(item.id)
            try? await Task.sleep(for: .milliseconds(3000))
            let lacks = AppModel.shared.sections.first(where: { $0.id == item.id })?.readiness.plDetail
            picture(dir.appendingPathComponent(String(format: "app-%02d-%@", n + 1, item.id) + ".png"))
            let before = DeskTouch.landed
            cursor = CGPoint(x: size.width / 2, y: size.height / 2)
            click()
            try? await Task.sleep(for: .milliseconds(900))
            lines.append("\(item.id): " + (lacks.map { "says it lacks: \($0)" } ?? "drew its screen") + " · click \(DeskTouch.landed > before ? "landed" : "did not land")")
            picture(dir.appendingPathComponent(String(format: "app-%02d-%@", n + 1, item.id) + "-clicked.png"))
        }
        try? (lines.joined(separator: "\n") + "\n").write(to: dir.appendingPathComponent("apps-log.txt"), atomically: true, encoding: .utf8)
    }

    /// A picture of the whole desktop as it is drawn now, kept as a file.
    private func picture(_ file: URL) {
        guard let canvas else { return }
        let image = UIGraphicsImageRenderer(bounds: canvas.bounds).image { _ in canvas.drawHierarchy(in: canvas.bounds, afterScreenUpdates: true) }
        try? image.pngData()?.write(to: file)
    }

    /// Both picture runs on the phone itself, into Files, desk-shots (his word 12-15: the tours run on his phone once it is
    /// plugged in). Started from Settings, or by a file named run.txt put in desk-shots from the computer.
    func runTours() async {
        guard !touring else { return }
        touring = true
        let kept = windows
        addNote("Taking pictures of every screen. About four minutes; leave the pointer alone.")
        await tour()
        await appsTour()
        windows = kept; sheet = nil; popup = nil; launcher = false
        touring = false
        addNote("Pictures done. Open Files, desk-shots.")
    }

    private func watchForTour() {
        guard tourWatch == nil else { return }
        tourWatch = Task { [weak self] in
            let ask = DeskFiles.root.appendingPathComponent("desk-shots/run.txt")
            while let self, self.connected {
                if FileManager.default.fileExists(atPath: ask.path) {
                    try? FileManager.default.removeItem(at: ask)
                    await self.runTours()
                }
                try? await Task.sleep(for: .seconds(3))
            }
            self?.tourWatch = nil
        }
    }

    /// One picture run for every surface: sets each one up, waits for it to draw and keeps a picture of the desktop in
    /// Documents/desk-shots, which the run collects. (Nine separate launches ran past the run's time limit, run 49328886066.)
    private func tour() async {
        let dir = DeskFiles.root.appendingPathComponent("desk-shots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func keep(_ name: String) async {
            try? await Task.sleep(for: .milliseconds(2500))
            picture(dir.appendingPathComponent(name + ".png"))
        }
        func clear() { windows = []; sheet = nil; popup = nil; launcher = false }
        await touchDemo()
        await keep("1-click-in-files")
        clear(); show("status"); snap("status", .tl); show("files"); snap("files", .bl); show("web"); snap("web", .right)
        await keep("2-quarters")
        sheet = .tasks
        await keep("3-all-windows")
        sheet = .quick
        await keep("4-quick-settings")
        addNote("Connection is back."); sheet = .notes; unread = false
        await keep("5-notifications")
        sheet = nil; popup = DeskPopup(at: CGPoint(x: Desk.mark + 64, y: Desk.bar), rows: barMenu("View"), target: nil)
        await keep("6-view-menu")
        clear(); show("settings")
        await keep("7-settings")
        if let w = windows.first(where: { $0.id == "settings" }) {   // a click on the first switch: wide windows goes off if the click lands
            let before = prefs.wide
            cursor = CGPoint(x: w.frame.midX, y: w.frame.minY + Desk.title + 78)
            click()
            try? await Task.sleep(for: .milliseconds(900))
            note("settings click: wide windows \(before) to \(prefs.wide)")
            if prefs.wide != before { prefs.wide = before; prefs.save() }
        }
        clear(); show("keys")
        if let w = windows.first(where: { $0.id == "keys" }) {
            #if targetEnvironment(simulator)   // on a phone every click here would ask for Face ID, so the locked screen is pictured as it is
            cursor = CGPoint(x: w.frame.midX, y: w.frame.midY)
            for dy in stride(from: CGFloat(-40), through: 60, by: 12) where !DeskVault.shared.open {
                cursor.y = w.frame.midY + dy
                click()
                try? await Task.sleep(for: .milliseconds(700))
            }
            note("passwords unlock by click: \(DeskVault.shared.open)")
            #else
            _ = w
            #endif
        }
        await keep("8-passwords")
        clear(); typed = ""; launcher = true
        await keep("9-all-apps")
        clear(); show("calendar"); show("house"); show("practice")
        await keep("10-three-apps")
        popup = DeskPopup(at: CGPoint(x: Desk.mark + 8, y: Desk.bar), rows: barMenu("File"), target: nil)
        await keep("11-file-menu")
        popup = DeskPopup(at: CGPoint(x: Desk.mark + 120, y: Desk.bar), rows: barMenu("Window"), target: nil)
        await keep("12-window-menu")
        clear(); perform("space:1"); show("files")
        await keep("13-desktop-2")
        perform("space:0"); clear(); show("status"); show("files"); snap("files", .left)
        await keep("14-snap-pairs-the-other")
        clear(); launcher = true; typed = "pa"
        await keep("15-search-all-apps")
        clear(); show("web"); fill("web")
        await keep("16-browser-filled")
        clear(); show("paint")
        await keep("17-paint-window")
        clear(); show("files"); show("house"); perform("showDesktop")
        await keep("18-show-desktop")
        clear(); show("r1")
        await keep("19-linux-window")
        clear(); show("status"); sheet = .quick
        await keep("20-tray-with-music")
        clear()
        let text = log.joined(separator: "\n") + "\ntouches \(touchWorks ? "land" : "do not land") · landed count \(DeskTouch.landed)\n"
        try? text.write(to: dir.appendingPathComponent("desk-log.txt"), atomically: true, encoding: .utf8)
    }

    /// Walks down the Files window clicking until a file opens in the viewer: proof that a click inside a window does something.
    private func touchDemo() async {
        show("web"); show("status"); show("files")
        try? await Task.sleep(for: .seconds(5))
        var tried: [String] = []
        if let w = windows.first(where: { $0.id == "files" }) {
            for dy in stride(from: CGFloat(90), through: 260, by: 14) {
                cursor = CGPoint(x: w.frame.minX + 120, y: w.frame.minY + dy)
                click()
                try? await Task.sleep(for: .milliseconds(800))
                let opened = windows.contains { $0.id == "view" }
                tried.append("\(Int(dy)):\(opened ? "opened" : "no")")
                if opened { break }
            }
        }
        note("files rows " + tried.joined(separator: " ") + (touchWorks ? " · real touches" : " · buttons only"))
    }

    // MARK: devices and status

    /// SwiftUI only lists what is on a screen (buttons, rows) once the system says something wants to read it; without that the
    /// button-pressing fallback finds nothing (run 49263617518: "0 readable items"). This is the switch the system's own
    /// screen tests turn on. It is not a public call: if a later iOS drops it, this does nothing.
    static func wakeReadableItems() {
        typealias Switch = @convention(c) (Int32) -> Void
        guard let lib = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW), let sym = dlsym(lib, "_AXSSetAutomationEnabled") else {
            DesktopState.shared.note("readable items: switch not found")
            return
        }
        unsafeBitCast(sym, to: Switch.self)(1)
    }

    /// Looks for a mouse and a keyboard every 2 seconds while the desktop is up, and starts the tray's readings.
    func watchDevices() {
        watchForTour()
        Self.wakeReadableItems()
        if !DeskTouch.ready { touchWorks = false; note("touch sending is not on this iOS: pressing buttons instead") }
        loadWallpaper()
        restoreLayout()
        UIApplication.shared.isIdleTimerDisabled = true   // a sleeping phone would black the display out
        startStatus()
        guard watcher == nil else { return }
        watcher = Task { [weak self] in
            while let self, self.connected {
                self.readDevices()
                try? await Task.sleep(for: .seconds(2))
            }
            self?.watcher = nil
        }
    }

    private func startStatus() {
        guard monitor == nil else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        readBattery()
        for name in [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in DesktopState.shared.readBattery() }
            }
        }
        let made = NWPathMonitor()
        made.pathUpdateHandler = { path in
            let ok = path.status == .satisfied
            Task { @MainActor in DesktopState.shared.setOnline(ok) }
        }
        made.start(queue: DispatchQueue(label: "desktop.path"))
        monitor = made
    }

    private func readBattery() {
        let device = UIDevice.current
        battery = device.batteryLevel
        charging = device.batteryState == .charging || device.batteryState == .full
        let low = battery >= 0 && battery <= 0.2 && !charging
        if low && !lowTold { addNote("Battery is at \(Int((battery * 100).rounded()))%.") }
        lowTold = low
    }

    private func setOnline(_ ok: Bool) {
        if onlineKnown, ok != online { addNote(ok ? "Connection is back." : "Connection lost.") }
        onlineKnown = true
        online = ok
    }

    private func readDevices() {
        let all = GCMouse.mice()
        if all.count != mice { mice = all.count; note("mouse: \(all.count) found") }
        let hasKeys = GCKeyboard.coalesced != nil
        if hasKeys != keyboard { keyboard = hasKeys; note("keyboard: \(hasKeys ? "found" : "none")"); keysAttached = false }
        if hasKeys, !keysAttached, let input = GCKeyboard.coalesced?.keyboardInput {
            keysAttached = true
            input.keyChangedHandler = { _, _, code, pressed in
                let raw = code.rawValue
                Task { @MainActor in DesktopState.shared.key(raw, pressed) }
            }
        }
        for mouse in all where !attached.contains(ObjectIdentifier(mouse)) {
            attached.insert(ObjectIdentifier(mouse))
            guard let input = mouse.mouseInput else { continue }
            input.mouseMovedHandler = { _, dx, dy in
                Task { @MainActor in
                    let s = DesktopState.shared
                    s.mouseEvents += 1
                    s.move(dx: CGFloat(dx), dy: CGFloat(-dy))
                }
            }
            input.leftButton.pressedChangedHandler = { _, _, pressed in
                Task { @MainActor in if pressed { DesktopState.shared.press() } else { DesktopState.shared.release() } }
            }
            input.rightButton?.pressedChangedHandler = { _, _, pressed in
                Task { @MainActor in if pressed { DesktopState.shared.context() } }
            }
            input.scroll.valueChangedHandler = { _, _, y in
                Task { @MainActor in DesktopState.shared.scroll(dy: CGFloat(-y) * 14) }
            }
        }
    }
}

extension UIResponder {
    private static weak var plFound: UIResponder?
    /// What the phone's keyboard is typing into right now, if anything.
    static var plFirst: UIResponder? {
        plFound = nil
        UIApplication.shared.sendAction(#selector(plMark), to: nil, from: nil, for: nil)
        return plFound
    }
    @objc private func plMark() { UIResponder.plFound = self }
}

/// The desktop's window, on the display or as the phone preview. It counts the touch events it is given, which is how the
/// desktop knows its own sent touches land. As the preview, a real finger passes through it; only our own touch is let in.
final class DesktopWindow: UIWindow {
    var passFingers = false

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if passFingers, event != nil, Date() > DeskTouch.expectUntil { return nil }
        return super.hitTest(point, with: event)
    }

    override func sendEvent(_ event: UIEvent) {
        if event.type == .touches {
            DeskTouch.landed += 1
            let state = DesktopState.shared
            if let touch = event.allTouches?.first, let canvas = state.canvas, DeskTouch.landed <= 6 || !state.touchWorks {
                let p = touch.location(in: canvas)
                state.note("touch landed at \(Int(p.x)),\(Int(p.y)), pointer at \(Int(state.cursor.x)),\(Int(state.cursor.y))")
            }
            if !state.touchWorks { state.touchWorks = true }   // they do land, only late: go back to real touches
        }
        super.sendEvent(event)
    }
}

/// Holds the desktop on the display. iOS gives an outside display no rotation or size setting of its own, so the desktop
/// has them: the picture is drawn at its own size inside this view, then turned and enlarged to fill the display
/// (his ask 12-14: his second display hangs upside down).
final class DeskStage: UIViewController {
    let host: UIViewController
    private let clear: Bool
    private var sheetHome: [ObjectIdentifier: String] = [:]   // which window each open sheet belongs to

    init<Content: View>(_ content: Content, clear: Bool = false) {
        let hosting = UIHostingController(rootView: content)
        hosting.safeAreaRegions = []   // the desktop stays put when a box takes the phone's keyboard (it slid up, his screenshot 12-14)
        host = hosting
        self.clear = clear
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = clear ? .clear : .black
        if clear { host.view.backgroundColor = .clear }
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        guard !clear else { return }
        let poll = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] timer in
            guard let stage = self else { timer.invalidate(); return }
            MainActor.assumeIsolated { stage.fitSheets() }
        }
        poll.tolerance = 0.1   // a few looks a second is enough for a sheet; the slack lets the system batch the wake-ups
    }

    /// iOS puts a sheet, an alert or a picker over the whole display and outside the turn and size above, so on a display
    /// that hangs upside down it came out upside down. Each one is moved into the window that was in front when it opened,
    /// and given the desktop's turn. Looked for a few times a second: iOS gives no moment to hook.
    private func fitSheets() {
        let state = DesktopState.shared
        guard state.prefs.loose != true else { return }
        var seen = Set<ObjectIdentifier>()
        var next = presentedViewController
        while let shown = next {
            next = shown.presentedViewController
            guard let box = shown.presentationController?.containerView else { continue }
            let key = ObjectIdentifier(shown)
            seen.insert(key)
            if sheetHome[key] == nil { sheetHome[key] = state.front?.id ?? "" }
            var rect = state.windows.first { $0.id == sheetHome[key] && !$0.hidden }?.frame ?? state.area
            rect.origin.y += Desk.title
            rect.size.height -= Desk.title
            if rect.width < 380 || rect.height < 380 { rect = state.area }   // too small to hold a sheet: the whole work area
            let centre = host.view.convert(CGPoint(x: rect.midX, y: rect.midY), to: view)
            if box.bounds.size != rect.size || abs(box.center.x - centre.x) > 0.5 || abs(box.center.y - centre.y) > 0.5 || box.transform != host.view.transform {
                box.transform = .identity
                box.bounds = CGRect(origin: .zero, size: rect.size)
                box.center = centre
                box.transform = host.view.transform
                box.clipsToBounds = true
                box.setNeedsLayout()
            }
        }
        sheetHome = sheetHome.filter { seen.contains($0.key) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        arrange()
    }

    func arrange() {
        let state = DesktopState.shared
        let full = view.bounds.size
        guard full.width > 0, full.height > 0 else { return }
        let zoom = min(max(state.prefs.zoom, 1), 2)
        let sideways = state.prefs.rotation == 90 || state.prefs.rotation == 270
        let logical = CGSize(width: (sideways ? full.height : full.width) / zoom, height: (sideways ? full.width : full.height) / zoom)
        host.view.transform = .identity
        host.view.bounds = CGRect(origin: .zero, size: logical)
        host.view.center = CGPoint(x: full.width / 2, y: full.height / 2)
        host.view.transform = CGAffineTransform(rotationAngle: CGFloat(state.prefs.rotation) * .pi / 180).scaledBy(x: zoom, y: zoom)
        if state.displaySize != full { state.displaySize = full }
        if state.size != logical { state.size = logical }
    }
}

/// The scene iOS connects on the display once the accessory below is registered.
final class DesktopSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var pointer: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        if DesktopState.shared.prefs.mirror == true { DesktopState.shared.note("mirror is set: no desktop drawn on the display"); return }
        let window = DesktopWindow(windowScene: windowScene)
        let stage = DeskStage(DesktopView())
        window.rootViewController = stage
        let tipStage = DeskStage(DeskPointerView(), clear: true)
        let tip = UIWindow(windowScene: windowScene)
        tip.isUserInteractionEnabled = false
        tip.backgroundColor = .clear
        tip.rootViewController = tipStage
        tip.windowLevel = .alert + 1
        tip.isHidden = false
        pointer = tip
        window.isHidden = false   // shown, never key: the phone's window keeps the keyboard
        self.window = window
        let state = DesktopState.shared
        if state.previewing { state.setPreview(false) }   // a real display replaces the preview
        state.stage = stage
        state.pointerStage = tipStage
        state.canvas = stage.host.view
        state.displaySize = windowScene.coordinateSpace.bounds.size
        state.size = state.displaySize
        stage.loadViewIfNeeded()
        stage.view.frame = window.bounds
        stage.arrange()
        state.cursor = CGPoint(x: state.size.width / 2, y: state.size.height / 2)
        state.connected = true
        state.padShown = true
        state.touchWorks = true   // a new display: find out again whether touches land on it
        state.note("display connected \(Int(state.size.width)) x \(Int(state.size.height))")
        state.watchDevices()
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        window = nil
        pointer = nil
        DesktopState.shared.connected = false
        UIApplication.shared.isIdleTimerDisabled = false
        DesktopState.shared.note("display disconnected")
    }
}

/// Registers the display accessory from a view controller in the main interface, as iOS 27 requires.
private final class DesktopAccessoryController: UIViewController {
    private var registration: AnyObject?

    override func viewDidLoad() {
        super.viewDidLoad()
        if #available(iOS 27.0, *) {
            let configuration = UISceneConfiguration()
            configuration.delegateClass = DesktopSceneDelegate.self
            registration = registerSceneAccessory(UISceneAccessory.externalNonInteractive(sceneConfiguration: configuration))
        }
    }
}

struct DesktopAccessory: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController { DesktopAccessoryController() }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

/// The pointer, in its own view so moving it redraws nothing else.
/// The pointer's own layer. It sits in a window above the desktop's, so a sheet, an alert or a menu an app opens
/// does not cover it (found reading the code 12-14: the pointer was drawn under anything an app presented).
struct DeskPointerView: View {
    var body: some View {
        let size = DesktopState.shared.size
        ZStack(alignment: .topLeading) { DeskCursor(); DeskCarry() }
            .frame(width: size.width, height: size.height)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

private struct DeskCarry: View {
    var body: some View {
        let state = DesktopState.shared
        if let file = state.carrying {
            Label(file.lastPathComponent, systemImage: "doc")
                .font(.pl(size: 13, weight: .medium)).lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.thinMaterial, in: Capsule())
                .frame(width: 220, alignment: .leading)
                .position(x: state.cursor.x + 130, y: state.cursor.y + 34)
                .accessibilityHidden(true)
        }
    }
}

private struct DeskCursor: View {
    var body: some View {
        let p = DesktopState.shared.cursor
        Image(systemName: "cursorarrow")
            .font(.pl(size: 24, weight: .semibold))
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 2)
            .position(x: p.x + 8, y: p.y + 11)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The month in the notifications panel, today marked.
private struct DeskMonth: View {
    var body: some View {
        let calendar = Calendar.current, now = Date()
        let first = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        let lead = calendar.component(.weekday, from: first) - 1
        let days = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        let today = calendar.component(.day, from: now)
        VStack(spacing: 2) {
            Text(now, format: .dateTime.month(.wide).year()).font(.pl(size: 14, weight: .semibold)).frame(height: 28)
            HStack(spacing: 0) {
                ForEach(Array(["S", "M", "T", "W", "T", "F", "S"].enumerated()), id: \.offset) { _, name in
                    Text(name).font(.pl(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            .frame(height: 20)
            ForEach(0..<6, id: \.self) { week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        dayCell(week * 7 + column - lead + 1, days: days, today: today)
                    }
                }
                .frame(height: 24)
            }
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder private func dayCell(_ day: Int, days: Int, today: Int) -> some View {
        if day >= 1, day <= days {
            Text("\(day)")
                .font(.pl(size: 12, weight: day == today ? .bold : .regular))
                .foregroundStyle(day == today ? Color.black : Color.primary)
                .frame(width: 26, height: 22)
                .background(day == today ? PLTone.accent : Color.clear, in: Capsule())
                .frame(maxWidth: .infinity)
        } else {
            Color.clear.frame(maxWidth: .infinity)
        }
    }
}

/// What the display shows: the ground with icons and two cards, every open app in its own window, a top bar with menus and a
/// tray, a dock, the app list, the panels, the pointer. The desktop's own furniture takes no touch: `DesktopState.click` reads
/// the same sizes this view draws with.
struct DesktopView: View {
    private var state: DesktopState { DesktopState.shared }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ground
            if state.prefs.icons { icons }
            if state.prefs.cards { cards }
            ZStack(alignment: .topLeading) {
                ForEach(state.windows.filter { !$0.hidden }) { w in
                    windowView(w).zIndex(Double(w.z))
                }
            }
            .frame(width: state.size.width, height: state.size.height)
            bar
            dock
            if state.launcher { launcher }
            if let kind = state.sheet { sheetView(kind) }
            if let open = state.popup { popupView(open) }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder private var ground: some View {
        if let picture = state.wall {
            Image(uiImage: picture).resizable().scaledToFill()
                .frame(width: state.size.width, height: state.size.height).clipped()
                .ignoresSafeArea().accessibilityHidden(true)
        } else {
            Backdrop().ignoresSafeArea()
        }
    }

    private func mark(_ app: DeskApp, size: CGFloat) -> some View {
        Image(systemName: app.symbol)
            .font(.pl(size: size * 0.46, weight: .medium))
            .foregroundStyle(PLTone.accent)
            .frame(width: size, height: size)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }

    private var bar: some View {
        HStack(spacing: 0) {
            Text("PL").font(.pl(size: 15, weight: .bold)).foregroundStyle(PLTone.accent).frame(width: Desk.mark)
            ForEach(Desk.menus, id: \.0) { item in
                Text(item.0).font(.pl(size: 14)).frame(width: item.1)
            }
            Text(state.front.flatMap { state.app($0.id)?.title } ?? "PL Desktop").font(.pl(size: 14, weight: .semibold)).padding(.leading, 8)
            Spacer(minLength: 8)
            Image(systemName: "square.on.square").font(.pl(size: 13)).frame(width: Desk.tasksW)
            Text(state.trayText).font(.pl(size: 13).monospacedDigit()).lineLimit(1).frame(width: Desk.quickW)
            HStack(spacing: 6) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(context.date, format: .dateTime.weekday().month().day().hour().minute()).font(.pl(size: 13).monospacedDigit()).lineLimit(1)
                }
                if state.unread || !state.waitingApps.isEmpty { Circle().fill(PLTone.accent).frame(width: 7, height: 7) }
            }
            .frame(width: Desk.clockW)
        }
        .frame(width: state.size.width, height: Desk.bar)
        .background(.ultraThinMaterial)
        .position(x: state.size.width / 2, y: Desk.bar / 2)
    }

    private func popupView(_ open: DeskPopup) -> some View {
        let rect = state.popupRect(open)
        return VStack(spacing: 0) {
            ForEach(Array(open.rows.enumerated()), id: \.offset) { _, row in
                Text(row.title).font(.pl(size: 14)).lineLimit(1).padding(.horizontal, 14)
                    .frame(width: Desk.menuW, height: Desk.menuRow, alignment: .leading)
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
        .position(x: rect.midX, y: rect.midY)
    }

    @ViewBuilder private func sheetView(_ kind: DeskSheet) -> some View {
        if kind == .tasks { tasks } else { panel(kind) }
    }

    private var tasks: some View {
        let list = state.taskList
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(.ultraThickMaterial).padding(.top, Desk.bar)
            Text(list.isEmpty ? "No windows are open. Click anywhere to go back." : "All windows · click one to bring it forward · click anywhere else to go back")
                .font(.pl(size: 17, weight: .medium)).foregroundStyle(.secondary)
                .position(x: state.size.width / 2, y: Desk.bar + 50)
            ForEach(Array(list.enumerated()), id: \.element.id) { i, w in
                taskCard(w, state.taskRect(i))
            }
        }
        .frame(width: state.size.width, height: state.size.height)
    }

    private func taskCard(_ w: DeskWindow, _ rect: CGRect) -> some View {
        let item = state.app(w.id) ?? DeskApp(id: w.id, title: w.id, symbol: "macwindow")
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(item.title).font(.pl(size: 13, weight: .semibold)).lineLimit(1).padding(.leading, 12)
                Spacer(minLength: 4)
                Image(systemName: "xmark").font(.pl(size: 11, weight: .bold)).frame(width: 40, height: 34)
            }
            .frame(height: 34)
            if let shot = state.shots[w.id] {
                Image(uiImage: shot).resizable().scaledToFit().padding(.horizontal, 8).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
            } else {
                mark(item, size: 58).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(w.hidden ? "Minimised" : " ").font(.pl(size: 11)).foregroundStyle(.secondary).padding(.bottom, 8)
        }
        .frame(width: rect.width, height: rect.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: PLRadius.row, style: .continuous))
        .position(x: rect.midX, y: rect.midY)
    }

    private func panel(_ kind: DeskSheet) -> some View {
        let rows = state.panelRows(kind), rect = state.panelRect(rows)
        return VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                panelRow(row).frame(width: rect.width, height: row.height)
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: PLRadius.row, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 20, y: 8)
        .position(x: rect.midX, y: rect.midY)
    }

    @ViewBuilder private func panelRow(_ row: DeskPanelRow) -> some View {
        switch row.kind {
        case .head:
            HStack(spacing: 0) {
                Text(row.text).font(.pl(size: 16, weight: .semibold)).padding(.leading, 14)
                Spacer()
                Image(systemName: "xmark").font(.pl(size: 12, weight: .bold)).frame(width: 48, height: 42)
            }
        case .info:
            Text(row.text).font(.pl(size: 13)).foregroundStyle(.secondary).lineLimit(2)
                .padding(.horizontal, 14).frame(maxWidth: .infinity, alignment: .leading)
        case .button:
            Text(row.text).font(.pl(size: 14)).lineLimit(1).padding(.horizontal, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.horizontal, 10).padding(.vertical, 3)
        case .month:
            DeskMonth()
        }
    }

    private var dock: some View {
        let items = state.dockItems, rect = state.dockRect
        return HStack(spacing: 0) {
            Image(systemName: "square.grid.3x3.fill").font(.pl(size: 22)).frame(width: Desk.slot, height: Desk.dock)
            ForEach(items) { item in
                VStack(spacing: 3) {
                    mark(item, size: 40)
                    Circle().fill(state.windows.contains { $0.id == item.id } ? PLTone.accent : Color.clear).frame(width: 5, height: 5)
                }
                .frame(width: Desk.slot, height: Desk.dock)
            }
        }
        .frame(width: rect.width, height: rect.height)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .position(x: rect.midX, y: rect.midY)
    }

    private var icons: some View {
        let rows = state.iconRows
        return ZStack(alignment: .topLeading) {
            ForEach(Array(state.pinned.enumerated()), id: \.element.id) { i, item in
                VStack(spacing: 5) {
                    mark(item, size: 52)
                    Text(item.title).font(.pl(size: 12, weight: .medium)).lineLimit(1).shadow(color: .black.opacity(0.6), radius: 2)
                }
                .frame(width: Desk.icon - 6, height: Desk.icon - 6)
                .position(x: 16 + CGFloat(i / rows) * Desk.icon + Desk.icon / 2, y: Desk.bar + 14 + CGFloat(i % rows) * Desk.icon + Desk.icon / 2)
            }
        }
        .frame(width: state.size.width, height: state.size.height)
    }

    private var cards: some View {
        let clock = state.widgetRect(0), needs = state.widgetRect(1)
        let waiting = AppModel.shared.sections.first { $0.id == "needs" }?.badge ?? 0
        return ZStack(alignment: .topLeading) {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.date, style: .time).font(.pl(size: 40, weight: .semibold).monospacedDigit())
                    Text(context.date, format: .dateTime.weekday(.wide).month(.wide).day()).font(.pl(size: 14)).foregroundStyle(.secondary)
                }
                .padding(16).frame(width: clock.width, height: clock.height, alignment: .leading)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .position(x: clock.midX, y: clock.midY)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(waiting)").font(.pl(size: 40, weight: .semibold).monospacedDigit())
                Text(waiting == 1 ? "thing needs you · click to open" : "things need you · click to open").font(.pl(size: 14)).foregroundStyle(.secondary)
            }
            .padding(16).frame(width: needs.width, height: needs.height, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .position(x: needs.midX, y: needs.midY)
        }
        .frame(width: state.size.width, height: state.size.height)
    }

    private var launcher: some View {
        let list = state.launcherApps
        let cols = state.launcherCols
        let x0 = (state.size.width - CGFloat(cols) * Desk.cell.width) / 2, y0 = Desk.bar + 110
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(.ultraThickMaterial).padding(.top, Desk.bar)
            Text(state.typed.isEmpty ? "All apps · click one to open · click anywhere else to close · type on your phone to search" : "Showing: \(state.typed)")
                .font(.pl(size: 17, weight: .medium)).foregroundStyle(.secondary)
                .position(x: state.size.width / 2, y: Desk.bar + 60)
            if list.isEmpty {
                Text("No app has that name. Click anywhere to close.").font(.pl(size: 17))
                    .position(x: state.size.width / 2, y: y0 + 60)
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, item in
                VStack(spacing: 8) {
                    mark(item, size: 64)
                    Text(item.title).font(.pl(size: 14, weight: .medium)).lineLimit(1)
                }
                .frame(width: Desk.cell.width, height: Desk.cell.height)
                .position(x: x0 + CGFloat(i % cols) * Desk.cell.width + Desk.cell.width / 2, y: y0 + CGFloat(i / cols) * Desk.cell.height + Desk.cell.height / 2)
            }
        }
        .frame(width: state.size.width, height: state.size.height)
    }

    private func windowView(_ w: DeskWindow) -> some View {
        let whole = w.back != nil
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: 8)
                ForEach(Array(zip(["xmark", "minus", "arrow.up.left.and.arrow.down.right"], [Color.red, Color.yellow, Color.green])), id: \.0) { name, tint in
                    Image(systemName: name).font(.pl(size: 9, weight: .heavy)).foregroundStyle(.black.opacity(0.6))
                        .frame(width: 18, height: 18).background(tint, in: Circle()).frame(width: 26)
                }
                Spacer(minLength: 4)
                Text(state.app(w.id)?.title ?? w.id).font(.pl(size: 14, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "gearshape").frame(width: 36)
                Image(systemName: "rectangle.lefthalf.filled").frame(width: 36)
                Image(systemName: "rectangle.righthalf.filled").frame(width: 36)
            }
            .frame(height: Desk.title)
            .background(.thinMaterial)
            DeskContent(id: w.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(HouseGround())
        }
        .frame(width: w.frame.width, height: w.frame.height)
        .clipShape(RoundedRectangle(cornerRadius: whole ? 0 : 12, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "arrow.down.right").font(.pl(size: 10, weight: .bold)).foregroundStyle(.secondary).padding(5)
        }
        .shadow(color: .black.opacity(0.45), radius: whole ? 0 : 24, y: 10)
        .position(x: w.frame.midX, y: w.frame.midY)
    }
}

/// What is inside one window: a PL DEV section's own screen, or one of the desktop's apps.
private struct DeskContent: View {
    let id: String

    var body: some View {
        if id == "web" || id.hasPrefix("web:") {
            DeskBrowser(id: id)
        } else if id == "files" {
            DeskFiles()
        } else if id == "r1" {
            DeskR1()
        } else if id == "view" {
            DeskWebView(web: DeskWeb.viewer.view)
        } else if id == "keys" {
            DeskKeys()
        } else if id == "settings" {
            DeskSettings()
        } else if let section = SectionRegistry.section(id) {
            if let missing = AppModel.shared.sections.first(where: { $0.id == id })?.readiness.plDetail {
                Text(missing).font(.pl(size: 15)).multilineTextAlignment(.center).padding(24)
            } else {
                NavigationStack { section.makeRoot(model: AppModel.shared) }
                    .environment(\.onDesk, true)   // its menus open as sheets here (DeskMenu.swift)
            }
        } else {
            Text("This build does not have that app.").padding(24)
        }
    }
}

/// The trackpad surface: drag to move the pointer, tap to click, tap then touch again and drag to hold the button down.
struct DeskTrack: View {
    var radius: CGFloat = 12
    var hint = false
    private var state: DesktopState { DesktopState.shared }
    @State private var last = CGSize.zero
    @State private var travelled: CGFloat = 0
    @State private var touching = false
    @State private var holding = false
    @State private var lastTap = Date.distantPast

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(.white.opacity(0.12))
            .overlay {
                if hint {
                    Text("Drag to move · tap to click\nTap, then touch again and drag to pull or draw")
                        .font(Font.pl(.footnote)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if !touching {   // a second touch straight after a tap holds the button down
                            touching = true
                            // a real mouse is attached (iOS turns its click into a touch here through AssistiveTouch): the press is the button, held until it lifts
                            if state.mice > 0 || Date().timeIntervalSince(lastTap) < 0.4 { holding = true; state.press() }
                        }
                        let dx = g.translation.width - last.width, dy = g.translation.height - last.height
                        last = g.translation
                        travelled += abs(dx) + abs(dy)
                        if state.mice == 0 { state.move(dx: dx * state.prefs.speed, dy: dy * state.prefs.speed) }   // the mouse's own movement already moves the pointer; moving twice made it jump
                    }
                    .onEnded { _ in
                        if holding { state.release() } else if travelled < 6 { state.click(); lastTap = Date() }
                        touching = false; holding = false
                        last = .zero; travelled = 0
                    }
            )
            .accessibilityLabel("Trackpad. Drag to move the pointer, tap to click.")
    }
}

struct DeskScrollStrip: View {
    var radius: CGFloat = 12
    @State private var lastScroll: CGFloat = 0

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(.white.opacity(0.12))
            .overlay { Image(systemName: "arrow.up.and.down").font(Font.pl(.caption)).foregroundStyle(.secondary) }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        DesktopState.shared.scroll(dy: -(g.translation.height - lastScroll) * 3)
                        lastScroll = g.translation.height
                    }
                    .onEnded { _ in lastScroll = 0 }
            )
            .accessibilityLabel("Scroll strip")
    }
}

/// The phone's side: a small trackpad, a scroll strip, and the controls.
/// `compact` is the preview's pad (its own small window); the other sits at the bottom of the phone while a real display is
/// connected and PL Desktop is not the screen in front.
struct DesktopPad: View {
    var compact = false
    private var state: DesktopState { DesktopState.shared }

    var body: some View {
        if compact {
            if state.padShown { pad } else { chip }
        } else if state.connected && !state.previewing && !state.appOpen {
            if state.padShown {   // a display is connected: the whole phone becomes the trackpad and keyboard, in any screen (his words 12-21)
                ZStack { Backdrop().ignoresSafeArea(); DesktopFullPad(onHide: { state.padShown = false }) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { chip.padding(.bottom, 12) }
        }
    }

    private var chip: some View {
        Button { state.padShown = true; state.placePad() } label: {
            Label("Trackpad", systemImage: "hand.point.up.left").frame(minHeight: PLMetric.touch)
        }
        .buttonStyle(.borderedProminent)
    }

    private var pad: some View {
        VStack(alignment: .leading, spacing: 6) {
            if compact && state.typing { DesktopTypeRow(compact: true) }
            HStack(spacing: 0) {
                Menu {
                    ForEach(state.apps) { m in
                        Button(m.title) { state.show(m.id) }
                    }
                } label: { Image(systemName: "macwindow").frame(width: 44, height: 44) }
                .accessibilityLabel("Open an app in a window")
                if compact {
                    Button { state.typing.toggle(); state.placePad() } label: { Image(systemName: "keyboard").frame(width: 44, height: 44) }
                        .accessibilityLabel(state.typing ? "Hide the typing row" : "Type for the desktop")
                }
                Button { state.context() } label: { Image(systemName: "contextualmenu.and.cursorarrow").frame(width: 44, height: 44) }
                    .accessibilityLabel("Right click")
                Spacer(minLength: 0)
                Button { state.padShown = false; state.typing = false; state.placePad() } label: { Image(systemName: "chevron.down").frame(width: 44, height: 44) }
                    .accessibilityLabel("Hide the trackpad")
                if state.previewing {
                    Button { state.setPreview(false) } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                        .accessibilityLabel("Close PL Desktop")
                }
            }
            HStack(spacing: 6) {
                DeskTrack().frame(width: 180, height: 90)
                DeskScrollStrip().frame(width: 38, height: 90)
            }
        }
        .padding(10)
        .frame(width: 244, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// PL Desktop (his ask 12-13: "a new pl dev app pl desktop"). Opening it turns the phone and draws the desktop on the phone;
/// with a display connected the desktop is on the display and this screen is the trackpad.
@MainActor enum DesktopSection: PLSection {
    static let manifest = SectionManifest(id: "desktop", title: "PL Desktop", symbol: "display")
    static func makeRoot(model: AppModel) -> AnyView { AnyView(DesktopAppView()) }
    static func probes(model: AppModel) -> [ProbeModel.Item] { [] }
    static func settingsRows(model: AppModel) -> AnyView? { nil }
    static func notificationCategories() -> Set<UNNotificationCategory> { [] }
    static func handle(link: DeepLink, model: AppModel) -> Bool {
        if case .section(_, let path, _) = link, ProcessInfo.processInfo.arguments.contains("-simLink") { DesktopState.shared.demo = path.first }
        return true
    }
    static func refresh(model: AppModel) async -> SectionRefresh { SectionRefresh(badge: nil, notify: []) }
}

struct DesktopAppView: View {
    @Environment(\.dismiss) private var dismiss
    private var state: DesktopState { DesktopState.shared }
    @State private var started = false
    private var onDisplay: Bool { state.connected && !state.previewing }

    var body: some View {
        ZStack {
            Backdrop().ignoresSafeArea()
            if onDisplay {
                DesktopFullPad()   // a display is connected: the whole phone is the trackpad (his words 12-13)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "display").font(Font.pl(.largeTitle))
                    Text("Opening the desktop")
                }
                .padding()
            }
        }
        .task {
            state.appOpen = true
            guard !onDisplay else { return }   // a real display: nothing to preview
            PLOrientation.allow(.landscape)
            // the turn finishes before the windows are measured: wait until the screen is wider than tall, 3 seconds at most
            // (run 49256024703: a fixed 0.7 s measured the upright screen once and drew the desktop at a third of its size)
            for _ in 0..<30 {
                try? await Task.sleep(for: .milliseconds(100))
                let wide = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                    .first { $0.session.role == .windowApplication }.map { $0.coordinateSpace.bounds.width > $0.coordinateSpace.bounds.height } ?? false
                if wide { break }
            }
            try? await Task.sleep(for: .milliseconds(200))
            state.setPreview(true)
            started = true
        }
        .onChange(of: state.previewing) { _, on in
            guard started, !on else { return }
            if state.connected { PLOrientation.allow(.portrait); started = false }   // a display took over: stay, as the trackpad
            else { dismiss() }                                                        // Close on the pad leaves the app
        }
        .onDisappear {
            state.appOpen = false
            state.setPreview(false)
            PLOrientation.allow(.portrait)
        }
    }
}

/// The phone while a display shows the desktop: the typing row, one large trackpad, a scroll strip and the readout.
struct DesktopFullPad: View {
    var onHide: (() -> Void)?   // set when the pad covers a PL DEV screen: a way back to the phone
    private var state: DesktopState { DesktopState.shared }
    @State private var picking = false

    var body: some View {
        ZStack {
            DeskTrack(radius: 0, hint: false).ignoresSafeArea()   // the whole phone is the pad, so a click from AssistiveTouch anywhere lands on it (his words 12-18)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Menu {
                        ForEach(state.apps) { m in
                            Button(m.title) { state.show(m.id) }
                        }
                    } label: { Label("Open an app", systemImage: "macwindow").frame(minHeight: PLMetric.touch) }
                    Button { picking = true } label: { Label("Bring in a file", systemImage: "externaldrive").frame(minHeight: PLMetric.touch) }
                    Spacer()
                    if let onHide {
                        Button { onHide() } label: { Label("Use the phone", systemImage: "iphone").frame(minHeight: PLMetric.touch) }
                    } else {
                        Text("On your display").font(Font.pl(.footnote)).foregroundStyle(.secondary).allowsHitTesting(false)
                    }
                }
                DesktopTypeRow()
                Button { state.perform("flip") } label: {
                    Label(state.prefs.rotation == 180 ? "Display is upside down: turn it back" : "Turn the display upside down", systemImage: "arrow.up.arrow.down").frame(minHeight: PLMetric.touch)
                }
                .buttonStyle(.bordered)
                HStack(spacing: 10) {
                    Text("Drag to move · tap to click\nTap, then touch again and drag to pull or draw")
                        .font(Font.pl(.footnote)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false)
                    DeskScrollStrip(radius: 22).frame(width: 56)
                }
                Text("Mouse: \(state.mice) · moves read: \(state.mouseEvents) · keyboard: \(state.keyboard ? "yes" : "no")")
                    .font(.caption.monospacedDigit()).allowsHitTesting(false)
                ForEach(Array(state.log.prefix(3).enumerated()), id: \.offset) { _, line in
                    Text(line).font(Font.pl(.caption2)).foregroundStyle(.secondary).lineLimit(2).allowsHitTesting(false)
                }
            }
            .padding(16)
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): state.bringIn(urls)
            case .failure(let error): state.addNote("Nothing brought in: \(error.localizedDescription)")
            }
        }
    }
}
