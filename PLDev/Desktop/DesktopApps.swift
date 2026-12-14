import SwiftUI
import UniformTypeIdentifiers
import WebKit

// The desktop's own apps (his ask 12-14: "a file management thing a browser ... the r1 Linux desktop when opening pl prog").
// Browser, Files and its viewer, and the R1 Linux desktop. Each is one web view or one list inside a desktop window.
// The display takes no touches and no keyboard, so words are typed on the phone (`DesktopTypeRow`) and sent here.
// Passwords: none kept by this app. iPhone's own saved passwords only fill a field the phone's keyboard is on, which a
// page on the display never is; not built until that is tried on his phone.

/// One web view and what it is showing. Three exist: the Browser, the R1 desktop, the file viewer.
@MainActor @Observable final class DeskWeb: NSObject, WKNavigationDelegate {
    static let browser = DeskWeb()
    static let r1 = DeskWeb()
    static let viewer = DeskWeb()

    let view: WKWebView
    var address = ""
    var loading = false
    var problem: String?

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

    /// Puts words into the box that was last clicked on the page.
    func insert(_ text: String) {
        guard let data = try? JSONEncoder().encode(text), let quoted = String(data: data, encoding: .utf8) else { return }
        view.evaluateJavaScript("(function(t){var e=document.activeElement;if(!e)return;if(!document.execCommand('insertText',false,t)&&'value' in e){e.value+=t;e.dispatchEvent(new Event('input',{bubbles:true}));}})(\(quoted))", completionHandler: nil)
    }

    /// Sends the form the clicked box belongs to.
    func enter() {
        view.evaluateJavaScript("(function(){var e=document.activeElement;if(e&&e.form){if(e.form.requestSubmit){e.form.requestSubmit();}else{e.form.submit();}}})()", completionHandler: nil)
    }

    /// A click at a point of the page: the mouse events a desktop page listens for, then the link or button there.
    static func tapScript(_ p: CGPoint) -> String {
        "(function(x,y){var e=document.elementFromPoint(x,y);if(!e)return;var o={bubbles:true,cancelable:true,view:window,clientX:x,clientY:y,button:0};['mousedown','mouseup'].forEach(function(n){e.dispatchEvent(new MouseEvent(n,o));});var t=e.closest('a,button,input,textarea,select,label,summary,[role=button],[onclick]')||e;if(t.focus){t.focus();}t.click();})(\(Int(p.x)),\(Int(p.y)))"
    }

    private func sync(_ webView: WKWebView, _ error: Error? = nil) {
        loading = webView.isLoading
        if let url = webView.url, !url.isFileURL { address = url.absoluteString }
        if let error, (error as NSError).code != NSURLErrorCancelled { problem = "That page did not open: " + error.localizedDescription }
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
    private var web: DeskWeb { DeskWeb.browser }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Button { web.view.goBack() } label: { Image(systemName: "chevron.left").frame(width: 40, height: 36) }
                    .accessibilityLabel("Back")
                Button { web.view.goForward() } label: { Image(systemName: "chevron.right").frame(width: 40, height: 36) }
                    .accessibilityLabel("Forward")
                Button { web.view.reload() } label: { Image(systemName: "arrow.clockwise").frame(width: 40, height: 36) }
                    .accessibilityLabel("Load the page again")
                Text(web.address.isEmpty ? "Type an address or a search on your phone, then Go" : web.address)
                    .font(.system(size: 13)).lineLimit(1).foregroundStyle(.secondary)
                    .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .background(.quaternary, in: Capsule())
                if web.loading { ProgressView().controlSize(.small).padding(.horizontal, 6) }
            }
            .padding(.horizontal, 8).frame(height: 40)
            if let problem = web.problem {
                Text(problem).font(.system(size: 13)).padding(8).frame(maxWidth: .infinity, alignment: .leading)
            }
            DeskWebView(web: web.view)
        }
        .task { if web.view.url == nil { web.go("https://www.bing.com") } }
    }
}

