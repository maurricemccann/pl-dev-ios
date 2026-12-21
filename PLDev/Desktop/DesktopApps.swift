import SwiftUI
import UniformTypeIdentifiers
import WebKit

// The desktop's own apps (his ask 12-14: "a file management thing a browser a password saver the r1 Linux desktop when
// opening pl prog"). Browser, Files and its viewer, and the R1 Linux desktop are here; Passwords and Settings are in
// DesktopSettings.swift. The display has no keyboard of its own, so words are typed on the phone (`DesktopTypeRow`).

/// One web view and what it is showing: a Browser window, the R1 desktop, or the file viewer.
@MainActor @Observable final class DeskWeb: NSObject, WKNavigationDelegate {
    static let browser = DeskWeb()
    static let r1 = DeskWeb()
    static let viewer = DeskWeb()
    /// Browser windows after the first, by window id.
    static var extra: [String: DeskWeb] = [:]

    static func of(_ id: String) -> DeskWeb {
        if id == "web" { return browser }
        if let made = extra[id] { return made }
        let made = DeskWeb()
        extra[id] = made
        return made
    }

    let view: WKWebView
    var address = ""
    var loading = false
    var problem: String?
    /// Other addresses for the same page, tried in order when one does not answer.
    @ObservationIgnored private var fallbacks: [URL] = []
    var route = 0   // which address is being tried, counted from 1

    /// Opens the first address that answers. Each gets 7 seconds.
    func connect(_ routes: [URL]) {
        guard let first = routes.first else { return }
        fallbacks = Array(routes.dropFirst())
        route = 1
        problem = nil
        loading = true
        view.load(URLRequest(url: first, timeoutInterval: 7))
    }

    override init() {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.preferredContentMode = .desktop   // the wide layout of a site, not the phone one
        view = WKWebView(frame: .zero, configuration: config)
        super.init()
        view.navigationDelegate = self
    }

