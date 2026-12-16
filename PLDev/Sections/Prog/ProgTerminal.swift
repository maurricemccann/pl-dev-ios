import CryptoKit
import NIOCore
import NIOSSH
import NIOTransportServices
import SwiftTerm
import SwiftUI
import UniformTypeIdentifiers

// A terminal inside PL Prog (S355, his ask 11-27: "a terminal frame to follow along the lessons"; spec "PL PROG TERMINAL" in the
// vault). SSH to the Linux box he learns on, with Apple's swift-nio-ssh and SwiftTerm. The address and password are typed by him on
// the phone (password in the Keychain); nothing of his is in this repo. The host key is trusted once and then held to.

private enum ProgSSHError: LocalizedError {
    case timedOut, closed, hostKeyChanged, unreachable
    var errorDescription: String? {
        switch self {
        case .unreachable: "Can\u{2019}t reach that address. Is Tailscale on, and the computer awake?"
        case .timedOut: "No answer in 15 seconds. Is the computer on and reachable?"
        case .closed: "The connection closed. Check the user name and password."
        case .hostKeyChanged: "This computer\u{2019}s identity changed since last time. Forget it only if you reinstalled it."
        }
    }
}

/// Trust on first use: the first key seen for an address is kept; a different one is refused.
private final class ProgHostKey: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    let store: String
    private(set) var changed = false
    init(host: String, port: Int) { store = "prog.hostkey.\(host):\(port)" }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        let seen = String(openSSHPublicKey: hostKey)
        if let known = UserDefaults.standard.string(forKey: store), known != seen {
            changed = true
            validationCompletePromise.fail(ProgSSHError.hostKeyChanged)
        } else {
            UserDefaults.standard.set(seen, forKey: store)
            validationCompletePromise.succeed(())
        }
    }
}

/// Log in with this phone's key first (once it is on the computer), then the password (S357: "Let's do all now").
private final class ProgAuth: NIOSSHClientUserAuthenticationDelegate, @unchecked Sendable {
    let user: String, password: String, key: NIOSSHPrivateKey?
    private var triedKey = false, triedPassword = false
    init(user: String, password: String, key: NIOSSHPrivateKey?) { self.user = user; self.password = password; self.key = key }

    func nextAuthenticationType(availableMethods: NIOSSHAvailableUserAuthenticationMethods,
                                nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>) {
        if let key, !triedKey, availableMethods.contains(.publicKey) {
            triedKey = true
            nextChallengePromise.succeed(.init(username: user, serviceName: "", offer: .privateKey(.init(privateKey: key))))
        } else if !password.isEmpty, !triedPassword, availableMethods.contains(.password) {
            triedPassword = true
            nextChallengePromise.succeed(.init(username: user, serviceName: "", offer: .password(.init(password: password))))
        } else {
            nextChallengePromise.succeed(nil)
        }
    }
}

/// One command on its own channel (no terminal): sends `input` then end-of-file, collects what comes back. Files ride this.
private final class ProgExec: ChannelDuplexHandler, @unchecked Sendable {
    typealias InboundIn = SSHChannelData
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = SSHChannelData

    private let command: String, input: [UInt8]
    private let done: EventLoopPromise<[UInt8]>
    private var collected: [UInt8] = []
    private var failed = false, finished = false

    init(command: String, input: [UInt8], done: EventLoopPromise<[UInt8]>) { self.command = command; self.input = input; self.done = done }

    func handlerAdded(context: ChannelHandlerContext) {
        context.channel.setOption(ChannelOptions.allowRemoteHalfClosure, value: true).whenFailure { _ in }
    }

    func channelActive(context: ChannelHandlerContext) {
        context.triggerUserOutboundEvent(SSHChannelRequestEvent.ExecRequest(command: command, wantReply: false), promise: nil)
        if !input.isEmpty {
            context.write(wrapOutboundOut(SSHChannelData(type: .channel, data: .byteBuffer(ByteBuffer(bytes: input)))), promise: nil)
        }
        context.flush()
        context.close(mode: .output, promise: nil)   // end-of-file: `cat > file` finishes writing
        context.fireChannelActive()
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let d = unwrapInboundIn(data)
        guard case .byteBuffer(let b) = d.data, d.type == .channel else { return }
        collected += Array(b.readableBytesView)
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if let s = event as? SSHChannelRequestEvent.ExitStatus, s.exitStatus != 0 { failed = true }
        context.fireUserInboundEventTriggered(event)
    }

