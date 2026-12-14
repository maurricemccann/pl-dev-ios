import SwiftUI
import UIKit
import GameController

// Desktop mode, phase 0: the spike (vault: Plans/SPEC - PL DEV DESKTOP MODE (S368), his ask 12-13).
// Plug the phone into a display and PL DEV draws its own desktop there. iOS gives that display a scene that takes
// no touches, so the pointer is ours: a small trackpad on the phone, and a mouse where iOS hands one over.
// This build exists to measure three things on his phone: does the scene connect, does a mouse report,
// and what a click and a scroll can do to an existing section. The log on the phone shows each answer.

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
    var previewing = false         // the developer setting: the desktop drawn on the phone itself, no display needed

    @ObservationIgnored weak var window: UIWindow?
    @ObservationIgnored private var attached = Set<ObjectIdentifier>()
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var previewWindow: DesktopPreviewWindow?

    /// Settings > Debug > Desktop mode preview. A 1280 x 720 desktop, scaled to the phone's width, in its own window
    /// at the top of the screen. It ignores fingers the way the real display does, so the trackpad is the only way in.
    func setPreview(_ on: Bool) {
        if !on {
            guard previewing else { return }
            previewWindow?.isHidden = true; previewWindow = nil
            previewing = false; connected = false
            note("preview ended")
            return
        }
        guard !connected else { note("a display is already connected"); return }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.session.role == .windowApplication }) else { return }
        let canvas = CGSize(width: 1280, height: 720)
        let screen = scene.coordinateSpace.bounds.size
        let scale = min(screen.width, screen.height * 16 / 9) / canvas.width
        let top = scene.windows.first?.safeAreaInsets.top ?? 0
        let w = DesktopPreviewWindow(windowScene: scene)
        w.frame = CGRect(origin: .zero, size: canvas)
        w.rootViewController = UIHostingController(rootView: DesktopView())
        w.windowLevel = .normal + 1
        w.transform = CGAffineTransform(scaleX: scale, y: scale)
        w.center = CGPoint(x: screen.width / 2, y: top + canvas.height * scale / 2)
        w.isHidden = false
        previewWindow = w; window = w
        size = canvas; cursor = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
        previewing = true; connected = true; padShown = true
        note("preview on, 1280 x 720")
        watchDevices()
    }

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

    /// Looks for a mouse and a keyboard every 2 seconds while the display is connected.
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

/// What the display shows: the ground, a top bar, one section in a window, the pointer.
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

/// The phone's side while a display is connected: a small trackpad, a scroll strip, a click, and the readout.
struct DesktopPad: View {
    private var state: DesktopState { DesktopState.shared }
    @State private var last = CGSize.zero
    @State private var travelled: CGFloat = 0
    @State private var lastScroll: CGFloat = 0

    var body: some View {
        if state.connected {
            if state.padShown { pad } else { chip }
        }
    }

    private var chip: some View {
        Button { state.padShown = true } label: { Label("Desktop", systemImage: "display") }
            .buttonStyle(.borderedProminent)
            .padding(.bottom, 12)
    }

    private var pad: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Desktop mode", systemImage: "display").font(.headline)
                Spacer()
                Menu {
                    ForEach(SectionRegistry.all.map(\.manifest), id: \.id) { m in
                        Button(m.title) { state.open = m.id; state.note("opened \(m.title)") }
                    }
                } label: { Label("Open", systemImage: "macwindow") }
                if state.previewing { Button("End preview") { state.setPreview(false) } }
                Button("Hide") { state.padShown = false }
            }
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.white.opacity(0.10))
                    .overlay { Text("Trackpad").font(.caption).foregroundStyle(.secondary) }
                    .frame(height: 150)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { g in
                                let dx = g.translation.width - last.width, dy = g.translation.height - last.height
                                last = g.translation
                                travelled += abs(dx) + abs(dy)
                                state.move(dx: dx * 2.4, dy: dy * 2.4)
                            }
                            .onEnded { _ in
                                if travelled < 6 { state.click() }   // a tap is a click
                                last = .zero; travelled = 0
                            }
                    )
                    .accessibilityLabel("Trackpad. Drag to move the pointer, tap to click.")
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.white.opacity(0.10))
                    .overlay { Image(systemName: "arrow.up.and.down").foregroundStyle(.secondary) }
                    .frame(width: 52, height: 150)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { g in
                                state.scroll(dy: -(g.translation.height - lastScroll) * 2)
                                lastScroll = g.translation.height
                            }
                            .onEnded { _ in lastScroll = 0 }
                    )
                    .accessibilityLabel("Scroll strip")
            }
            Button { state.click() } label: { Text("Click").frame(maxWidth: .infinity, minHeight: 44) }
                .buttonStyle(.bordered)
            Text("Mouse: \(state.mice) · moves read: \(state.mouseEvents) · keyboard: \(state.keyboard ? "yes" : "no")")
                .font(.caption.monospacedDigit())
            ForEach(Array(state.log.prefix(5).enumerated()), id: \.offset) { _, line in
                Text(line).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12).padding(.bottom, 8)
    }
}
