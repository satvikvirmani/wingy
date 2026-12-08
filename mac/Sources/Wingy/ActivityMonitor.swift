import AppKit
import QuartzCore

/// Polls what's on screen every 2s (and right away on app switches) and reports a debounced `Snapshot`.
///
/// Signals used: the frontmost app, the active browser tab (AppleScript, needs Automation permission once per
/// browser), whether Spotify / Music is playing (AppleScript, only asked if the app is already running so we never
/// launch it), and seconds since the last keyboard / mouse input.
final class ActivityMonitor {
    var onChange: ((Snapshot) -> Void)?
    /// Apple Music's current track (nil when it isn't playing). Fires on every poll so the singer can resync.
    var onNowPlaying: ((NowPlaying?) -> Void)?
    private(set) var current = Snapshot(activity: .idle, music: false, detail: "")
    var drowsyAfter: TimeInterval = 30
    var napAfter: TimeInterval = 75

    private let queue = DispatchQueue(label: "app.wingy.monitor", qos: .utility)
    private var timer: Timer?
    private var scripts: [String: NSAppleScript] = [:]   // touched only on `queue`
    private var categories: [String: String] = [:]       // touched only on main
    private var candidate: Snapshot?
    private var candidateHits = 0
    private var inFlight = false
    private var pollAgain = false

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
        // React right away instead of waiting for the next poll: app switches, and Apple Music play/pause/track changes.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in self?.poll() }
        DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main) { [weak self] _ in self?.poll() }
        poll()
    }

    private func poll() {
        if inFlight { pollAgain = true; return }
        guard let front = NSWorkspace.shared.frontmostApplication else { return }
        let bid = front.bundleIdentifier ?? ""
        let name = front.localizedName ?? ""
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let anyInput = CGEventType(rawValue: UInt32.max)!
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        let category = categoryFor(bid: bid, url: front.bundleURL)
        let ownBID = Bundle.main.bundleIdentifier

        inFlight = true
        queue.async { [weak self] in
            guard let self else { return }
            let (snap, track) = self.evaluate(bid: bid, name: name, running: running, idle: idle, category: category, ownBID: ownBID)
            DispatchQueue.main.async {
                self.inFlight = false
                self.onNowPlaying?(track)
                self.consider(snap, idle: idle)
                if self.pollAgain { self.pollAgain = false; self.poll() }
            }
        }
    }

    // MARK: - classification (runs on `queue`)

    private func evaluate(bid: String, name: String, running: Set<String>, idle: TimeInterval, category: String?, ownBID: String?) -> (Snapshot, NowPlaying?) {
        var music = false
        var musicSource = ""
        var track: NowPlaying?
        if running.contains("com.apple.Music"), let t = appleMusicTrack() {
            music = true
            track = t
            musicSource = t.title.isEmpty ? "Music" : "\(t.title) — \(t.artist)"
        }
        if !music, running.contains("com.spotify.client"), playerState("com.spotify.client") == "playing" { music = true; musicSource = "Spotify" }

        var act: Activity = .idle
        var detail = name
        var genre: String?
        if bid == ownBID || bid == "com.apple.finder" || bid == "com.apple.loginwindow" {
            act = .idle
        } else if let a = Classifier.app(bid) {
            act = a
        } else if Classifier.browsers.contains(bid) {
            act = .browsing
            if let tab = activeTab(bid) {
                if let host = URL(string: tab.url)?.host { detail = "\(name) · \(host.replacingOccurrences(of: "www.", with: ""))" }
                if let a = Classifier.web(url: tab.url, title: tab.title) { act = a }
                if act == .music { music = true }
                if act == .watching, let g = Genre.guess(title: tab.title) { genre = g; detail += " · \(g)" }
            }
        } else if let category, let a = Classifier.category(category) {
            act = a
        }

        if act == .idle && music { act = .music }
        if act != .watching && act != .meeting {
            if idle > napAfter { act = music ? .music : .sleeping }
            else if idle > drowsyAfter { act = music ? .music : .drowsy }
        }
        if act != .watching { genre = nil }
        if music && !musicSource.isEmpty { detail += " · ♪ \(musicSource)" }
        return (Snapshot(activity: act, music: music, detail: detail, genre: genre), track)
    }

    /// Title, artist, album, length and playback position of the playing Apple Music track, or nil if not playing.
    private func appleMusicTrack() -> NowPlaying? {
        let src = """
        with timeout of 2 seconds
          tell application id "com.apple.Music"
            if player state is not playing then return "paused"
            set pos to player position as string
            try
              set t to current track
              return "playing" & tab & (name of t) & tab & (artist of t) & tab & (album of t) & tab & ((duration of t) as string) & tab & pos
            on error
              return "playing" & tab & "" & tab & "" & tab & "" & tab & "0" & tab & pos
            end try
          end tell
        end timeout
        """
        guard let out = run(key: "music:track", source: src) else { return nil }
        let f = out.components(separatedBy: "\t")
        guard f.first == "playing", f.count >= 6 else { return nil }
        func num(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        return NowPlaying(title: f[1], artist: f[2], album: f[3], duration: num(f[4]), position: num(f[5]), sampledAt: CACurrentMediaTime())
    }

    private func playerState(_ bid: String) -> String? {
        run(key: "player:\(bid)", source: """
        with timeout of 2 seconds
          tell application id "\(bid)" to return (player state as string)
        end timeout
        """)
    }

    private func activeTab(_ bid: String) -> (url: String, title: String)? {
        let body: String
        if Classifier.safariFamily.contains(bid) {
            body = "set t to current tab of front window\n    return (URL of t) & linefeed & (name of t)"
        } else if Classifier.chromiumFamily.contains(bid) {
            body = "set t to active tab of front window\n    return (URL of t) & linefeed & (title of t)"
        } else {
            return nil
        }
        let src = """
        with timeout of 2 seconds
          tell application id "\(bid)"
            if (count of windows) is 0 then return ""
            \(body)
          end tell
        end timeout
        """
        guard let out = run(key: "tab:\(bid)", source: src), !out.isEmpty else { return nil }
        let parts = out.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        return (parts.first ?? "", parts.count > 1 ? parts[1] : "")
    }

    private func run(key: String, source: String) -> String? {
        let script: NSAppleScript
        if let s = scripts[key] {
            script = s
        } else {
            guard let s = NSAppleScript(source: source) else { return nil }
            scripts[key] = s
            script = s
        }
        var err: NSDictionary?
        let result = script.executeAndReturnError(&err)
        if let err {
            let code = err[NSAppleScript.errorNumber] as? Int ?? 0
            if code == -1743 { NSLog("Wingy: Automation permission denied for %@ — enable it in System Settings › Privacy & Security › Automation", key) }
            return nil
        }
        return result.stringValue
    }

    // MARK: - main thread helpers

    private func categoryFor(bid: String, url: URL?) -> String? {
        if let c = categories[bid] { return c.isEmpty ? nil : c }
        var c = ""
        if let url, let b = Bundle(url: url), let cat = b.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String { c = cat }
        categories[bid] = c
        return c.isEmpty ? nil : c
    }

    /// Debounce: a new activity must be seen on two polls in a row (~4s) so quick ⌘-Tabs don't make Wingy flicker.
    /// Waking from a nap is instant.
    private func consider(_ snap: Snapshot, idle: TimeInterval) {
        let changed = snap.activity != current.activity || snap.music != current.music
        if !changed {
            candidate = nil
            if snap.detail != current.detail || snap.genre != current.genre { current = snap; onChange?(snap) }
            return
        }
        // Music is a big moment: switch immediately so the headphones go on with no lag. Waking from a nap is instant too.
        let instant = ((current.activity == .sleeping || current.activity == .drowsy) && idle < 2) || snap.activity == .music || (snap.music && !current.music)
        if candidate?.activity == snap.activity && candidate?.music == snap.music { candidateHits += 1 } else { candidate = snap; candidateHits = 1 }
        if instant || candidateHits >= 2 {
            current = snap
            candidate = nil
            onChange?(snap)
        }
    }
}