    func channelInactive(context: ChannelHandlerContext) {
        if !finished { finished = true; if failed { done.fail(ProgSSHError.closed) } else { done.succeed(collected) } }
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        if !finished { finished = true; done.fail(error) }
        context.close(promise: nil)
    }
}

/// A computer he connects to, saved by name (password per computer in the Keychain).
struct ProgHost: Codable, Hashable, Identifiable {
    var name: String, host: String, port: String, user: String
    var id: String { "\(user)@\(host):\(port)" }
}

/// The shell channel: asks for a terminal and a shell, passes bytes both ways.
private final class ProgShell: ChannelDuplexHandler, @unchecked Sendable {
    typealias InboundIn = SSHChannelData
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = SSHChannelData

    private let cols: Int, rows: Int
    private let output: @Sendable ([UInt8]) -> Void
    private let ended: @Sendable () -> Void

    init(cols: Int, rows: Int, output: @escaping @Sendable ([UInt8]) -> Void, ended: @escaping @Sendable () -> Void) {
        self.cols = cols; self.rows = rows; self.output = output; self.ended = ended
    }

    func handlerAdded(context: ChannelHandlerContext) {
        context.channel.setOption(ChannelOptions.allowRemoteHalfClosure, value: true).whenFailure { _ in }
    }

    func channelActive(context: ChannelHandlerContext) {
        context.triggerUserOutboundEvent(SSHChannelRequestEvent.PseudoTerminalRequest(
            wantReply: false, term: "xterm-256color", terminalCharacterWidth: cols, terminalRowHeight: rows,
            terminalPixelWidth: 0, terminalPixelHeight: 0, terminalModes: SSHTerminalModes([:])), promise: nil)
        context.triggerUserOutboundEvent(SSHChannelRequestEvent.ShellRequest(wantReply: false), promise: nil)
        context.fireChannelActive()
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        guard case .byteBuffer(let b) = unwrapInboundIn(data).data else { return }
        output(Array(b.readableBytesView))
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let bytes = unwrapOutboundIn(data)
        context.write(wrapOutboundOut(SSHChannelData(type: .channel, data: .byteBuffer(bytes))), promise: promise)
    }

    func channelInactive(context: ChannelHandlerContext) {
        ended()
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) { context.close(promise: nil) }
}

/// One session, kept while he moves between lessons.
@MainActor @Observable final class ProgTerm {
    static let shared = ProgTerm()

    enum State: Equatable { case idle, connecting, connected }
    private(set) var state = State.idle
    private(set) var problem: String?
    private(set) var keyChanged = false
    /// The full-screen terminal sits on glass (his 11-29: "the whole terminal, like the desktop, a bit see through").
    var glass = false
    var openNext = false   // set by Home's long-press "Open terminal": PL Prog opens straight on the terminal page

