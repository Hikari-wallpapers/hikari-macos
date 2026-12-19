import AppKit
import WebKit

/// Renders interactive HTML5 / CSS / Three.js web wallpapers inside a sandboxed WKWebView.
/// Blocks popups / `window.open`, optionally restricts remote network access for local scenes,
/// and exposes `window.hikariUpdateState({audio, mouse, theme})` to interactive scenes.
@MainActor
final class WebWallpaperView: NSView, WKUIDelegate, WKNavigationDelegate {
    private let webView: WKWebView
    private(set) var loadedTarget: String = ""
    var allowExternalNetwork: Bool = true

    override init(frame frameRect: NSRect) {
        let config = WKWebViewConfiguration()
        config.suppressesIncrementalRendering = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let prefs = WKWebpagePreferences()
        prefs.allowsContentJavaScript = true
        config.defaultWebpagePreferences = prefs

        self.webView = WKWebView(frame: NSRect(origin: .zero, size: frameRect.size), configuration: config)
        super.init(frame: frameRect)
        wantsLayer = true
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.autoresizingMask = [.width, .height]
        webView.setValue(false, forKey: "drawsBackground")
        addSubview(webView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func load(url: URL) {
        let key = url.absoluteString
        guard loadedTarget != key else { return }
        loadedTarget = key
        if url.isFileURL {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.load(URLRequest(url: url))
        }
    }

    func setPaused(_ paused: Bool) {
        let js = paused
            ? "try{document.querySelectorAll('video,audio').forEach(e=>e.pause());if(window.hikariSetPaused)window.hikariSetPaused(true);document.documentElement.style.animationPlayState='paused';}catch(e){}"
            : "try{document.querySelectorAll('video').forEach(e=>e.play().catch(()=>{}));if(window.hikariSetPaused)window.hikariSetPaused(false);document.documentElement.style.animationPlayState='running';}catch(e){}"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func injectState(audioEnergy: Float, mouseX: Double, mouseY: Double, isDark: Bool) {
        let js = String(
            format: "try{if(window.hikariUpdateState)window.hikariUpdateState({audio:%.3f,mouse:{x:%.3f,y:%.3f},theme:'%@'});}catch(e){}",
            audioEnergy, mouseX, mouseY, isDark ? "dark" : "light"
        )
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // Block popups / window.open inside desktop wallpapers
        return nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        if url.isFileURL || allowExternalNetwork || url.scheme == "about" {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    func teardown() {
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
    }
}
