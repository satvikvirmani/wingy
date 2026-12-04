import AppKit
import AVFoundation
import WebKit

/// A borderless, transparent, always-on-top panel that never steals focus.
final class WingyPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The window Wingy lives in, plus the JS bridge into `web/widget.html`.
final class Stage: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    /// Extra window height above Wingy, as a fraction of Wingy's height, for the lyric bubble.
    /// Keep in sync with the 1.42 in web/widget.html.
    static let headroom: CGFloat = 0.42

    let panel: WingyPanel
    let web: WKWebView
    private var ready = false
    private var pending: [String] = []
    private let voice = AVSpeechSynthesizer()
    private lazy var squeakyVoice: AVSpeechSynthesisVoice? = {
        let all = AVSpeechSynthesisVoice.speechVoices()
        for name in ["Junior", "Bubbles", "Samantha"] { if let v = all.first(where: { $0.name == name }) { return v } }
        return AVSpeechSynthesisVoice(language: "en-US")
    }()

    init(size: CGSize) {
        panel = WingyPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false

        let config = WKWebViewConfiguration()
        config.suppressesIncrementalRendering = true
        config.mediaTypesRequiringUserActionForPlayback = []   // sound effects can play without a click
        web = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: config)
        super.init()

        config.userContentController.add(self, name: "ready")
        config.userContentController.add(self, name: "say")
        web.setValue(false, forKey: "drawsBackground")
        web.underPageBackgroundColor = .clear
        web.navigationDelegate = self
        web.autoresizingMask = [.width, .height]
        panel.contentView = web

        let dir = Stage.webDirectory()
        web.loadFileURL(dir.appendingPathComponent("widget.html"), allowingReadAccessTo: dir)
    }

    /// Run JS once the page has created `window.W`; calls made earlier are queued.
    func js(_ source: String) {
        if ready { web.evaluateJavaScript(source, completionHandler: nil) } else { pending.append(source) }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "say", let text = message.body as? String {
            speak(text)
            return
        }
        guard message.name == "ready" else { return }
        ready = true
        pending.forEach { web.evaluateJavaScript($0, completionHandler: nil) }
        pending.removeAll()
    }

    /// Wingy's voice: a high-pitched, quick little squeak.
    private func speak(_ text: String) {
        guard text.count <= 40 else { return }
        if voice.isSpeaking { voice.stopSpeaking(at: .immediate) }
        let u = AVSpeechUtterance(string: text)
        u.voice = squeakyVoice
        u.pitchMultiplier = 1.9
        u.rate = 0.56
        u.volume = 0.55
        voice.speak(u)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ready = false
        webView.reload()
    }

    /// `Wingy.app/Contents/Resources/web`, or `<repo>/web` when run with `swift run`.
    static func webDirectory() -> URL {
        let fm = FileManager.default
        if let res = Bundle.main.resourceURL?.appendingPathComponent("web"),
           fm.fileExists(atPath: res.appendingPathComponent("widget.html").path) { return res }
        var dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("web")
            if fm.fileExists(atPath: candidate.appendingPathComponent("widget.html").path) { return candidate }
            dir.deleteLastPathComponent()
        }
        return URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("web")
    }

    static func designBoard() -> URL? {
        let fm = FileManager.default
        if let res = Bundle.main.resourceURL?.appendingPathComponent("design/wingy-board.html"), fm.fileExists(atPath: res.path) { return res }
        let local = webDirectory().deletingLastPathComponent().appendingPathComponent("design/wingy-board.html")
        return fm.fileExists(atPath: local.path) ? local : nil
    }
}
