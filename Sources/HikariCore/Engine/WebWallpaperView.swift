import AppKit
import WebKit

/// Renders interactive HTML5 / CSS / Three.js web wallpapers inside an isolated WKWebView.
@MainActor
final class WebWallpaperView: NSView {
    private let webView: WKWebView
    private(set) var loadedTarget: String = ""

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

    func teardown() {
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
    }
}