    /// An address opens; anything else is searched.
    func go(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var target: URL?
        if t.contains(" ") || !t.contains(".") {
            var parts = URLComponents(string: "https://www.bing.com/search")
            parts?.queryItems = [URLQueryItem(name: "q", value: t)]
            target = parts?.url
        } else {
            target = URL(string: t.contains("://") ? t : "https://" + t)
        }
        guard let target, let scheme = target.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            problem = "That is not a web address. Type it again on your phone."
            return
        }
        problem = nil
        view.load(URLRequest(url: target))
    }

    private static func quoted(_ text: String) -> String? {
        guard let data = try? JSONEncoder().encode(text) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Puts words into the box that was last clicked on the page.
    func insert(_ text: String) {
        guard let quoted = Self.quoted(text) else { return }
        view.evaluateJavaScript("(function(t){var e=document.activeElement;if(!e)return;if(!document.execCommand('insertText',false,t)&&'value' in e){e.value+=t;e.dispatchEvent(new Event('input',{bubbles:true}));}})(\(quoted))", completionHandler: nil)
    }

    /// Takes the last character out of the box that was last clicked on the page.
    func backspace() {
        view.evaluateJavaScript("(function(){var e=document.activeElement;if(!e)return;if(!document.execCommand('delete')&&'value' in e){e.value=e.value.slice(0,-1);e.dispatchEvent(new Event('input',{bubbles:true}));}})()", completionHandler: nil)
    }

    /// Sends the form the clicked box belongs to.
    func enter() {
        view.evaluateJavaScript("(function(){var e=document.activeElement;if(e&&e.form){if(e.form.requestSubmit){e.form.requestSubmit();}else{e.form.submit();}}})()", completionHandler: nil)
    }

    /// Words for the Linux desktop. A box on the R1's own web page (its password prompt) takes them as text; otherwise each
    /// character goes down the remote-desktop connection as a key press.
    func linuxType(_ text: String) {
        guard let quoted = Self.quoted(text) else { return }
        view.evaluateJavaScript("(function(t){var e=document.activeElement;if(e&&(e.tagName==='INPUT'||e.tagName==='TEXTAREA')&&e.id!=='noVNC_keyboardinput'){if(!document.execCommand('insertText',false,t)){e.value+=t;e.dispatchEvent(new Event('input',{bubbles:true}));}return;}import('./app/ui.js').then(function(m){var r=m.default.rfb;if(!r)return;Array.from(t).forEach(function(c){var k=c.codePointAt(0);r.sendKey(k===10?0xFF0D:(k<256?k:0x1000000+k),null);});});})(\(quoted))", completionHandler: nil)
    }

    /// One key for the Linux desktop (Enter, Backspace, Escape). `submit` sends the R1 page's own form when a box there is in use.
    func linuxKey(_ symbol: Int, submit: Bool = false) {
        view.evaluateJavaScript("(function(k,s){var e=document.activeElement;if(e&&e.tagName==='INPUT'&&e.id!=='noVNC_keyboardinput'){if(s&&e.form){if(e.form.requestSubmit){e.form.requestSubmit();}else{e.form.submit();}}else if(k===0xFF08){e.value=e.value.slice(0,-1);e.dispatchEvent(new Event('input',{bubbles:true}));}return;}import('./app/ui.js').then(function(m){var r=m.default.rfb;if(r){r.sendKey(k,null);}});})(\(symbol),\(submit))", completionHandler: nil)
    }

    /// One key going down or coming up on the Linux desktop: a hardware keyboard's keys, so Ctrl and Alt hold.
    func linuxKey(_ symbol: Int, down: Bool) {
        view.evaluateJavaScript("import('./app/ui.js').then(function(m){var r=m.default.rfb;if(r){r.sendKey(\(symbol),null,\(down));}})", completionHandler: nil)
    }

    /// A turn of the wheel at a point of a page that does not scroll by itself (the Linux desktop takes it as its own wheel).
    static func wheelScript(_ p: CGPoint, _ dy: CGFloat) -> String {
        "(function(x,y,d){var e=document.elementFromPoint(x,y)||document.body;e.dispatchEvent(new WheelEvent('wheel',{bubbles:true,cancelable:true,view:window,clientX:x,clientY:y,deltaY:d,deltaMode:0}));})(\(Int(p.x)),\(Int(p.y)),\(Int(dy)))"
    }

    /// A right click at a point of the Linux desktop: the right mouse button down and up where the pointer is.
    static func rightClickScript(_ p: CGPoint) -> String {
        "(function(x,y){var e=document.elementFromPoint(x,y);if(!e)return;['mousemove','mousedown','mouseup'].forEach(function(n){e.dispatchEvent(new MouseEvent(n,{bubbles:true,cancelable:true,view:window,clientX:x,clientY:y,button:n==='mousemove'?0:2,buttons:n==='mousedown'?2:0}));});})(\(Int(p.x)),\(Int(p.y)))"
    }

    /// A click at a point of the page, for when a sent touch does not land: the mouse events a desktop page listens for, then the link or button there.
    static func tapScript(_ p: CGPoint) -> String {
        "(function(x,y){var e=document.elementFromPoint(x,y);if(!e)return;var o={bubbles:true,cancelable:true,view:window,clientX:x,clientY:y,button:0};['mousedown','mouseup'].forEach(function(n){e.dispatchEvent(new MouseEvent(n,o));});var t=e.closest('a,button,input,textarea,select,label,summary,[role=button],[onclick]')||e;if(t.focus){t.focus();}t.click();})(\(Int(p.x)),\(Int(p.y)))"
    }

    private func sync(_ webView: WKWebView, _ error: Error? = nil) {
        loading = webView.isLoading
        if let url = webView.url, !url.isFileURL { address = url.absoluteString }
        guard let error, (error as NSError).code != NSURLErrorCancelled else { return }
        if !fallbacks.isEmpty {   // the next address for the same page
            route += 1
            loading = true
            webView.load(URLRequest(url: fallbacks.removeFirst(), timeoutInterval: 7))
            return
        }
        problem = "That page did not open: " + error.localizedDescription
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { sync(webView) }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { sync(webView) }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { sync(webView) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { sync(webView, error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { sync(webView, error) }
}

struct DeskWebView: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct DeskBrowser: View {
    let id: String
    private var web: DeskWeb { DeskWeb.of(id) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Button { web.view.goBack() } label: { Image(systemName: "chevron.left").frame(width: PLMetric.touch, height: PLMetric.touch) }
                    .accessibilityLabel("Back")
                Button { web.view.goForward() } label: { Image(systemName: "chevron.right").frame(width: PLMetric.touch, height: PLMetric.touch) }
                    .accessibilityLabel("Forward")
                Button { web.view.reload() } label: { Image(systemName: "arrow.clockwise").frame(width: PLMetric.touch, height: PLMetric.touch) }
                    .accessibilityLabel("Load the page again")
                Text(web.address.isEmpty ? "Type an address or a search on your phone, then Go" : web.address)
                    .font(.pl(size: 13)).lineLimit(1).foregroundStyle(.secondary)
                    .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .background(.quaternary, in: Capsule())
                if web.loading { ProgressView().controlSize(.small).padding(.horizontal, 6) }
                Button { DesktopState.shared.newBrowser() } label: { Image(systemName: "plus").frame(width: PLMetric.touch, height: PLMetric.touch) }
                    .accessibilityLabel("New Browser window")
            }
            .padding(.horizontal, 8).frame(height: PLMetric.touch)
            if let problem = web.problem {
                Text(problem).font(.pl(size: 13)).padding(8).frame(maxWidth: .infinity, alignment: .leading)
            }
            DeskWebView(web: web.view)
        }
        .task { if web.view.url == nil { web.go("https://www.bing.com") } }
    }
}

/// The R1's Linux desktop, served by the R1 itself over the private network. Its address comes from the config (or was typed
/// once on the phone); it is never in this code.
struct DeskR1: View {
    /// The addresses to try: the private network's first, then the home network's.
    private var routes: [URL] {
        var list = [DesktopState.shared.r1Address]
        if let home = AppModel.shared.config?.desktop?.r1Home { list.append(home) }
        // The password rides after the #, which the page reads and the network request never carries.
        let pass = Self.password.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let tail = "vnc.html?autoconnect=1&resize=scale" + (pass.isEmpty ? "" : "#password=" + pass)
        return list.filter { !$0.isEmpty }.compactMap { URL(string: ($0.hasSuffix("/") ? $0 : $0 + "/") + tail) }
    }

    static let passwordAccount = "desktop.r1.password"

    /// The Linux screen's password: the one kept on this phone (Keychain), else the config's, else none and the page asks.
    static var password: String {
        if let data = KeyStore.load(account: passwordAccount), let text = String(data: data, encoding: .utf8), !text.isEmpty { return text }
        return AppModel.shared.config?.desktop?.r1Password ?? ""
    }

    var body: some View {
        let routes = routes
        let web = DeskWeb.r1
        if !routes.isEmpty {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Button { web.connect(routes) } label: { Label("Connect again", systemImage: "arrow.clockwise").frame(minHeight: 32) }
                    if let problem = web.problem {
                        Text(problem + " Check the R1 is on. Away from home, this phone's private network must be on.").font(.pl(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                    } else if web.loading {
                        Text(web.route > 1 ? "No answer on the private network. Trying the home network…" : "Connecting to the R1…").font(.pl(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        Text("Type on your phone: words, Enter and the delete key go to Linux while this window is in front.").font(.pl(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).frame(height: 36)
                DeskWebView(web: web.view)
            }
            .task { if web.view.url == nil, !web.loading { web.connect(routes) } }
        } else {
            Text("The R1's address is not set. Load the config that names it (Settings on your phone, Load config), or open PL Desktop on your phone, type the address and tap Set R1.")
                .font(.pl(size: 15)).multilineTextAlignment(.center).padding(24)
        }
    }
}

/// The files PL DEV keeps on the phone (the same folder the iPhone Files app shows under PL DEV). A file opens in the viewer window.
struct DeskFiles: View {
    nonisolated static var root: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    @State private var dir = DeskFiles.root
    @State private var items: [URL] = []
    @State private var renaming: URL?
    @State private var name = ""
    @State private var confirm: URL?
    @State private var problem: String?

    /// Where a deleted file waits. Deleting it there is for good.
    nonisolated static var bin: URL { root.appendingPathComponent("Deleted files", isDirectory: true) }
    private var inBin: Bool { dir.standardizedFileURL.path.hasPrefix(Self.bin.standardizedFileURL.path) }

    private var atRoot: Bool { dir.standardizedFileURL.path == Self.root.standardizedFileURL.path }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if !atRoot {
                    Button { dir = dir.deletingLastPathComponent(); load() } label: { Label("Back", systemImage: "chevron.left").frame(minHeight: 40) }
                }
                Text(atRoot ? "On this phone" : dir.lastPathComponent).font(Font.pl(.headline)).lineLimit(1)
                Spacer()
                if !inBin {
                    Button { newFolder() } label: { Label("New folder", systemImage: "folder.badge.plus").frame(minHeight: 40) }
                }
                Button { load() } label: { Image(systemName: "arrow.clockwise").frame(width: 40, height: 40) }
                    .accessibilityLabel("Read the folder again")
            }
            .padding(.horizontal, 12)
            if let problem {
                Text(problem).font(Font.pl(.footnote)).foregroundStyle(.red).padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let url = confirm {
                HStack {
                    Text("Delete \(url.lastPathComponent) for good? This cannot be undone.").font(Font.pl(.footnote))
                    Spacer()
                    Button("Keep it") { confirm = nil }.buttonStyle(.bordered)
                    Button("Delete for good", role: .destructive) { remove(url, forGood: true) }.buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
            }
            if items.isEmpty {
                Text("Nothing here yet. On your phone, open PL Desktop and tap Add files, then click the arrow above.")
                    .font(.pl(size: 15)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(items, id: \.self) { url in
                    if renaming == url {
                        HStack {
                            TextField("Name", text: $name).textFieldStyle(.roundedBorder).autocorrectionDisabled().onSubmit { rename(url) }
                            Button("Save") { rename(url) }.buttonStyle(.borderedProminent)
                            Button("Cancel") { renaming = nil }.buttonStyle(.bordered)
                        }
                    } else {
                    HStack {
                        Button { open(url) } label: {
                            HStack {
                                Image(systemName: isFolder(url) ? "folder" : "doc").foregroundStyle(PLTone.accent).frame(width: 26)
                                Text(url.lastPathComponent).lineLimit(1)
                                Spacer()
                                Text(isFolder(url) ? "Folder" : size(url)).font(Font.pl(.footnote)).foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in DesktopState.shared.pressedFile = url })
                        }
                        .buttonStyle(.borderless)
                        if isPicture(url) {
                            Button("Set as background") { DesktopState.shared.setWallpaper(Self.relative(url)) }
                                .buttonStyle(.bordered)
                        }
                        if url.standardizedFileURL.path != Self.bin.standardizedFileURL.path {
                            if !inBin {
                                Button { name = url.lastPathComponent; renaming = url } label: { Image(systemName: "pencil").frame(width: PLMetric.touch, height: PLMetric.touch) }
                                    .buttonStyle(.borderless).accessibilityLabel("Rename \(url.lastPathComponent)")
                            }
                            Button { if inBin { confirm = url } else { remove(url, forGood: false) } } label: { Image(systemName: "trash").frame(width: PLMetric.touch, height: PLMetric.touch) }
                                .buttonStyle(.borderless).accessibilityLabel((inBin ? "Delete for good " : "Delete ") + url.lastPathComponent)
                        }
                    }
                    }
                }
            }
        }
        .task { load() }
    }

    private func isFolder(_ url: URL) -> Bool { (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    private func isPicture(_ url: URL) -> Bool { ["png", "jpg", "jpeg", "heic", "webp"].contains(url.pathExtension.lowercased()) }

    /// The file's place under the PL DEV folder, so the choice still holds after the app's folder moves on a reinstall.
    static func relative(_ url: URL) -> String {
        let root = Self.root.standardizedFileURL.path, full = url.standardizedFileURL.path
        return full.hasPrefix(root) ? String(full.dropFirst(root.count).drop { $0 == "/" }) : url.lastPathComponent
    }

    private func size(_ url: URL) -> String {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func load() {
        let found = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles])) ?? []
        items = found.sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// A name is one path part: no slashes, not empty, not a dot name.
    static func clean(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || text.hasPrefix(".") || text.contains("/") || text.contains(":") ? nil : text
    }

    /// A free name in a folder: the name itself, or the name with 2, 3 and so on before its ending.
    static func free(_ wanted: String, in folder: URL) -> URL {
        var url = folder.appendingPathComponent(wanted), n = 2
        let base = (wanted as NSString).deletingPathExtension, ext = (wanted as NSString).pathExtension
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"); n += 1
        }
        return url
    }

    private func attempt(_ what: String, _ work: () throws -> Void) {
        do { try work(); problem = nil } catch { problem = "Could not \(what): \(error.localizedDescription)" }
        load()
    }

    private func newFolder() {
        let url = Self.free("New folder", in: dir)
        attempt("make the folder") { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false) }
        if problem == nil { name = url.lastPathComponent; renaming = url }
    }

    private func rename(_ url: URL) {
        renaming = nil
        guard let wanted = Self.clean(name) else { problem = "That name will not work. No slashes, colons or a leading dot."; return }
        if wanted == url.lastPathComponent { return }
        let to = dir.appendingPathComponent(wanted)
        if FileManager.default.fileExists(atPath: to.path) { problem = "\(wanted) is already here."; return }
        attempt("rename it") { try FileManager.default.moveItem(at: url, to: to) }
    }

    /// Delete moves a file to Deleted files, where it can still be opened; deleting it there, after a yes, is for good.
    private func remove(_ url: URL, forGood: Bool) {
        confirm = nil
        attempt("delete it") {
            if forGood { try FileManager.default.removeItem(at: url); return }
            try FileManager.default.createDirectory(at: Self.bin, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: Self.free(url.lastPathComponent, in: Self.bin))
        }
    }

    private func open(_ url: URL) {
        if isFolder(url) { dir = url; load(); return }
        DesktopState.shared.viewing = url
        DeskWeb.viewer.view.loadFileURL(url, allowingReadAccessTo: Self.root)
        DesktopState.shared.show("view")
    }
}

/// On the phone: the words for the desktop, the keys the display has no keyboard for, and the way files get in.
/// `compact` is the short form inside the small preview pad.
struct DesktopTypeRow: View {
    var compact = false
    private var state: DesktopState { DesktopState.shared }
    @State private var text = ""
    @State private var picking = false
    @State private var said: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Type here for the desktop", text: $text)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: text) { _, t in if state.launcher { state.typed = t } }
                .onSubmit { send() }
            if compact {
                HStack(spacing: 0) {
                    key("arrow.right.circle", "Go: open the address, or the first app found") { state.go(text); text = "" }
                    key("text.cursor", "Type the words into what you clicked") { send() }
                    key("return", "Enter") { state.enterKey() }
                    key("delete.left", "Delete one character") { state.deleteKey() }
                    key("escape", "Escape") { state.escape() }
                }
            } else {
                HStack(spacing: 8) {
                    Button("Go") { state.go(text); text = "" }.frame(minHeight: PLMetric.touch)
                    Button("Type") { send() }.frame(minHeight: PLMetric.touch)
                    Button("Enter") { state.enterKey() }.frame(minHeight: PLMetric.touch)
                    Button { state.deleteKey() } label: { Image(systemName: "delete.left").frame(minHeight: 28) }.frame(minHeight: PLMetric.touch)
                        .accessibilityLabel("Delete one character")
                    Button("Esc") { state.escape() }.frame(minHeight: PLMetric.touch)
                }
                .buttonStyle(.bordered)
                HStack(spacing: 8) {
                    Button("Right click") { state.context() }.frame(minHeight: PLMetric.touch)
                    Button { picking = true } label: { Label("Add files", systemImage: "plus").frame(minHeight: 28) }.frame(minHeight: PLMetric.touch)
                    if (AppModel.shared.config?.desktop?.r1 ?? "").isEmpty {
                        Button("Set R1") { setR1() }.frame(minHeight: PLMetric.touch)
                    }
                }
                .buttonStyle(.bordered)
                Text(said ?? "Go opens an address or a search in Browser. Type puts the words where you last clicked: a page, the Linux desktop, a text box, or the app list.")
                    .font(Font.pl(.caption)).foregroundStyle(.secondary)
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            var count = 0
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                let target = DeskFiles.root.appendingPathComponent(url.lastPathComponent)
                // never writes over a file that is already there
                if !FileManager.default.fileExists(atPath: target.path), (try? FileManager.default.copyItem(at: url, to: target)) != nil { count += 1 }
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            said = "\(count) of \(urls.count) added to Files. A file with a name already there is left alone."
        }
    }

    private func key(_ symbol: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).frame(width: 44, height: 44) }.accessibilityLabel(label)
    }

    private func send() {
        if state.launcher { state.enterKey(); text = ""; return }
        said = state.typeText(text)
        if said == nil { text = "" }
    }

    private func setR1() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: t), url.scheme == "http" || url.scheme == "https", url.host != nil else {
            said = "That is not an address. It starts with http:// and ends with :6080."
            return
        }
        UserDefaults.standard.set(t, forKey: "desktop.r1web")
        state.r1Typed = t
        text = ""
        said = "R1 address kept on this phone. Open R1 Linux or PL Prog on the desktop."
    }
}
