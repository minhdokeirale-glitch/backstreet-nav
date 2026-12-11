import SwiftUI
import WebKit

/// The app's screen: the Backstreet web app in a WKWebView (Apple's built-in browser engine),
/// connected to native GPS and voice through a message "bridge" named `backstreet`.
struct WebView: UIViewRepresentable {
    /// The live site. Loading it (instead of a copy) means every update reaches the app
    /// without rebuilding it in Xcode. A bundled copy is used if the phone is offline.
    static let siteURL = URL(string: "https://minhdokeirale-glitch.github.io/backstreet-nav/")!

    func makeCoordinator() -> WebCoordinator { WebCoordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // keeps saved street data and settings between launches
        let scripts = config.userContentController
        scripts.add(WeakMessageHandler(context.coordinator), name: "backstreet")
        // Replace the browser's location API with native GPS (no repeated web permission pop-ups).
        scripts.addUserScript(WKUserScript(source: WebCoordinator.geoShim, injectionTime: .atDocumentStart, forMainFrameOnly: true))

        let web = WKWebView(frame: .zero, configuration: config)
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        web.isOpaque = false
        web.backgroundColor = .systemBackground
        web.uiDelegate = context.coordinator
        web.navigationDelegate = context.coordinator
        context.coordinator.web = web
        LocationService.shared.web = web
        web.load(URLRequest(url: Self.siteURL))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

@MainActor
final class WebCoordinator: NSObject {
    weak var web: WKWebView?
    private var triedOfflineCopy = false

    /// Runs inside the page before its own code. Swaps `navigator.geolocation` for a version
    /// that asks the native app, which answers by calling `__bsGeo.ok(...)` / `__bsGeo.fail(...)`.
    static let geoShim = """
    (() => {
      const H = window.webkit.messageHandlers.backstreet;
      const cbs = {}; let n = 0;
      const pos = (lat, lon, acc) => ({ coords: { latitude: lat, longitude: lon, accuracy: acc, altitude: null,
        altitudeAccuracy: null, heading: null, speed: null }, timestamp: Date.now() });
      window.__bsGeo = {
        ok(id, lat, lon, acc) { const c = cbs[id]; if (!c) return; if (c.once) delete cbs[id]; c.s(pos(lat, lon, acc)); },
        fail(id, code, msg) { const c = cbs[id]; if (!c) return; if (c.once) delete cbs[id]; if (c.e) c.e({ code, message: msg }); }
      };
      const geo = {
        getCurrentPosition(s, e) { const id = ++n; cbs[id] = { s, e, once: true }; H.postMessage({ type: 'geoOnce', id }); },
        watchPosition(s, e) { const id = ++n; cbs[id] = { s, e }; H.postMessage({ type: 'geoWatch', id }); return id; },
        clearWatch(id) { delete cbs[id]; H.postMessage({ type: 'geoClear', id }); }
      };
      Object.defineProperty(navigator, 'geolocation', { value: geo, configurable: true });
    })();
    """

    /// Fallback when the live site can't load (no internet): the copy bundled in the app.
    func loadOfflineCopy(_ web: WKWebView) {
        guard !triedOfflineCopy else { return }
        let index = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web")
            ?? Bundle.main.url(forResource: "index", withExtension: "html")
        guard let index else { return }
        triedOfflineCopy = true
        web.loadFileURL(index, allowingReadAccessTo: index.deletingLastPathComponent())
    }
}

// Messages from the web app (GPS requests, start/stop navigation, voice on/off).
extension WebCoordinator: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        LocationService.shared.handle(type: type, body: body)
    }
}

extension WebCoordinator: WKUIDelegate {
    /// Links that open a new window (the "Google Maps" button) go to the Google Maps app or Safari.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { UIApplication.shared.open(url, options: [:], completionHandler: nil) }
        return nil
    }
}

extension WebCoordinator: WKNavigationDelegate {
    /// Only the app itself loads inside the app; any other link opens outside it.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .allow }
        let isApp = url.isFileURL || url.scheme == "about" || url.host == WebView.siteURL.host
        if isApp || navigationAction.targetFrame?.isMainFrame == false { return .allow }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
        return .cancel
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { loadOfflineCopy(webView) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { loadOfflineCopy(webView) }
    }
}

/// Holds the coordinator weakly so the web view and coordinator don't keep each other alive forever.
@MainActor
final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}
