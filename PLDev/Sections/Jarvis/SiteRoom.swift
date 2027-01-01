import SwiftUI
import UIKit
import WebKit

/// Site: the PC's site editor in his hand (his ask 12-31). The same page and the same draft as the PC window, laid out for a phone by the page itself.
/// The call line wakes the editor, then its own door on the private network takes the call key and answers with a cookie that lives only as long as this view.
@MainActor @Observable final class SiteEditorWeb: NSObject, WKNavigationDelegate, WKUIDelegate {
    enum Stage: Equatable { case opening, open, failed(String) }
    private(set) var stage: Stage = .opening
    let view: WKWebView
    private var home: URL?
    private var left: Date?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()   // nothing of the editor stays on the phone: the draft is on the PC
        config.allowsInlineMediaPlayback = true
        view = WKWebView(frame: .zero, configuration: config)
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
        view.scrollView.bounces = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
    }

    func open(model: AppModel) async {
        stage = .opening
        guard let http = model.http, let key = model.config?.key("call"), !key.isEmpty, let base = model.config?.origins["call"]?.base,
              var door = URLComponents(string: base) else {
            stage = .failed("The site editor needs the call address and key in your config."); return
        }
        door.port = 8443; door.path = "/__editor/in"; door.query = nil
        guard let url = door.url else { stage = .failed("The call address in your config could not be read."); return }
        do {
            let code = try await http.status(RequestPlan(origin: "call", method: "POST", path: "editor", headers: ["X-Call-Key": key]), timeout: 30)
            guard code == 200 else {
                stage = .failed(code == 401 ? "The PC refused the call key. Check it under Settings, Keys."
                                : code == 404 ? "The PC's call line is older than this room. Restart the PC once, then try again."
                                : "The PC could not start the site editor (\(code)). Try again in a minute.")
                return
            }
        } catch is CancellationError { return
        } catch { stage = .failed("The PC did not answer: is it awake and on Tailscale? Your draft is safe on the PC."); return }
        home = url
        var ask = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        ask.setValue(key, forHTTPHeaderField: "X-Call-Key")
        view.load(ask)
    }

    /// The PC's editor sleeps after half an hour with nobody in it, so a long time away opens it again. The draft is kept there.
    func away() { left = .now }
    func back(model: AppModel) async {
        defer { left = nil }
        if let left, Date.now.timeIntervalSince(left) > 20 * 60 { await open(model: model) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { if stage == .opening { stage = .open } }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { lost(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { lost(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { stage = .failed("The page used too much memory and closed. Your draft is safe on the PC.") }
    private func lost(_ error: Error) {
        let e = error as NSError
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        if case .failed = stage { return }   // an answer we refused ourselves already said why
        stage = .failed("The site editor did not open: \(e.localizedDescription)")
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        if url.scheme == "about" || url.scheme == "blob" { return .allow }
        if url.scheme == "https", url.host == home?.host, url.port == 8443 { return .allow }   // the page he edits comes through the same door
        if navigationAction.navigationType == .linkActivated, url.scheme == "https" { await UIApplication.shared.open(url) }
        return .cancel
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if navigationResponse.isForMainFrame, let r = navigationResponse.response as? HTTPURLResponse, r.statusCode >= 400 {
            stage = .failed(r.statusCode == 401 ? "The site editor refused the call key. Check it under Settings, Keys." : "The site editor answered \(r.statusCode). Try again.")
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, url.scheme == "https" { UIApplication.shared.open(url, options: [:], completionHandler: nil) }   // "View the public page"
        return nil
    }
}

struct SiteRoom: View {
    let model: AppModel
    @State private var web = SiteEditorWeb()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            SiteEditorPage(web: web.view).opacity(web.stage == .open ? 1 : 0).accessibilityHidden(web.stage != .open)
            switch web.stage {
            case .open: EmptyView()
            case .opening:
                VStack(spacing: 12) { ProgressView(); Text("Opening the site editor on your PC.").font(Font.pl(.footnote)).foregroundStyle(.secondary) }
            case .failed(let why):
                VStack(spacing: 16) {
                    Text(why).font(Font.pl(.body)).multilineTextAlignment(.center)
                    SwiftUI.Button { Task { await web.open(model: model) } } label: {
                        Label("Try again", systemImage: "arrow.clockwise").font(Font.pl(.subheadline)).padding(.horizontal, 16).frame(minHeight: PLMetric.touch)
                    }
                    .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Capsule())
                }
                .padding(24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { if web.stage != .open { await web.open(model: model) } }
        .onChange(of: phase) { _, now in
            if now == .background { web.away() } else if now == .active { Task { await web.back(model: model) } }
        }
    }
}

private struct SiteEditorPage: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