    var host = UserDefaults.standard.string(forKey: "prog.ssh.host") ?? "" { didSet { UserDefaults.standard.set(host, forKey: "prog.ssh.host") } }
    var port = UserDefaults.standard.string(forKey: "prog.ssh.port") ?? "2222" { didSet { UserDefaults.standard.set(port, forKey: "prog.ssh.port") } }
    var user = UserDefaults.standard.string(forKey: "prog.ssh.user") ?? "r1" { didSet { UserDefaults.standard.set(user, forKey: "prog.ssh.user") } }
    /// Saved computers (S357). Picking one fills host, port and user above.
    var hosts: [ProgHost] = (UserDefaults.standard.data(forKey: "prog.ssh.hosts")).flatMap { try? JSONDecoder().decode([ProgHost].self, from: $0) } ?? [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(hosts), forKey: "prog.ssh.hosts") }
    }
    /// He was connected and did not press Disconnect: coming back to the app logs in again.
    var autoConnect = UserDefaults.standard.bool(forKey: "prog.ssh.auto") { didSet { UserDefaults.standard.set(autoConnect, forKey: "prog.ssh.auto") } }
    @ObservationIgnored private var leftAt: Date?
    var fontSize = UserDefaults.standard.object(forKey: "prog.term.size") as? Double ?? 12 { didSet { UserDefaults.standard.set(fontSize, forKey: "prog.term.size") } }

    @ObservationIgnored private var connection: Channel?
    @ObservationIgnored private var shell: Channel?
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private lazy var delegate = ProgTermDelegate(self)
    @ObservationIgnored private(set) lazy var view: TerminalView = {
        let v = TerminalView(frame: CGRect(x: 0, y: 0, width: 360, height: 300), font: Self.font(12))
        // house palette (his ask 11-29 "theme it to house themes"): ground, cream text, gold cursor, and the 16 basic
        // colours programs use (ls, eza, bat's ansi theme, errors).
        func c(_ hex: Int) -> SwiftTerm.Color {
            SwiftTerm.Color(red: UInt16((hex >> 16) & 0xff) * 257, green: UInt16((hex >> 8) & 0xff) * 257, blue: UInt16(hex & 0xff) * 257)
        }
        // Phosphor set (his pick 11-30 on the side-by-side swatches, after the panel went green on black): red stays red for errors,
        // yellow for warnings, everything else in his greens (#5cf27e key, #2c8a45 deep, #a8f5b8 text). Was the gold house set.
        v.installColors([0x0e2416, 0xe5534b, 0x2c8a45, 0xd6c34a, 0x48d8a0, 0x9fe870, 0x66e0c0, 0xa8f5b8,
                         0x3f6e4b, 0xff7b72, 0x5cf27e, 0xf0e27a, 0x7af5c8, 0xc8ff8a, 0xa0ffe0, 0xe4ffe9].map(c))
        // see-through (his 11-29, from the starship video): the app's wallpaper shows faintly behind the text
        v.nativeBackgroundColor = UIColor(red: 14 / 255, green: 12 / 255, blue: 8 / 255, alpha: 0.86)
        v.isOpaque = false
        v.nativeForegroundColor = UIColor(red: 239 / 255, green: 233 / 255, blue: 220 / 255, alpha: 1)
        v.caretColor = UIColor(red: 201 / 255, green: 168 / 255, blue: 76 / 255, alpha: 1)
        v.terminalDelegate = delegate
        v.font = Self.font(fontSize)
        v.addGestureRecognizer(UIPinchGestureRecognizer(target: delegate, action: #selector(ProgTermDelegate.pinched(_:))))
        return v
    }()

    /// The ground, text and cursor follow the house palette he picked (his 11-29 crown: "palette follows theme").
    func applyTheme(_ p: HousePalette) {
        // SwiftTerm 1.18 paints the default ground from the view's LAYER (set once at setup, never updated) and expects the
        // native colour to be clear on top of it. Setting only the native colour left an opaque layer underneath (his
        // 11-29 screenshot: a solid black terminal under the glass). So: the layer carries the ground and its see-through.
        // on glass 0.72: a black terminal with his tile faint behind it (his 11-30 "green/black"; 0.14 earlier that night read as no panel)
        view.layer.backgroundColor = UIColor(p.groundColor).withAlphaComponent(glass ? 0.72 : 0.9).cgColor
        view.nativeBackgroundColor = UIColor(p.groundColor).withAlphaComponent(0)
        view.nativeForegroundColor = UIColor(p.textColor)
        view.caretColor = UIColor(p.keyColor)
    }

    /// JetBrains Mono, bundled (his 11-29 powerline prompt needs its arrow shapes; same font as the R1 desktop and Termux).
    static func font(_ size: Double) -> UIFont {
        UIFont(name: "JetBrainsMono-Regular", size: CGFloat(size)) ?? UIFont.monospacedSystemFont(ofSize: CGFloat(size), weight: .regular)
    }

    /// Pinch: text size 9 to 24, kept for next time.
    func setFontSize(_ size: Double) {
        let s = min(24, max(9, size))
        guard abs(s - fontSize) >= 0.5 else { return }
        fontSize = s
        view.font = Self.font(s)
    }

    private static func passwordAccount(_ host: String) -> String { "prog.ssh.password.\(host)" }
    /// The password for the address in the form; the older single entry is the fallback.
    static func password() -> String {
        let h = ProgTerm.shared.host.trimmingCharacters(in: .whitespaces)
        return (KeyStore.load(account: passwordAccount(h)) ?? KeyStore.load(account: "prog.ssh.password")).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// This phone's own SSH key, made once and kept in the Keychain (only its public half ever leaves the phone).
    static func phoneKey() -> Curve25519.Signing.PrivateKey? {
        if let raw = KeyStore.load(account: "prog.ssh.key"), let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) { return k }
        let k = Curve25519.Signing.PrivateKey()
        do { try KeyStore.save(k.rawRepresentation, account: "prog.ssh.key") } catch { return nil }
        return k
    }
    static func publicKeyLine() -> String? {
        phoneKey().map { String(openSSHPublicKey: NIOSSHPrivateKey(ed25519Key: $0).publicKey) + " pl-prog-iphone" }
    }

    /// Types the command that adds this phone's key to the connected computer, then presses return.
    func addPhoneKey() {
        guard state == .connected, let line = Self.publicKeyLine() else { problem = "Connect first, then add the key."; return }
        type("mkdir -p ~/.ssh && chmod 700 ~/.ssh && { grep -qxF '\(line)' ~/.ssh/authorized_keys 2>/dev/null || echo '\(line)' >> ~/.ssh/authorized_keys; } && chmod 600 ~/.ssh/authorized_keys && echo key added\n")
    }

    func saveHost(named name: String) {
        let h = ProgHost(name: name.isEmpty ? host : name, host: host.trimmingCharacters(in: .whitespaces), port: port, user: user)
        hosts.removeAll { $0.id == h.id }
        hosts.append(h)
    }
    func pick(_ h: ProgHost) { host = h.host; port = h.port; user = h.user }

    func wentToBackground() { leftAt = Date() }
    /// Back in the app: a link away more than 15 s is probably dead even if it still says connected, so it is replaced.
    func cameBack() {
        defer { leftAt = nil }
        if state == .connected, let t = leftAt, Date().timeIntervalSince(t) > 15 { connect(password: Self.password()) } else { reconnectIfWanted() }
    }

    /// Back in the app after the link dropped: log in again with what is saved.
    func reconnectIfWanted() {
        guard autoConnect, state == .idle, !host.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        connect(password: Self.password())
    }

    func connect(password: String) {
        let host = host.trimmingCharacters(in: .whitespaces), user = user.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, !user.isEmpty, let port = Int(port), (1...65535).contains(port) else {
            problem = "Fill in the address, port and user."; return
        }
        if !password.isEmpty {
            do { try KeyStore.save(Data(password.utf8), account: Self.passwordAccount(host)) } catch { problem = "The Keychain refused the password." }
        }
        let phone = Self.phoneKey().map { NIOSSHPrivateKey(ed25519Key: $0) }
        drop()
        attempt += 1
        let mine = attempt
        state = .connecting; problem = nil; keyChanged = false
        let cols = max(20, view.getTerminal().cols), rows = max(5, view.getTerminal().rows)
        let key = ProgHostKey(host: host, port: port)
        let output: @Sendable ([UInt8]) -> Void = { bytes in
            DispatchQueue.main.async { MainActor.assumeIsolated { ProgTerm.shared.receive(bytes, mine) } }
        }
        let ended: @Sendable () -> Void = { DispatchQueue.main.async { MainActor.assumeIsolated { ProgTerm.shared.ended(mine) } } }
        Task {
            do {
                let (conn, sh) = try await Self.open(host: host, port: port, auth: ProgAuth(user: user, password: password, key: phone), key: key,
                                                     cols: cols, rows: rows, output: output, ended: ended)
                guard mine == attempt else { conn.close(promise: nil); return }
                connection = conn; shell = sh; state = .connected; autoConnect = true
            } catch {
                guard mine == attempt else { return }
                state = .idle
                keyChanged = key.changed
                problem = key.changed ? ProgSSHError.hostKeyChanged.errorDescription : error.localizedDescription
            }
        }
    }

    nonisolated private static func open(host: String, port: Int, auth: ProgAuth, key: ProgHostKey, cols: Int, rows: Int,
                                         output: @escaping @Sendable ([UInt8]) -> Void,
                                         ended: @escaping @Sendable () -> Void) async throws -> (Channel, Channel) {
        // Apple's own networking (Network.framework): plain sockets timed out on his iPhone over cellular + Tailscale (11-27)
        let bootstrap = NIOTSConnectionBootstrap(group: NIOTSEventLoopGroup.singleton)
            .connectTimeout(.seconds(10))
            .channelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    let ssh = NIOSSHHandler(role: .client(.init(userAuthDelegate: auth,
                                                                serverAuthDelegate: key)),
                                            allocator: channel.allocator, inboundChildChannelInitializer: nil)
                    try channel.pipeline.syncOperations.addHandler(ssh)
                }
            }
        let connection: Channel
        do { connection = try await bootstrap.connect(host: host, port: port).get() } catch { throw ProgSSHError.unreachable }
        do {
            let shell: Channel = try await connection.eventLoop.flatSubmit { () -> EventLoopFuture<Channel> in
                let promise = connection.eventLoop.makePromise(of: Channel.self)
                // a wrong password closes the link; a silent server is cut off by the clock
                connection.closeFuture.whenComplete { _ in promise.fail(ProgSSHError.closed) }
                connection.eventLoop.scheduleTask(in: .seconds(15)) { promise.fail(ProgSSHError.timedOut) }
                do {
                    let ssh = try connection.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
                    ssh.createChannel(promise, channelType: .session) { child, _ in
                        child.eventLoop.makeCompletedFuture {
                            try child.pipeline.syncOperations.addHandler(ProgShell(cols: cols, rows: rows, output: output, ended: ended))
                        }
                    }
                } catch {
                    promise.fail(error)
                }
                return promise.futureResult
            }.get()
            return (connection, shell)
        } catch {
            connection.close(promise: nil)
            throw error
        }
    }

    private func receive(_ bytes: [UInt8], _ from: Int) {
        guard from == attempt else { return }
        view.feed(byteArray: bytes[...])
    }

    private var lastAutoRetry = Date.distantPast
    private func ended(_ from: Int) {
        guard from == attempt else { return }
        connection?.close(promise: nil)
        connection = nil; shell = nil; state = .idle
        problem = "Disconnected."
        // a drop while he is looking: try once more, but at most once in 30 s, so a shell that closes at once cannot loop logins (review 12-16)
        if UIApplication.shared.applicationState == .active, Date().timeIntervalSince(lastAutoRetry) > 30 { lastAutoRetry = Date(); reconnectIfWanted() }
    }

    /// Files (S357): one command per channel on the open connection. `cat > path` takes the bytes; `cat path` gives them back.
    private func exec(_ command: String, input: [UInt8] = []) async throws -> [UInt8] {
        guard let conn = connection else { throw ProgSSHError.closed }
        return try await conn.eventLoop.flatSubmit { () -> EventLoopFuture<[UInt8]> in
            let done = conn.eventLoop.makePromise(of: [UInt8].self)
            do {
                let ssh = try conn.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
                let opened = conn.eventLoop.makePromise(of: Channel.self)
                opened.futureResult.whenFailure { done.fail($0) }
                ssh.createChannel(opened, channelType: .session) { child, _ in
                    child.eventLoop.makeCompletedFuture {
                        try child.pipeline.syncOperations.addHandler(ProgExec(command: command, input: input, done: done))
                    }
                }
            } catch {
                done.fail(error)
            }
            return done.futureResult
        }.get()
    }

    nonisolated static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Sends a file into ~/Downloads on the computer; returns where it landed.
    func upload(_ data: Data, name: String) async throws -> String {
        let safe = name.replacingOccurrences(of: "/", with: "-")
        _ = try await exec("mkdir -p ~/Downloads && cat > ~/Downloads/" + Self.quoted(safe), input: Array(data))
        return "~/Downloads/" + safe
    }

    /// The newest picture in ~/Pictures/pieces as "seconds name" (stat), or nil when there is none. No glob: his shell is zsh,
    /// where an unmatched glob is an error, so ls is filtered instead.
    func newestPicture() async -> String? {
        let cmd = "cd ~/Pictures/pieces 2>/dev/null && f=$(ls -t | grep -iE '\\.(png|jpe?g)$' | head -1) && [ -n \"$f\" ] && stat -c '%Y %n' -- \"$f\""
        guard let out = try? await exec(cmd), let line = String(bytes: out, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !line.isEmpty else { return nil }
        return line
    }

    /// Gets a file from the computer (a path like ~/Pictures/pieces/h13.png).
    func download(_ path: String) async throws -> Data {
        let p = path.trimmingCharacters(in: .whitespaces)
        let remote = p.hasPrefix("~/") ? "~/" + Self.quoted(String(p.dropFirst(2))) : Self.quoted(p)
        return Data(try await exec("cat " + remote))
    }

    /// His Disconnect: also stops auto-connect until he connects again.
    func disconnect() {
        autoConnect = false
        drop()
    }

    private func drop() {
        attempt += 1
        connection?.close(promise: nil)
        connection = nil; shell = nil; state = .idle
    }

    func send(_ bytes: [UInt8]) {
        shell?.writeAndFlush(ByteBuffer(bytes: bytes), promise: nil)
    }

    /// A lesson command, typed at the prompt; he presses return himself.
    func type(_ command: String) { send(Array(command.utf8)) }

    func resized(cols: Int, rows: Int) {
        shell?.pipeline.triggerUserOutboundEvent(SSHChannelRequestEvent.WindowChangeRequest(
            terminalCharacterWidth: cols, terminalRowHeight: rows, terminalPixelWidth: 0, terminalPixelHeight: 0), promise: nil)
    }

    func forgetHostKey() {
        UserDefaults.standard.removeObject(forKey: "prog.hostkey.\(host.trimmingCharacters(in: .whitespaces)):\(port)")
        keyChanged = false; problem = nil
    }
}

