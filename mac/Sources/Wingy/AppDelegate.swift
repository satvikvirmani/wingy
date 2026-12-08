import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var stage: Stage!
    private var mover: Mover!
    private var monitor: ActivityMonitor!
    private var singer: Singer!
    #if !NO_CHAT
    private var chat: ChatBuddy!
    #endif
    private var statusItem: NSStatusItem!
    private var statusLine = NSMenuItem(title: "Wingy is waking up…", action: nil, keyEquivalent: "")
    private var forced: Activity?
    private var forcedGenre: String?
    private var lastSnapshot = Snapshot(activity: .idle, music: false, detail: "")

    private enum Size: String, CaseIterable {
        case small = "Small", medium = "Medium", large = "Large"
        var points: CGSize {
            switch self {
            case .small: return window(150, 120)
            case .medium: return window(195, 156)
            case .large: return window(255, 204)
            }
        }
        /// Wingy's own size plus headroom above it for the lyric bubble.
        private func window(_ w: CGFloat, _ h: CGFloat) -> CGSize { CGSize(width: w, height: (h * (1 + Stage.headroom)).rounded()) }
    }
    private var soundOn: Bool {
        get { UserDefaults.standard.object(forKey: "sound") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "sound") }
    }

    private var size: Size {
        get { Size(rawValue: UserDefaults.standard.string(forKey: "size") ?? "") ?? .medium }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "size") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        stage = Stage(size: size.points)
        mover = Mover(stage: stage)
        singer = Singer(stage: stage)
        monitor = ActivityMonitor()
        monitor.onChange = { [weak self] snap in self?.lastSnapshot = snap; self?.apply() }
        monitor.onNowPlaying = { [weak self] track in self?.singer.update(track) }
        #if !NO_CHAT
        chat = ChatBuddy(stage: stage)
        chat.speakAloud = soundOn
        chat.onChange = { [weak self] in self?.rebuildMenu() }
        #endif
        mover.onRightClick = { [weak self] event in
            guard let self, let menu = self.statusItem.menu else { return }
            NSMenu.popUpContextMenu(menu, with: event, for: self.stage.web)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = Self.menuBarIcon()
        statusItem.button?.toolTip = "Wingy"
        rebuildMenu()

        stage.js("W.setSound(\(soundOn))")
        stage.panel.orderFrontRegardless()
        mover.start()
        monitor.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.stage.js("W.react('excited', 900); W.say('yoo-hoo!')")
        }
    }

    // MARK: - state

    private func apply() {
        let act = forced ?? lastSnapshot.activity
        let music = forced == nil ? lastSnapshot.music : act == .music
        let genre = forced == nil ? lastSnapshot.genre : forcedGenre
        stage.js("W.setActivity('\(act.rawValue)')")
        stage.js("W.setMusic(\(music))")
        stage.js(genre.map { "W.setGenre('\($0)')" } ?? "W.setGenre(null)")
        mover.activity = act
        singer.active = act == .music
        #if !NO_CHAT
        chat.setActivity(act)
        #endif
        let source = forced == nil ? lastSnapshot.detail : "preview"
        statusLine.title = "\(act.label)\(music && act != .music ? " + 🎧" : "")\(source.isEmpty ? "" : " — \(source)")"
    }

    // MARK: - menu

    private func rebuildMenu() {
        let menu = NSMenu()
        statusLine.isEnabled = false
        statusLine.menu?.removeItem(statusLine)   // an item can only live in one menu
        menu.addItem(statusLine)
        menu.addItem(.separator())

        let follow = ClosureMenuItem("Follow my screen") { [weak self] in self?.force(nil) }
        follow.state = forced == nil ? .on : .off
        menu.addItem(follow)

        let preview = NSMenuItem(title: "Preview animation", action: nil, keyEquivalent: "")
        let previewMenu = NSMenu()
        for act in Activity.allCases {
            let item = ClosureMenuItem(act.label) { [weak self] in self?.force(act) }
            item.state = forced == act ? .on : .off
            previewMenu.addItem(item)
        }
        previewMenu.addItem(.separator())
        for g in Genre.all {
            let item = ClosureMenuItem("Watching: \(Genre.labels[g] ?? g)") { [weak self] in self?.force(.watching, genre: g) }
            item.state = forced == .watching && forcedGenre == g ? .on : .off
            previewMenu.addItem(item)
        }
        preview.submenu = previewMenu
        menu.addItem(preview)

        let react = NSMenuItem(title: "React", action: nil, keyEquivalent: "")
        let reactMenu = NSMenu()
        for (title, mood, ms) in [("Happy", "happy", 1200), ("Love", "love", 1800), ("Surprised", "surprised", 1000),
                                  ("Dizzy", "dizzy", 2600), ("Curious", "curious", 1500), ("Laugh", "laugh", 1500),
                                  ("Idea", "idea", 1600), ("Excited", "excited", 1200),
                                  ("Wink", "wink", 1100), ("Stretch", "stretch", 1300), ("Headbang", "headbang", 2200), ("Twirl", "twirl", 1300),
                                  ("Air guitar", "airguitar", 2600), ("Drums", "drums", 2400), ("Sway", "sway", 3000), ("Belt it", "belt", 1800),
                                  ("Yum", "yum", 1800), ("Wow", "wow", 1500), ("Cheer", "cheer", 1800), ("Scared", "scared", 2400), ("Aww", "aww", 1800)] {
            reactMenu.addItem(ClosureMenuItem(title) { [weak self] in self?.stage.js("W.react('\(mood)', \(ms))") })
        }
        react.submenu = reactMenu
        menu.addItem(react)
        menu.addItem(.separator())

        let roam = ClosureMenuItem("Roam around when idle") { [weak self] in
            guard let self else { return }
            self.mover.roam.toggle()
            self.rebuildMenu()
        }
        roam.state = mover.roam ? .on : .off
        menu.addItem(roam)

        let sound = ClosureMenuItem("Sound effects") { [weak self] in
            guard let self else { return }
            self.soundOn.toggle()
            self.stage.js("W.setSound(\(self.soundOn))")
            #if !NO_CHAT
            self.chat.speakAloud = self.soundOn
            #endif
            if self.soundOn { self.stage.js("W.react('happy', 1100)") }
            self.rebuildMenu()
        }
        sound.state = soundOn ? .on : .off
        sound.toolTip = "Giggles, boings and squeaky words like yippee and yoo-hoo. Quiet during meetings; no words while music plays."
        menu.addItem(sound)

        let energyItem = NSMenuItem(title: "Energy", action: nil, keyEquivalent: "")
        let energyMenu = NSMenu()
        for e in Energy.allCases {
            let item = ClosureMenuItem(e.rawValue) { [weak self] in
                guard let self else { return }
                self.mover.energy = e
                self.rebuildMenu()
            }
            item.state = mover.energy == e ? .on : .off
            energyMenu.addItem(item)
        }
        energyItem.submenu = energyMenu
        menu.addItem(energyItem)

        let sing = ClosureMenuItem("Sing along with Apple Music") { [weak self] in
            guard let self else { return }
            self.singer.enabled.toggle()
            self.rebuildMenu()
        }
        sing.state = singer.enabled ? .on : .off
        sing.toolTip = "Shows the chorus and best lines of the playing song. Looks up lyrics on lrclib.net using the song's title and artist."
        menu.addItem(sing)

        let sizeItem = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        let sizeMenu = NSMenu()
        for s in Size.allCases {
            let item = ClosureMenuItem(s.rawValue) { [weak self] in
                guard let self else { return }
                self.size = s
                self.mover.resize(to: s.points)
                self.rebuildMenu()
            }
            item.state = size == s ? .on : .off
            sizeMenu.addItem(item)
        }
        sizeItem.submenu = sizeMenu
        menu.addItem(sizeItem)

        let login = ClosureMenuItem("Open at login") { [weak self] in
            let service = SMAppService.mainApp
            do {
                if service.status == .enabled { try service.unregister() } else { try service.register() }
            } catch {
                NSLog("Wingy: couldn't change the login item: %@", error.localizedDescription)
            }
            self?.rebuildMenu()
        }
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        menu.addItem(ClosureMenuItem("Call Wingy over", key: "w") { [weak self] in
            self?.mover.summon()
            self?.stage.js("W.say('yoo-hoo!')")
        })
        menu.addItem(ClosureMenuItem(mover.hidden ? "Show Wingy" : "Hide Wingy", key: "h") { [weak self] in
            guard let self else { return }
            self.mover.hidden.toggle()
            if self.mover.hidden { self.stage.panel.orderOut(nil) } else { self.stage.panel.orderFrontRegardless() }
            self.stage.js("W.setPaused(\(self.mover.hidden))")
            self.rebuildMenu()
        })
        #if !NO_CHAT
        menu.addItem(.separator())
        menu.addItem(chatMenu())
        #endif
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Open motion sheet…") {
            if let url = Stage.designBoard() { NSWorkspace.shared.open(url) }
        })
        menu.addItem(ClosureMenuItem("Quit Wingy", key: "q") { NSApp.terminate(nil) })
        statusItem.menu = menu
    }

    func applicationWillTerminate(_ notification: Notification) {
        #if !NO_CHAT
        chat.stop(unload: true)   // free the model's RAM when Wingy quits
        #endif
    }

    #if !NO_CHAT
    /// "Chat buddy (local AI)" submenu.
    private func chatMenu() -> NSMenuItem {
        let on = chat.state != .off
        let item = NSMenuItem(title: on ? "Chat buddy: on 🎙" : "Chat buddy (local AI)", action: nil, keyEquivalent: "")
        let m = NSMenu()
        let status = NSMenuItem(title: chat.note, action: nil, keyEquivalent: "")
        status.isEnabled = false
        m.addItem(status)
        let privacy = NSMenuItem(title: "🔒 On-device only. Nothing is sent or saved.", action: nil, keyEquivalent: "")
        privacy.isEnabled = false
        m.addItem(privacy)
        m.addItem(.separator())
        m.addItem(ClosureMenuItem(on ? "Turn chat off (frees memory)" : "Turn chat on") { [weak self] in
            guard let self else { return }
            if on { self.chat.stop(unload: true) } else { self.chat.start() }
            self.rebuildMenu()
        })

        let modelItem = NSMenuItem(title: "Model", action: nil, keyEquivalent: "")
        let models = NSMenu()
        if chat.models.isEmpty {
            let none = NSMenuItem(title: "No local models found (is Ollama running?)", action: nil, keyEquivalent: "")
            none.isEnabled = false
            models.addItem(none)
        }
        for name in chat.models {
            let it = ClosureMenuItem(name) { [weak self] in
                guard let self else { return }
                if name != self.chat.model { self.chat.unloadModel() }
                self.chat.model = name
                self.rebuildMenu()
            }
            it.state = name == chat.model ? .on : .off
            models.addItem(it)
        }
        models.addItem(.separator())
        models.addItem(ClosureMenuItem("Refresh list") { [weak self] in self?.chat.refreshModels { _ in self?.rebuildMenu() } })
        modelItem.submenu = models
        m.addItem(modelItem)

        let attitudeItem = NSMenuItem(title: "Attitude", action: nil, keyEquivalent: "")
        let attitudes = NSMenu()
        for a in ChatBuddy.Attitude.allCases {
            let it = ClosureMenuItem(a == .savage ? "Savage (mean roasts)" : "Sassy (playful teasing)") { [weak self] in
                self?.chat.attitude = a
                self?.rebuildMenu()
            }
            it.state = chat.attitude == a ? .on : .off
            attitudes.addItem(it)
        }
        attitudeItem.submenu = attitudes
        m.addItem(attitudeItem)

        let voiceItem = NSMenuItem(title: "Voice", action: nil, keyEquivalent: "")
        let voices = NSMenu()
        let chosen = chat.voiceID
        for v in ChatBuddy.englishVoices().prefix(14) {
            let q = v.quality == .premium ? " ★ Premium" : v.quality == .enhanced ? " ☆ Enhanced" : ""
            let it = ClosureMenuItem("\(v.name) (\(v.language))\(q)") { [weak self] in
                self?.chat.voiceID = v.identifier
                self?.chat.previewVoice()
                self?.rebuildMenu()
            }
            it.state = v.identifier == chosen ? .on : .off
            voices.addItem(it)
        }
        voices.addItem(.separator())
        let auto = ClosureMenuItem("Automatic (best installed)") { [weak self] in
            self?.chat.voiceID = ""
            self?.chat.previewVoice()
            self?.rebuildMenu()
        }
        auto.state = chosen.isEmpty ? .on : .off
        voices.addItem(auto)
        voices.addItem(ClosureMenuItem("Get natural voices (free)…") {
            // System Settings › Accessibility › Spoken Content › System voice › Manage Voices… → English → e.g. Zoe or Ava (Premium)
            if let url = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?SpokenContent") {
                NSWorkspace.shared.open(url)
            }
        })
        voiceItem.submenu = voices
        m.addItem(voiceItem)

        let speedItem = NSMenuItem(title: "Talking speed", action: nil, keyEquivalent: "")
        let speeds = NSMenu()
        for (title, rate) in [("Relaxed", Float(0.42)), ("Normal", Float(0.45)), ("Quick", Float(0.49))] {
            let it = ClosureMenuItem(title) { [weak self] in
                self?.chat.speechRate = rate
                self?.chat.previewVoice()
                self?.rebuildMenu()
            }
            it.state = abs(chat.speechRate - rate) < 0.005 ? .on : .off
            speeds.addItem(it)
        }
        speedItem.submenu = speeds
        m.addItem(speedItem)
        m.addItem(.separator())

        m.addItem(ClosureMenuItem("Unload model from memory now") { [weak self] in self?.chat.unloadModel() })
        m.addItem(ClosureMenuItem("Delete a downloaded model…") { [weak self] in self?.confirmDeleteModel() })
        m.addItem(.separator())
        let howto = NSMenuItem(title: "Remove this feature entirely: ./build.sh --without-chat", action: nil, keyEquivalent: "")
        howto.isEnabled = false
        m.addItem(howto)
        item.submenu = m
        if chat.models.isEmpty && chat.state == .off { chat.refreshModels { [weak self] ok in if ok { self?.rebuildMenu() } } }
        return item
    }

    private func confirmDeleteModel() {
        guard !chat.models.isEmpty else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Delete a downloaded model?"
        alert.informativeText = "This permanently removes the model files from your Mac (frees disk space). You can download it again later with ollama pull."
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26))
        popup.addItems(withTitles: chat.models)
        popup.selectItem(withTitle: chat.model)
        alert.accessoryView = popup
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn, let name = popup.titleOfSelectedItem else { return }
        chat.deleteModel(name) { [weak self] ok in
            self?.rebuildMenu()
            if !ok {
                let fail = NSAlert()
                fail.messageText = "Couldn't delete \(name)"
                fail.informativeText = "Is Ollama running? You can also run: ollama rm \(name)"
                fail.runModal()
            }
        }
    }
    #endif

    private func force(_ act: Activity?, genre: String? = nil) {
        forced = act
        forcedGenre = genre
        apply()
        rebuildMenu()
    }

    // MARK: - icon

    /// Tiny template version of Wingy (halo + crown head, eyes cut out) for the menu bar.
    static func menuBarIcon() -> NSImage {
        let img = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: (x - 300) / 580 * 18 + 1, y: (y - 60) / 540 * 16 + 1) }
            NSColor.black.set()
            let head = NSBezierPath()
            head.move(to: p(310, 302)); head.line(to: p(468, 356)); head.line(to: p(442, 165)); head.line(to: p(578, 290))
            head.line(to: p(685, 152)); head.line(to: p(700, 346)); head.line(to: p(872, 278))
            head.curve(to: p(592, 588), controlPoint1: p(810, 420), controlPoint2: p(690, 588))
            head.curve(to: p(310, 302), controlPoint1: p(490, 588), controlPoint2: p(390, 390))
            head.close()
            head.fill()
            let halo = NSBezierPath()
            halo.move(to: p(502, 124))
            halo.curve(to: p(654, 122), controlPoint1: p(496, 64), controlPoint2: p(662, 58))
            halo.lineWidth = 1.6
            halo.lineCapStyle = .round
            halo.stroke()
            NSGraphicsContext.current?.compositingOperation = .clear
            for c in [p(535, 435), p(630, 433)] {
                NSBezierPath(ovalIn: NSRect(x: c.x - 1.15, y: c.y - 2.1, width: 2.3, height: 4.2)).fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}

/// NSMenuItem that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, key: String = "", _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
    }
    required init(coder: NSCoder) { fatalError("not used") }
    @objc private func fire() { handler() }
}
