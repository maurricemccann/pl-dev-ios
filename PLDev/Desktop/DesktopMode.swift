import SwiftUI
import UIKit
import GameController
import UserNotifications

// PL Desktop, phase 0: the spike (vault: Plans/SPEC - PL DEV DESKTOP MODE (S368), his asks 12-13).
// Plug the phone into a display and PL DEV draws its own desktop there. iOS gives that display a scene that takes
// no touches, so the pointer is ours: a small trackpad on the phone, and a mouse where iOS hands one over.
// With no display, the PL Desktop app turns the phone and draws the same desktop on the phone to try it anywhere.
// This build measures three things on his phone: does the scene connect, does a mouse report,
// and what a click and a scroll can do to an existing section. The log on the desktop shows each answer.

@MainActor @Observable final class DesktopState {
    static let shared = DesktopState()

    var connected = false
    var size = CGSize(width: 1920, height: 1080)
    var cursor = CGPoint(x: 400, y: 300)
    var open = "status"            // the section shown in the one window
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
        let screen = scene.coordinateSpace.bounds.size
        // S368: 720 tall and as wide as the phone's own shape, so the preview covers the whole screen. At 1280 wide it left margins where the app's back
        // button showed (run 49203730998); hiding the bar instead stopped the preview from appearing at all (run 49228619726).
        let canvas = CGSize(width: (720 * max(screen.width, screen.height) / max(1, min(screen.width, screen.height))).rounded(), height: 720)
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
        note("preview on, \(Int(canvas.width)) x 720")
        watchDevices()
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

    /// Every app that can sit in the window (a closure, not a key path: the key path on the section types crashed the compiler, run 49191148698).
    var apps: [SectionManifest] { SectionRegistry.all.map { $0.manifest }.filter { $0.id != "desktop" } }

    func note(_ line: String) {
        log.insert(line, at: 0)
        if log.count > 10 { log.removeLast() }
    }

    func move(dx: CGFloat, dy: CGFloat) {
        cursor.x = min(max(cursor.x + dx, 0), size.width)
        cursor.y = min(max(cursor.y + dy, 0), size.height)
    }

    /// A click at the cursor: what sits under it, and whether anything there answers.
    func click() {
        guard let window else { note("click: no display window"); return }
        let hit = window.hitTest(cursor, with: nil)
        let name = hit.map { String(String(describing: type(of: $0)).prefix(30)) } ?? "nothing"
        var found = 0
        let acted = Self.activate(in: window, at: window.convert(cursor, to: nil), depth: 0, found: &found)
        note("click \(Int(cursor.x)),\(Int(cursor.y)): \(acted ? "pressed" : "no answer") · \(found) readable items · \(name)")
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

    /// Looks for a mouse and a keyboard every 2 seconds while the desktop is up.
    func watchDevices() {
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
                if pressed { Task { @MainActor in DesktopState.shared.click() } }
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

/// What the display shows: the ground, a top bar, one section in a window, the readout, the pointer.
struct DesktopView: View {
    private var state: DesktopState { DesktopState.shared }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Backdrop().ignoresSafeArea()
            HStack {
                Text("PL DEV").font(.headline)
                Spacer()
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(context.date, style: .time).font(.headline.monospacedDigit())
                }
            }
            .padding(.horizontal, 24).frame(height: 44)
            .background(.ultraThinMaterial)

            sectionWindow
                .frame(width: 430, height: min(820, state.size.height - 120))
                .position(x: state.size.width / 2, y: 44 + (state.size.height - 44) / 2)

            VStack(alignment: .leading, spacing: 4) {
                Text("Mouse: \(state.mice) · moves read: \(state.mouseEvents) · keyboard: \(state.keyboard ? "yes" : "no")")
                ForEach(Array(state.log.prefix(4).enumerated()), id: \.offset) { _, line in Text(line).lineLimit(1) }
            }
            .font(.system(size: 16).monospacedDigit())
            .foregroundStyle(.white.opacity(0.85))
            .padding(12)
            .frame(width: 400, alignment: .leading)
            .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .position(x: 212, y: 44 + 80)
            .allowsHitTesting(false)

            Image(systemName: "cursorarrow")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black, radius: 2)
                .position(x: state.cursor.x + 9, y: state.cursor.y + 13)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }

    private var sectionWindow: some View {
        let section = SectionRegistry.section(state.open)
        return VStack(spacing: 0) {
            Text(section?.manifest.title ?? "Nothing open")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity).frame(height: 36)
                .background(.thinMaterial)
            NavigationStack {
                if let section { section.makeRoot(model: AppModel.shared) } else { Color.clear }
            }
            .id(state.open)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 12)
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
                        Button(m.title) { state.open = m.id; state.note("opened \(m.title)") }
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
                                let dx = g.translation.width - last.width, dy = g.translation.height - last.height
                                last = g.translation
                                travelled += abs(dx) + abs(dy)
                                state.move(dx: dx * 3.2, dy: dy * 3.2)
                            }
                            .onEnded { _ in
                                if travelled < 6 { state.click() }   // a tap is a click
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
    static func handle(link: DeepLink, model: AppModel) -> Bool { true }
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
            try? await Task.sleep(for: .milliseconds(700))   // the turn finishes before the windows are measured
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Menu {
                    ForEach(state.apps) { m in
                        Button(m.title) { state.open = m.id; state.note("opened \(m.title)") }
                    }
                } label: { Label("Open an app", systemImage: "macwindow").frame(minHeight: 44) }
                Spacer()
                Text("On your display").font(.footnote).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.white.opacity(0.10))
                    .overlay { Text("Drag to move · tap to click").font(.footnote).foregroundStyle(.secondary) }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { g in
                                let dx = g.translation.width - last.width, dy = g.translation.height - last.height
                                last = g.translation
                                travelled += abs(dx) + abs(dy)
                                state.move(dx: dx * 3.2, dy: dy * 3.2)
                            }
                            .onEnded { _ in
                                if travelled < 6 { state.click() }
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