@MainActor private final class ProgTermDelegate: NSObject, @preconcurrency TerminalViewDelegate {
    weak var term: ProgTerm?
    init(_ term: ProgTerm) { self.term = term }
    func send(source: TerminalView, data: ArraySlice<UInt8>) { term?.send(Array(data)) }
    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) { term?.resized(cols: newCols, rows: newRows) }
    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func scrolled(source: TerminalView, position: Double) {}
    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}   // a remote machine never opens pages here
    func bell(source: TerminalView) {}
    func clipboardCopy(source: TerminalView, content: Data) {}   // nor writes the clipboard
    func clipboardRead(source: TerminalView) -> Data? { nil }    // nor reads it
    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}

    private var pinchStart = 12.0
    @objc func pinched(_ g: UIPinchGestureRecognizer) {
        guard let term else { return }
        if g.state == .began { pinchStart = term.fontSize }
        if g.state == .changed || g.state == .ended { term.setFontSize(pinchStart * Double(g.scale)) }
    }
}

private struct ProgTermScreen: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let holder = UIView()
        holder.backgroundColor = .clear   // the terminal's own see-through ground shows the wallpaper; no black edge
        return holder
    }
    /// The one terminal view moves to whichever lesson is showing, with its scrollback.
    func updateUIView(_ holder: UIView, context: Context) {
        let view = ProgTerm.shared.view
        guard view.superview !== holder else { return }
        view.removeFromSuperview()
        view.frame = holder.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        holder.addSubview(view)
    }
}