/// The R1's Linux desktop, served by the R1 itself over the private network. Its address is typed once on the phone and kept
/// on the phone (the config only takes https addresses and the R1 serves plain http); it is never in this code.
struct DeskR1: View {
    var body: some View {
        let base = DesktopState.shared.r1Address
        if !base.isEmpty, let url = URL(string: (base.hasSuffix("/") ? base : base + "/") + "vnc.html?autoconnect=1&resize=scale") {
            DeskWebView(web: DeskWeb.r1.view)
                .task { if DeskWeb.r1.view.url == nil { DeskWeb.r1.view.load(URLRequest(url: url)) } }
        } else {
            Text("The R1's address is not set. On your phone, open PL Desktop, type it (http://, the R1's address, :6080) and tap Set R1.")
                .font(.system(size: 15)).multilineTextAlignment(.center).padding(24)
        }
    }
}

/// The files PL DEV keeps on the phone (the same folder the iPhone Files app shows under PL DEV). A file opens in the viewer window.
struct DeskFiles: View {
    nonisolated static var root: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    @State private var dir = DeskFiles.root
    @State private var items: [URL] = []

    private var atRoot: Bool { dir.standardizedFileURL.path == Self.root.standardizedFileURL.path }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if !atRoot {
                    Button { dir = dir.deletingLastPathComponent(); load() } label: { Label("Back", systemImage: "chevron.left").frame(minHeight: 40) }
                }
                Text(atRoot ? "On this phone" : dir.lastPathComponent).font(.headline).lineLimit(1)
                Spacer()
                Button { load() } label: { Image(systemName: "arrow.clockwise").frame(width: 40, height: 40) }
                    .accessibilityLabel("Read the folder again")
            }
            .padding(.horizontal, 12)
            if items.isEmpty {
                Text("Nothing here yet. On your phone, open PL Desktop and tap Add files, then click the arrow above.")
                    .font(.system(size: 15)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(items, id: \.self) { url in
                    Button { open(url) } label: {
                        HStack {
                            Image(systemName: isFolder(url) ? "folder" : "doc").foregroundStyle(PLTone.accent).frame(width: 26)
                            Text(url.lastPathComponent).lineLimit(1)
                            Spacer()
                            Text(isFolder(url) ? "Folder" : size(url)).font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 36)
                    }
                }
            }
        }
        .task { load() }
    }

    private func isFolder(_ url: URL) -> Bool { (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }

    private func size(_ url: URL) -> String {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func load() {
        let found = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles])) ?? []
        items = found.sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    private func open(_ url: URL) {
        if isFolder(url) { dir = url; load(); return }
        DesktopState.shared.viewing = url
        DeskWeb.viewer.view.loadFileURL(url, allowingReadAccessTo: Self.root)
        DesktopState.shared.show("view")
    }
}

/// On the phone, above the big trackpad: the words for the desktop, and the way files get in.
struct DesktopTypeRow: View {
    private var state: DesktopState { DesktopState.shared }
    @State private var text = ""
    @State private var picking = false
    @State private var added: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Type here for the desktop", text: $text)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: text) { _, t in if state.launcher { state.typed = t } }
                .onSubmit { go() }
            HStack(spacing: 8) {
                Button("Go") { go() }.frame(minHeight: 44)
                Button("Type") { DeskWeb.browser.insert(text); text = "" }.frame(minHeight: 44)
                Button("Enter") { DeskWeb.browser.enter() }.frame(minHeight: 44)
                Button("Set R1") { setR1() }.frame(minHeight: 44)
                Spacer()
                Button { picking = true } label: { Label("Add files", systemImage: "plus").frame(minHeight: 44) }
            }
            .buttonStyle(.bordered)
            Text(added ?? "Go opens it in Browser, or the first app found while All apps is open. Type puts it in the box you clicked on a page.")
                .font(.caption).foregroundStyle(.secondary)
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
            added = "\(count) of \(urls.count) added to Files. A file with a name already there is left alone."
        }
    }

    private func setR1() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: t), url.scheme == "http" || url.scheme == "https", url.host != nil else {
            added = "That is not an address. It starts with http:// and ends with :6080."
            return
        }
        UserDefaults.standard.set(t, forKey: "desktop.r1web")
        state.r1Address = t
        text = ""
        added = "R1 address kept on this phone. Open R1 Linux or PL Prog on the desktop."
    }

    private func go() {
        let t = text
        text = ""
        if state.launcher {
            if let first = state.launcherApps.first { state.typed = ""; state.show(first.id) }
            return
        }
        guard !t.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        state.show("web")
        DeskWeb.browser.go(t)
    }
}
