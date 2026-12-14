import SwiftUI
import UIKit
import GameController
import UserNotifications
import WebKit

// PL Desktop, phase 0: the spike (vault: Plans/SPEC - PL DEV DESKTOP MODE (S368), his asks 12-13).
// Plug the phone into a display and PL DEV draws its own desktop there. iOS gives that display a scene that takes
// no touches, so the pointer is ours: a small trackpad on the phone, and a mouse where iOS hands one over.
// With no display, the PL Desktop app turns the phone and draws the same desktop on the phone to try it anywhere.
// This build measures three things on his phone: does the scene connect, does a mouse report,
// and what a click and a scroll can do to an existing section. The log on the desktop shows each answer.

/// One app the desktop can open: a PL DEV section, or one of the desktop's own (Browser, Files, R1 Linux).
struct DeskApp: Identifiable, Equatable { let id: String; let title: String; let symbol: String }

/// One open window. `back` is where it sat before it was snapped or filled; `hidden` is minimised.
struct DeskWindow: Identifiable, Equatable {
    let id: String
    var frame: CGRect
    var z: Int
    var back: CGRect?
    var hidden = false
}

/// Sizes the drawing and the pointer both read, so a click lands on what is drawn.
enum Desk {
    static let bar: CGFloat = 32, title: CGFloat = 36, dock: CGFloat = 60, gap: CGFloat = 10, slot: CGFloat = 56
    static let cell = CGSize(width: 150, height: 118), icon: CGFloat = 96
    static let menu = ["Left half", "Right half", "Fill the screen", "Minimise", "Close", "Show desktop"]
    static let menuRow: CGFloat = 38, menuX: CGFloat = 54, menuW: CGFloat = 220
}

@MainActor @Observable final class DesktopState {
    static let shared = DesktopState()

    var connected = false
    var size = CGSize(width: 1920, height: 1080)
    var cursor = CGPoint(x: 400, y: 300)
    var windows: [DeskWindow] = []   // every open window (his ask 12-14: "Build all even the 25")
    var launcher = false           // the full-screen list of every app
    var menu = false               // the Window menu in the top bar
    var typed = ""                 // typed on the phone: filters the launcher
    var viewing: URL?              // the file open in the viewer window
    var r1Address = UserDefaults.standard.string(forKey: "desktop.r1web") ?? ""   // typed once on the phone, kept on the phone
    var demo: String?              // picture runs only: pldev://section/desktop/<demo|launcher>
    var log: [String] = []
    var padShown = true
    var mice = 0
    var keyboard = false
    var mouseEvents = 0
    var appOpen = false            // the PL Desktop app is on the phone's screen: it carries the trackpad itself
    var previewing = false         // PL Desktop open with no display: the desktop drawn on the phone itself, in landscape

    @ObservationIgnored weak var window: UIWindow?
    @ObservationIgnored private var attached = Set<ObjectIdentifier>()
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var previewWindow: DesktopPreviewWindow?
    @ObservationIgnored private var padWindow: UIWindow?
    @ObservationIgnored private var zTop = 0
    @ObservationIgnored private var pressed = false
    @ObservationIgnored private var travel: CGFloat = 0
    @ObservationIgnored private var drag: (id: String, resize: Bool)?