/// The lower part of a lesson: the terminal, or how to connect it.
struct ProgTerminalPane: View {
    /// The full-screen terminal sits on glass, see-through to the wallpaper; a lesson's lower pane stays solid.
    /// No panels over it (his 11-29: "it should all be in the terminal, no separate panels"): the R1's own greeting carries the readouts.
    var hud = false
    @State private var term = ProgTerm.shared
    /// Phosphor green on black, whatever PL DEV theme is on (his 11-30 "a terminal green/black for the terminal panel",
    /// replacing his 11-29 "Lock it to gold").
    private let phosphor = HousePalette(name: "prog-phosphor", ground: "#020804", text: "#a8f5b8", key: "#5cf27e", accent: "#5cf27e")
    @State private var setUp = false
    @State private var files = false
    @State private var picture = false
    @State private var naming = false
    @State private var name = ""
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                let status = term.state == .connected ? "Connected" : term.state == .connecting ? "Connecting" : "Not connected"
                if hud {
                    // his 11-29 drawing: no title bar; the terminal mark is the way back, a dot is the status, the rows it frees go to the terminal
                    Button { dismiss() } label: { Label("Back to PL Prog", systemImage: "terminal").labelStyle(.iconOnly).font(.title3) }
                        .frame(minWidth: 44, minHeight: 44).accessibilityLabel("Back to PL Prog")
                    Circle().fill(term.state == .connected ? Color.green : term.state == .connecting ? Color.orange : Color.gray)
                        .frame(width: 12, height: 12).padding(.leading, 6).accessibilityLabel(status)
                } else {
                    Text(status).font(Font.pl(.footnote)).foregroundStyle(.secondary)
                }
                Spacer()
                if term.state == .connected {
                    Button { term.view.resignFirstResponder() } label: { Label("Hide keyboard", systemImage: "keyboard.chevron.compact.down") }
                        .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44).accessibilityLabel("Hide keyboard")
                    // his own clipboard, on his tap (the computer still cannot read it by itself)
                    Button { if let t = UIPasteboard.general.string { term.type(t) } } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                        .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44).accessibilityLabel("Paste")
                    Button { files = true } label: { Label("Files", systemImage: "arrow.up.arrow.down.square") }
                        .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44).accessibilityLabel("Files")
                    Button { picture.toggle() } label: { Label(picture ? "Hide picture" : "Picture", systemImage: picture ? "photo.fill" : "photo") }
                        .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44).accessibilityLabel(picture ? "Hide picture" : "Show picture")
                    Menu {
                        Button("Save this computer", systemImage: "bookmark") { name = ""; naming = true }
                        Button("Add this phone\u{2019}s key", systemImage: "key") { term.addPhoneKey() }
                        Button("Switch to zsh", systemImage: "terminal") { term.type("exec zsh\n") }
                        Button("Switch to bash", systemImage: "terminal") { term.type("exec bash\n") }
                        // his ask 11-30 "there shouldn't be two live sessions... is there a button": ~/bin/tidy on the R1 closes your other logins, keeps this one
                        Button("Close my other sessions", systemImage: "rectangle.stack.badge.minus") { term.type("tidy\n") }
                        Button("Disconnect", systemImage: "xmark.circle", role: .destructive) { term.disconnect() }
                    } label: { Label("More", systemImage: "ellipsis.circle").labelStyle(.iconOnly) }
                        .frame(minWidth: 44, minHeight: 44).accessibilityLabel("More: save, key, shell, disconnect")
                } else {
                    Button("Connect") { setUp = true }.frame(minWidth: 44, minHeight: 44).disabled(term.state == .connecting)
                }
            }
            .padding(.horizontal, 12)
            if let p = term.problem {
                Text(p).font(Font.pl(.footnote)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.bottom, 4)
            }
            if picture && term.state == .connected {
                ProgPicturePane().frame(height: 220)
                Divider()
            }
            ProgTermScreen()
        }
        .sheet(isPresented: $setUp) { ProgConnectSheet() }
        .sheet(isPresented: $files) { ProgFilesSheet() }
        .tint(phosphor.keyColor)   // the row's buttons in the terminal's own colour, not the app theme's colour (his 11-29 'looks a bit weird': pink icons on the gold terminal)
        .modifier(ProgGlass(on: hud, palette: phosphor))
        .onAppear { term.glass = hud; term.applyTheme(phosphor); term.reconnectIfWanted() }
        .onChange(of: phase) { _, now in
            if now == .background { term.wentToBackground() }
            if now == .active { term.cameBack() }
        }
        .alert("Save this computer", isPresented: $naming) {
            TextField("Name, like R1", text: $name)
            Button("Save") { term.saveHost(named: name) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("It shows in Connect next time, so you tap it instead of typing the address.") }
    }
}

