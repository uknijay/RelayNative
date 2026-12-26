import SwiftUI
import WebKit

@MainActor
final class PlayerBrowser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    static let entry = URL(string: "https://www.xbox.com/remoteplay")!
    @Published var host = "www.xbox.com"
    @Published var failure: String?
    let view: WKWebView
    override init() {
        let config = WKWebViewConfiguration()
        config.preferences.isElementFullscreenEnabled = true
        config.mediaTypesRequiringUserActionForPlayback = []
        view = WKWebView(frame: .zero, configuration: config)
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
    }
    func start() {
        failure = nil
        view.load(URLRequest(url: Self.entry))
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        host = webView.url?.host ?? ""
        failure = nil
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { failure = "The Xbox page could not load. Check your connection or retry." }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        failure = "The web player closed unexpectedly. Reopen Xbox to reconnect."
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil, action.request.url?.scheme == "https" { webView.load(action.request) }
        return nil
    }
}

struct BrowserSurface: NSViewRepresentable {
    let browser: PlayerBrowser
    func makeNSView(context: Context) -> WKWebView {
        browser.start()
        return browser.view
    }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

struct RemotePlay: View {
    @StateObject private var browser = PlayerBrowser()
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { browser.view.goBack() } label: { Image(systemName:"chevron.left") }.help("Back")
                Button { browser.start() } label: { Image(systemName:"arrow.clockwise") }.help("Reopen Xbox Remote Play")
                Text(browser.host).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Text("Xbox web player").font(.headline)
                Link("Open in browser",destination: PlayerBrowser.entry)
            }.padding(12)
            if let failure = browser.failure { Text(failure).padding() }
            BrowserSurface(browser:browser)
        }.frame(minWidth:800,minHeight:550)
    }
}