    /// The PL Desktop app with no display connected: a 1280 x 720 desktop scaled to fill the turned phone, in its own
    /// window. It ignores fingers the way the real display does, so the small trackpad (a second window, bottom right)
    /// is the only way in.
    func setPreview(_ on: Bool) {
        if !on {
            guard previewing else { return }
            previewWindow?.isHidden = true; previewWindow = nil
            padWindow?.isHidden = true; padWindow = nil
            previewing = false; connected = false
            note("preview ended")
            return
        }
        guard !connected else { return }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.session.role == .windowApplication }) else { return }
        let canvas = CGSize(width: 1280, height: 720)
        let screen = scene.coordinateSpace.bounds.size
        let scale = min(screen.width / canvas.width, screen.height / canvas.height)
        let w = DesktopPreviewWindow(windowScene: scene)
        w.frame = CGRect(origin: .zero, size: canvas)
        w.rootViewController = UIHostingController(rootView: DesktopView())
        w.windowLevel = .normal + 1
        w.transform = CGAffineTransform(scaleX: scale, y: scale)
        w.center = CGPoint(x: screen.width / 2, y: screen.height / 2)
        w.isHidden = false
        let pad = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: DesktopPad(compact: true))
        host.view.backgroundColor = .clear
        pad.rootViewController = host
        pad.backgroundColor = .clear
        pad.windowLevel = .normal + 2
        pad.isHidden = false
        previewWindow = w; padWindow = pad; window = w
        size = canvas; cursor = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
        previewing = true; connected = true; padShown = true
        placePad()
        note("preview on, 1280 x 720")
        watchDevices()
        Task { await runDemo() }
    }

    /// The pad's window is exactly the pad's size, so the rest of the screen stays the desktop's.
    func placePad() {
        guard let pad = padWindow, let scene = pad.windowScene else { return }
        let screen = scene.coordinateSpace.bounds.size
        let insets = scene.windows.first?.safeAreaInsets ?? .zero
        let box = padShown ? CGSize(width: 214, height: 160) : CGSize(width: 140, height: 48)
        pad.frame = CGRect(x: screen.width - box.width - max(insets.right, 10), y: screen.height - box.height - max(insets.bottom, 10),
                           width: box.width, height: box.height)
    }

    static let builtIn = [DeskApp(id: "web", title: "Browser", symbol: "globe"), DeskApp(id: "files", title: "Files", symbol: "folder"),
                          DeskApp(id: "r1", title: "R1 Linux", symbol: "desktopcomputer")]
    static let pins = ["needs", "calendar", "house", "jarvis", "curate", "practice", "status", "web", "files", "r1"]

    /// Every app the desktop can open: each PL DEV section, then the desktop's own three.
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
        return apps.first { $0.id == id }
    }

    var pinned: [DeskApp] { Self.pins.compactMap { app($0) } }
    /// The dock: the pinned apps, then anything else that is open.
    var dockItems: [DeskApp] {
        var list = pinned
        for w in windows where !Self.pins.contains(w.id) { if let a = app(w.id) { list.append(a) } }
        return list
    }
    var launcherApps: [DeskApp] {
        let q = typed.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? apps : apps.filter { $0.title.lowercased().contains(q) }
    }
    var front: DeskWindow? { windows.filter { !$0.hidden }.max { $0.z < $1.z } }
    var area: CGRect { CGRect(x: 0, y: Desk.bar, width: size.width, height: size.height - Desk.bar - Desk.dock - Desk.gap * 2) }

    // MARK: windows

    /// Opens an app in its own window, or brings its window to the front.
    func show(_ id: String) {
        launcher = false; menu = false
        zTop += 1
        if let i = windows.firstIndex(where: { $0.id == id }) { windows[i].z = zTop; windows[i].hidden = false; return }
        let wide = ["web", "r1", "view", "plworld"].contains(id)
        let w = min(wide ? 960 : 480, area.width - 40), h = min(wide ? 600 : 780, area.height - 20)
        let step = CGFloat(windows.count % 6) * 28
        let x = min(max(10, area.midX - w / 2 - 70 + step), area.maxX - w - 10)
        let y = min(area.minY + 10 + step, area.maxY - h)
        windows.append(DeskWindow(id: id, frame: CGRect(x: x, y: y, width: w, height: h), z: zTop))
        note("opened \(app(id)?.title ?? id)")
        if id == "prog", !windows.contains(where: { $0.id == "r1" }) {   // his ask 12-14: PL Prog opens with the R1 desktop beside it
            show("r1"); snap("prog", left: true); snap("r1", left: false)
        }
    }

    func close(_ id: String) { windows.removeAll { $0.id == id } }
    func minimise(_ id: String) { if let i = windows.firstIndex(where: { $0.id == id }) { windows[i].hidden = true } }
    func showDesktop() { for i in windows.indices { windows[i].hidden = true } }

    private func place(_ id: String, _ rect: CGRect) {
        guard let i = windows.firstIndex(where: { $0.id == id }) else { return }
        if windows[i].back == nil { windows[i].back = windows[i].frame }
        windows[i].frame = rect
    }
    func snap(_ id: String, left: Bool) {
        place(id, CGRect(x: left ? area.minX : area.midX, y: area.minY, width: area.width / 2, height: area.height))
    }
    /// Fills the screen, or puts the window back where it was.
    func fill(_ id: String) {
        guard let i = windows.firstIndex(where: { $0.id == id }) else { return }
        if windows[i].frame == area, let b = windows[i].back { windows[i].frame = b; windows[i].back = nil } else { place(id, area) }
    }

    private func top(at p: CGPoint) -> DeskWindow? {
        windows.filter { !$0.hidden && $0.frame.contains(p) }.max { $0.z < $1.z }
    }

    /// The pointer goes down: a title bar starts a move, the bottom right corner a resize.
    func press() {
        pressed = true; travel = 0; drag = nil
        guard !launcher, !menu, cursor.y > Desk.bar, let w = top(at: cursor) else { return }
        zTop += 1
        if let i = windows.firstIndex(where: { $0.id == w.id }) { windows[i].z = zTop }
        let x = cursor.x - w.frame.minX, r = w.frame.maxX - cursor.x
        if r < 26, w.frame.maxY - cursor.y < 26 { drag = (w.id, true) }
        else if cursor.y - w.frame.minY < Desk.title, x > 86, r > 72 { drag = (w.id, false) }
    }

    /// The pointer comes up: a press that did not travel is a click; a window dropped on an edge snaps there.
    func release() {
        guard pressed else { return }
        pressed = false
        let held = drag
        drag = nil
        if travel < 6 { click(); return }
        guard let held, !held.resize else { return }
        if cursor.x <= 2 { snap(held.id, left: true) }
        else if cursor.x >= size.width - 2 { snap(held.id, left: false) }
        else if cursor.y <= Desk.bar { place(held.id, area) }
    }

    func note(_ line: String) {
        log.insert(line, at: 0)
        if log.count > 10 { log.removeLast() }
    }

    func move(dx: CGFloat, dy: CGFloat) {
        let before = cursor
        cursor.x = min(max(cursor.x + dx, 0), size.width)
        cursor.y = min(max(cursor.y + dy, 0), size.height)
        guard pressed else { return }
        travel += abs(dx) + abs(dy)
        guard let drag, let i = windows.firstIndex(where: { $0.id == drag.id }) else { return }
        let mx = cursor.x - before.x, my = cursor.y - before.y
        if drag.resize {
            windows[i].frame.size.width = max(320, windows[i].frame.width + mx)
            windows[i].frame.size.height = max(240, windows[i].frame.height + my)
        } else {
            if let b = windows[i].back {   // a snapped window comes off the edge at its own size, under the pointer
                windows[i].frame = CGRect(x: cursor.x - b.width / 2, y: windows[i].frame.minY, width: b.width, height: b.height)
                windows[i].back = nil
            }
            windows[i].frame.origin.x += mx
            windows[i].frame.origin.y = max(Desk.bar, windows[i].frame.origin.y + my)
        }
    }

    /// A click at the cursor. The desktop's own furniture (bar, dock, launcher, title bars, icons) is found by where it is drawn;
    /// what is inside a window is pressed through the page (Browser) or the accessibility tree (every PL DEV screen).
    func click() {
        let p = cursor
        if menu {
            menu = false
            let row = Int((p.y - Desk.bar) / Desk.menuRow)
            guard p.x >= Desk.menuX, p.x < Desk.menuX + Desk.menuW, p.y >= Desk.bar, row < Desk.menu.count else { return }
            if row == 5 { showDesktop(); return }
            guard let id = front?.id else { return }
            switch row {
            case 0: snap(id, left: true)
            case 1: snap(id, left: false)
            case 2: fill(id)
            case 3: minimise(id)
            default: close(id)
            }
            return
        }
        if launcher {
            let list = launcherApps
            let cols = launcherCols
            let x0 = (size.width - CGFloat(cols) * Desk.cell.width) / 2, y0 = Desk.bar + 110
            let col = Int(floor((p.x - x0) / Desk.cell.width)), row = Int(floor((p.y - y0) / Desk.cell.height))
            launcher = false; typed = ""
            if col >= 0, col < cols, row >= 0, row * cols + col < list.count { show(list[row * cols + col].id) }
            return
        }
        if p.y < Desk.bar {
            if p.x < Desk.menuX { launcher = true } else if p.x < Desk.menuX + 90 { menu = true }
            return
        }
        let dockTop = size.height - Desk.gap - Desk.dock
        if p.y >= dockTop {
            let items = dockItems
            let x0 = (size.width - CGFloat(items.count + 1) * Desk.slot) / 2
            let i = Int(floor((p.x - x0) / Desk.slot))
            if i == 0 { launcher = true } else if i > 0, i <= items.count {
                let id = items[i - 1].id
                if front?.id == id { minimise(id) } else { show(id) }   // the front app's own button puts it away
            }
            return
        }
        if let w = top(at: p) {
            zTop += 1
            if let i = windows.firstIndex(where: { $0.id == w.id }) { windows[i].z = zTop }
            if p.y - w.frame.minY < Desk.title {
                let x = p.x - w.frame.minX, r = w.frame.maxX - p.x
                if x < 34 { close(w.id) } else if x < 60 { minimise(w.id) } else if x < 86 { fill(w.id) }
                else if r < 36 { snap(w.id, left: false) } else if r < 72 { snap(w.id, left: true) }
                return
            }
            guard let window else { note("click: no display window"); return }
            note("click \(Int(p.x)),\(Int(p.y)) in \(w.id): \(contentClick(in: window))")
            return
        }
        if widgetRect(1).contains(p) { show("needs"); return }
        let rows = iconRows
        let col = Int(floor((p.x - 16) / Desk.icon)), row = Int(floor((p.y - Desk.bar - 14) / Desk.icon))
        if col >= 0, row >= 0, row < rows, col * rows + row < pinned.count { show(pinned[col * rows + row].id) }
    }

    var launcherCols: Int { max(3, min(8, Int((size.width - 120) / Desk.cell.width))) }
    var iconRows: Int { max(1, Int((area.height - 20) / Desk.icon)) }
    /// The two cards top right: 0 the clock, 1 Needs you.
    func widgetRect(_ i: Int) -> CGRect {
        CGRect(x: size.width - 256, y: Desk.bar + 14 + CGFloat(i) * 122, width: 240, height: 110)
    }

    private func contentClick(in window: UIWindow) -> String {
        let hit = window.hitTest(cursor, with: nil)
        var view = hit
        while let v = view {
            if let web = v as? WKWebView {
                let q = web.convert(cursor, from: window)
                web.evaluateJavaScript(DeskWeb.tapScript(q), completionHandler: nil)
                return "page"
            }
            view = v.superview
        }
        var found = 0
        let point = window.convert(cursor, to: nil)
        view = hit
        while let v = view {   // first only inside this window's own screen, so a click never lands on a window behind it
            if v.next is UINavigationController {
                if Self.activate(in: v, at: point, depth: 0, found: &found) { return "pressed · \(found) readable items" }
                break
            }
            view = v.superview
        }
        let acted = Self.activate(in: window, at: point, depth: 0, found: &found)
        return "\(acted ? "pressed" : "no answer") · \(found) readable items"
    }

    /// Picture runs only: opens a set of windows and clicks once, and writes what the click did to the log the run keeps.
    func runDemo() async {
        guard ProcessInfo.processInfo.arguments.contains("-simLink") else { return }
        for _ in 0..<30 where demo == nil { try? await Task.sleep(for: .milliseconds(100)) }   // the link can arrive after the preview is up (run 49278540390)
        guard let demo else { return }
        self.demo = nil
        if demo == "launcher" { launcher = true; NSLog("route: desktop launcher shown, %ld apps", apps.count); return }
        show("web"); show("files"); show("status")   // Status last, so it is in front where the clicks land
        snap("status", left: true)
        try? await Task.sleep(for: .seconds(5))
        // run 49291709127: 73 readable items, but the points clicked in Status were plain rows. A file row in Files is a real
        // button with a visible result (the viewer window opens), so walk down that window until something is pressed.
        show("files")
        var tried: [String] = []
        if let w = windows.first(where: { $0.id == "files" }) {
            for dy in stride(from: CGFloat(90), through: 260, by: 14) {
                cursor = CGPoint(x: w.frame.minX + 120, y: w.frame.minY + dy)
                click()
                let line = log.first ?? ""
                tried.append("\(Int(dy)):\(line.contains("pressed") ? "pressed" : "no")")
                if line.contains("pressed") { break }
            }
        }
        note("files rows " + tried.joined(separator: " "))
        NSLog("route: desktop windows %ld, size %ld x %ld", windows.count, Int(size.width), Int(size.height))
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
        guard let window else { return }
        var view = window.hitTest(cursor, with: nil)
        while let v = view {
            if let s = v as? UIScrollView, s.contentSize.height > s.bounds.height {
                let top = -s.adjustedContentInset.top
                let bottom = max(top, s.contentSize.height - s.bounds.height + s.adjustedContentInset.bottom)
                s.contentOffset.y = min(max(s.contentOffset.y + dy, top), bottom)
                return
            }
            view = v.superview
        }
    }

    /// SwiftUI only lists what is on a screen (buttons, rows) once the system says something wants to read it; without that a
    /// click inside a window finds nothing to press (run 49263617518: "0 readable items"). This is the switch the system's own
    /// screen tests turn on. It is not a public call: if a later iOS drops it, this does nothing and clicks find nothing again.
    static func wakeReadableItems() {
        typealias Switch = @convention(c) (Int32) -> Void
        guard let lib = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW), let sym = dlsym(lib, "_AXSSetAutomationEnabled") else {
            DesktopState.shared.note("readable items: switch not found")
            return
        }
        unsafeBitCast(sym, to: Switch.self)(1)
    }

    /// Looks for a mouse and a keyboard every 2 seconds while the desktop is up.
    func watchDevices() {
        Self.wakeReadableItems()
        guard watcher == nil else { return }
        watcher = Task { [weak self] in
            while let self, self.connected {
                self.readDevices()
                try? await Task.sleep(for: .seconds(2))
            }
            self?.watcher = nil
        }
    }

    private func readDevices() {
        let all = GCMouse.mice()
        if all.count != mice { mice = all.count; note("mouse: \(all.count) found") }
        let hasKeys = GCKeyboard.coalesced != nil
        if hasKeys != keyboard { keyboard = hasKeys; note("keyboard: \(hasKeys ? "found" : "none")") }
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
            input.scroll.valueChangedHandler = { _, _, y in
                Task { @MainActor in DesktopState.shared.scroll(dy: CGFloat(-y) * 14) }
            }
        }
    }
}