/// The newest picture his code saved (S357 spec "PL PROG PICTURE PANEL"): checks every 3 s, downloads only when it changes.
private struct ProgPicturePane: View {
    @State private var term = ProgTerm.shared
    @State private var stamp: String?
    @State private var image: UIImage?
    @State private var full = false

    var body: some View {
        ZStack {
            ProgSyntax.ground
            if let image {
                Button { full = true } label: { Image(uiImage: image).resizable().scaledToFit() }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Your newest picture, \(name). Opens full screen.")
                    .overlay(alignment: .bottomLeading) {
                        Text(name).font(ProgSyntax.font(11)).foregroundStyle(.secondary).padding(6)
                    }
            } else {
                Text(stamp == nil ? "Your pictures show here when your code saves one in ~/Pictures/pieces." : "Loading the picture")
                    .font(Font.pl(.footnote)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
            }
        }
        .task {
            while !Task.isCancelled {
                if term.state == .connected, let now = await term.newestPicture(), now != stamp {
                    let file = String(now.split(separator: " ", maxSplits: 1).last ?? "")
                    if let data = try? await term.download("~/Pictures/pieces/" + file), let img = UIImage(data: data) {
                        image = img; stamp = now
                    }
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
        .sheet(isPresented: $full) {
            NavigationStack {
                ZStack { ProgSyntax.ground.ignoresSafeArea(); if let image { Image(uiImage: image).resizable().scaledToFit() } }
                    .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { full = false } } }
            }
        }
    }

    private var name: String { stamp.map { String($0.split(separator: " ", maxSplits: 1).last ?? "") } ?? "" }
}

/// Files between the phone and the computer (S357): send one into ~/Downloads, or get one back to share or save.
private struct ProgFilesSheet: View {
    @State private var term = ProgTerm.shared
    @State private var picking = false
    @State private var path = "~/Pictures/pieces/"
    @State private var note: String?
    @State private var busy = false
    @State private var fetched: URL?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Choose a file to send") { picking = true }.disabled(busy)
                } header: { Text("Phone to computer") } footer: { Text("It lands in ~/Downloads on the computer.") }
                Section {
                    TextField("Path on the computer", text: $path).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Get this file") { get() }.disabled(busy || path.hasSuffix("/"))
                    if let fetched { ShareLink(item: fetched) { Label("Share or save " + fetched.lastPathComponent, systemImage: "square.and.arrow.up") } }
                } header: { Text("Computer to phone") } footer: { Text("Type the full path, like ~/Pictures/pieces/h13-glyphguy.png. ll in the terminal shows the names.") }
                if busy { Section { ProgressView() } }
                if let note { Section { Text(note).font(Font.pl(.footnote)) } }
            }
            .navigationTitle("Files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.item]) { result in send(result) }
        }
    }

    private func send(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { note = "Nothing chosen."; return }
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { note = "Could not read that file."; return }
        busy = true; note = nil
        Task {
            do { note = "Sent: " + (try await term.upload(data, name: url.lastPathComponent)) } catch { note = "Could not send it: the connection closed." }
            busy = false
        }
    }

    private func get() {
        busy = true; note = nil; fetched = nil
        let p = path
        Task {
            do {
                let data = try await term.download(p)
                let out = FileManager.default.temporaryDirectory.appendingPathComponent((p as NSString).lastPathComponent)
                try data.write(to: out)
                fetched = out
                note = "Got \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))."
            } catch {
                note = "Could not get it. Check the path (ll shows the exact names)."
            }
            busy = false
        }
    }
}