/// The preview's window: real fingers pass through it (an event is present), our own pointer probe does not.
final class DesktopPreviewWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        event == nil ? super.hitTest(point, with: nil) : nil
    }
}

/// The scene iOS connects on the display once the accessory below is registered.
final class DesktopSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = UIHostingController(rootView: DesktopView())
        window.isHidden = false   // shown, never key: the phone's window keeps the keyboard
        self.window = window
        let state = DesktopState.shared
        if state.previewing { state.setPreview(false) }   // a real display replaces the preview
        state.window = window
        state.size = windowScene.coordinateSpace.bounds.size
        state.cursor = CGPoint(x: state.size.width / 2, y: state.size.height / 2)
        state.connected = true
        state.padShown = true
        state.note("display connected \(Int(state.size.width)) x \(Int(state.size.height))")
        state.watchDevices()
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        window = nil
        DesktopState.shared.connected = false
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

/// What the display shows (his asks 12-13 and 12-14, after ExpanseOS and Samsung DeX): the ground with icons and two cards,
/// every open app in its own window, a top bar, a dock, the full-screen app list, the pointer. Nothing here takes a touch:
/// `DesktopState.click` reads the same sizes this view draws with.
struct DesktopView: View {
    private var state: DesktopState { DesktopState.shared }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Backdrop().ignoresSafeArea()
            icons
            cards
            ZStack(alignment: .topLeading) {
                ForEach(state.windows.filter { !$0.hidden }) { w in
                    windowView(w).zIndex(Double(w.z))
                }
            }
            .frame(width: state.size.width, height: state.size.height)
            bar
            dock
            if state.menu { menu }
            if state.launcher { launcher }
            Image(systemName: "cursorarrow")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black, radius: 2)
                .position(x: state.cursor.x + 8, y: state.cursor.y + 11)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }

    private func mark(_ app: DeskApp, size: CGFloat) -> some View {
        Image(systemName: app.symbol)
            .font(.system(size: size * 0.46, weight: .medium))
            .foregroundStyle(PLTone.accent)
            .frame(width: size, height: size)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }

    private var bar: some View {
        HStack(spacing: 0) {
            Text("PL").font(.system(size: 15, weight: .bold)).foregroundStyle(PLTone.accent).frame(width: Desk.menuX)
            Text("Window").font(.system(size: 14)).frame(width: 90)
            Text(state.front.flatMap { state.app($0.id)?.title } ?? "PL Desktop").font(.system(size: 14, weight: .semibold)).padding(.leading, 8)
            Spacer()
            Text(state.log.first ?? "").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: 420, alignment: .trailing)
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(context.date, format: .dateTime.weekday().month().day().hour().minute()).font(.system(size: 14).monospacedDigit())
            }
            .padding(.horizontal, 14)
        }
        .frame(width: state.size.width, height: Desk.bar)
        .background(.ultraThinMaterial)
        .position(x: state.size.width / 2, y: Desk.bar / 2)
    }

    private var menu: some View {
        VStack(spacing: 0) {
            ForEach(Desk.menu, id: \.self) { row in
                Text(row).font(.system(size: 15)).padding(.leading, 14)
                    .frame(width: Desk.menuW, height: Desk.menuRow, alignment: .leading)
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .position(x: Desk.menuX + Desk.menuW / 2, y: Desk.bar + Desk.menuRow * CGFloat(Desk.menu.count) / 2)
    }

    private var dock: some View {
        let items = state.dockItems
        let width = CGFloat(items.count + 1) * Desk.slot
        return HStack(spacing: 0) {
            Image(systemName: "square.grid.3x3.fill").font(.system(size: 22)).frame(width: Desk.slot, height: Desk.dock)
            ForEach(items) { item in
                VStack(spacing: 3) {
                    mark(item, size: 40)
                    Circle().fill(state.windows.contains { $0.id == item.id } ? PLTone.accent : Color.clear).frame(width: 5, height: 5)
                }
                .frame(width: Desk.slot, height: Desk.dock)
            }
        }
        .frame(width: width, height: Desk.dock)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .position(x: state.size.width / 2, y: state.size.height - Desk.gap - Desk.dock / 2)
    }

    private var icons: some View {
        let rows = state.iconRows
        return ZStack(alignment: .topLeading) {
            ForEach(Array(state.pinned.enumerated()), id: \.element.id) { i, item in
                VStack(spacing: 5) {
                    mark(item, size: 52)
                    Text(item.title).font(.system(size: 12, weight: .medium)).lineLimit(1).shadow(color: .black.opacity(0.6), radius: 2)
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
                    Text(context.date, style: .time).font(.system(size: 40, weight: .semibold).monospacedDigit())
                    Text(context.date, format: .dateTime.weekday(.wide).month(.wide).day()).font(.system(size: 14)).foregroundStyle(.secondary)
                }
                .padding(16).frame(width: clock.width, height: clock.height, alignment: .leading)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .position(x: clock.midX, y: clock.midY)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(waiting)").font(.system(size: 40, weight: .semibold).monospacedDigit())
                Text(waiting == 1 ? "thing needs you · click to open" : "things need you · click to open").font(.system(size: 14)).foregroundStyle(.secondary)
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
            Rectangle().fill(.ultraThickMaterial)
            Text(state.typed.isEmpty ? "All apps · click one to open · click anywhere else to close" : "Showing: \(state.typed)")
                .font(.system(size: 17, weight: .medium)).foregroundStyle(.secondary)
                .position(x: state.size.width / 2, y: Desk.bar + 60)
            if list.isEmpty {
                Text("No app has that name. Click anywhere to close.").font(.system(size: 17))
                    .position(x: state.size.width / 2, y: y0 + 60)
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, item in
                VStack(spacing: 8) {
                    mark(item, size: 64)
                    Text(item.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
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
                ForEach(["xmark", "minus", "arrow.up.left.and.arrow.down.right"], id: \.self) { name in
                    Image(systemName: name).font(.system(size: 11, weight: .bold))
                        .frame(width: 20, height: 20).background(.quaternary, in: Circle()).frame(width: 26)
                }
                Spacer(minLength: 4)
                Text(state.app(w.id)?.title ?? w.id).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "rectangle.lefthalf.filled").frame(width: 36)
                Image(systemName: "rectangle.righthalf.filled").frame(width: 36)
            }
            .frame(height: Desk.title)
            .background(.thinMaterial)
            content(w.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(HouseGround())
        }
        .frame(width: w.frame.width, height: w.frame.height)
        .clipShape(RoundedRectangle(cornerRadius: whole ? 0 : 12, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "arrow.down.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary).padding(5)
        }
        .shadow(color: .black.opacity(0.45), radius: whole ? 0 : 24, y: 10)
        .position(x: w.frame.midX, y: w.frame.midY)
    }

    @ViewBuilder private func content(_ id: String) -> some View {
        switch id {
        case "web": DeskBrowser()
        case "files": DeskFiles()
        case "r1": DeskR1()
        case "view": DeskWebView(web: DeskWeb.viewer.view)
        default:
            if let section = SectionRegistry.section(id) {
                if let missing = AppModel.shared.sections.first(where: { $0.id == id })?.readiness.plDetail {
                    Text(missing).font(.system(size: 15)).multilineTextAlignment(.center).padding(24)
                } else {
                    NavigationStack { section.makeRoot(model: AppModel.shared) }
                }
            } else {
                Text("This build does not have that app.").padding(24)
            }
        }
    }
}

/// The phone's side: a small trackpad, a scroll strip, and the controls. Tap the trackpad to click.
/// `compact` is the preview's pad (its own small window, bottom right); the other sits at the bottom of the phone while a
/// real display is connected and carries the readout.
struct DesktopPad: View {
    var compact = false
    private var state: DesktopState { DesktopState.shared }
    @State private var last = CGSize.zero
    @State private var travelled: CGFloat = 0
    @State private var lastScroll: CGFloat = 0
    @State private var touching = false
    @State private var holding = false
    @State private var lastTap = Date.distantPast

    var body: some View {
        if compact {
            if state.padShown { pad } else { chip }
        } else if state.connected && !state.previewing && !state.appOpen {
            if state.padShown { pad.padding(.bottom, 8) } else { chip.padding(.bottom, 12) }
        }
    }

    private var chip: some View {
        Button { state.padShown = true; state.placePad() } label: {
            Label("Trackpad", systemImage: "hand.point.up.left").frame(minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
    }

    private var pad: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                Menu {
                    ForEach(state.apps) { m in
                        Button(m.title) { state.show(m.id) }
                    }
                } label: { Image(systemName: "macwindow").frame(width: 44, height: 44) }
                .accessibilityLabel("Open an app in the window")
                Spacer()
                Button { state.padShown = false; state.placePad() } label: { Image(systemName: "chevron.down").frame(width: 44, height: 44) }
                    .accessibilityLabel("Hide the trackpad")
                if state.previewing {
                    Button { state.setPreview(false) } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                        .accessibilityLabel("Close PL Desktop")
                }
            }
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.white.opacity(0.12))
                    .frame(width: 150, height: 90)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { g in
                                if !touching {   // a second touch straight after a tap holds the button down: drag a title bar or a corner
                                    touching = true
                                    if Date().timeIntervalSince(lastTap) < 0.4 { holding = true; state.press() }
                                }
                                let dx = g.translation.width - last.width, dy = g.translation.height - last.height
                                last = g.translation
                                travelled += abs(dx) + abs(dy)
                                state.move(dx: dx * 3.2, dy: dy * 3.2)
                            }
                            .onEnded { _ in
                                if holding { state.release() } else if travelled < 6 { state.click(); lastTap = Date() }
                                touching = false; holding = false
                                last = .zero; travelled = 0
                            }
                    )
                    .accessibilityLabel("Trackpad. Drag to move the pointer, tap to click.")
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.white.opacity(0.12))
                    .overlay { Image(systemName: "arrow.up.and.down").font(.caption).foregroundStyle(.secondary) }
                    .frame(width: 38, height: 90)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { g in
                                state.scroll(dy: -(g.translation.height - lastScroll) * 3)
                                lastScroll = g.translation.height
                            }
                            .onEnded { _ in lastScroll = 0 }
                    )
                    .accessibilityLabel("Scroll strip")
            }
            if !compact {
                Text("Mouse: \(state.mice) · moves read: \(state.mouseEvents) · keyboard: \(state.keyboard ? "yes" : "no")")
                    .font(.caption.monospacedDigit())
                ForEach(Array(state.log.prefix(4).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .padding(10)
        .frame(width: 214, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// PL Desktop (his ask 12-13: "a new pl dev app pl desktop", "a smaller trackpad and a forced landscape phone preference
/// for testing the preview"). Opening it turns the phone and draws the desktop on the phone; with a display connected the
/// desktop is on the display and this screen says so.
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
                    Image(systemName: "display").font(.largeTitle)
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

/// The phone while a display shows the desktop: one large trackpad, a scroll strip, the app switch and the readout.
struct DesktopFullPad: View {
    private var state: DesktopState { DesktopState.shared }
    @State private var last = CGSize.zero
    @State private var travelled: CGFloat = 0
    @State private var lastScroll: CGFloat = 0
    @State private var touching = false
    @State private var holding = false
    @State private var lastTap = Date.distantPast

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Menu {
                    ForEach(state.apps) { m in
                        Button(m.title) { state.show(m.id) }
                    }
                } label: { Label("Open an app", systemImage: "macwindow").frame(minHeight: 44) }
                Spacer()
                Text("On your display").font(.footnote).foregroundStyle(.secondary)
            }
            DesktopTypeRow()
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.white.opacity(0.10))
                    .overlay { Text("Drag to move · tap to click").font(.footnote).foregroundStyle(.secondary) }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { g in
                                if !touching {   // a second touch straight after a tap holds the button down: drag a title bar or a corner
                                    touching = true
                                    if Date().timeIntervalSince(lastTap) < 0.4 { holding = true; state.press() }
                                }
                                let dx = g.translation.width - last.width, dy = g.translation.height - last.height
                                last = g.translation
                                travelled += abs(dx) + abs(dy)
                                state.move(dx: dx * 3.2, dy: dy * 3.2)
                            }
                            .onEnded { _ in
                                if holding { state.release() } else if travelled < 6 { state.click(); lastTap = Date() }
                                touching = false; holding = false
                                last = .zero; travelled = 0
                            }
                    )
                    .accessibilityLabel("Trackpad. Drag to move the pointer, tap to click.")
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.white.opacity(0.10))
                    .overlay { Image(systemName: "arrow.up.and.down").foregroundStyle(.secondary) }
                    .frame(width: 56)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { g in
                                state.scroll(dy: -(g.translation.height - lastScroll) * 3)
                                lastScroll = g.translation.height
                            }
                            .onEnded { _ in lastScroll = 0 }
                    )
                    .accessibilityLabel("Scroll strip")
            }
            Text("Mouse: \(state.mice) · moves read: \(state.mouseEvents) · keyboard: \(state.keyboard ? "yes" : "no")")
                .font(.caption.monospacedDigit())
            ForEach(Array(state.log.prefix(4).enumerated()), id: \.offset) { _, line in
                Text(line).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(16)
    }
}