private struct ProgConnectSheet: View {
    @State private var term = ProgTerm.shared
    @State private var password = ProgTerm.password()
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if !term.hosts.isEmpty {
                    Section("Saved computers") {
                        ForEach(term.hosts) { h in
                            Button { term.pick(h); password = ProgTerm.password() } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(h.name).font(Font.pl(.body))
                                    Text(h.id).font(Font.pl(.footnote)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete { term.hosts.remove(atOffsets: $0) }
                    }
                }
                Section {
                    TextField("Address", text: $term.host).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    TextField("Port", text: $term.port).keyboardType(.numberPad)
                    TextField("User", text: $term.user).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Password", text: $password)
                } footer: {
                    Text("The computer you learn on, over your own network or Tailscale. The password stays in this iPhone\u{2019}s Keychain. Once this phone\u{2019}s key is on the computer, leave the password empty.")
                }
                Section {
                    TextField("Name, like R1", text: $name)
                    Button("Save this computer") { term.saveHost(named: name); name = "" }.disabled(term.host.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Section {} footer: {
                    Text("No password next time: once connected, tap \u{2026} in the terminal bar, then Add this phone\u{2019}s key. The terminal says key added.")
                }
                if term.keyChanged {
                    Section { Button("Forget the old identity", role: .destructive) { term.forgetHostKey() } }
                }
            }
            .navigationTitle("Terminal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Connect") { term.connect(password: password); dismiss() } }
            }
        }
    }
}
