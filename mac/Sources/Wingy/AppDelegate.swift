import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var stage: Stage!
    private var mover: Mover!
    private var monitor: ActivityMonitor!
    private var singer: Singer!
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
        mover.onRightClick = { [weak self] event in
            guard let self, let menu = self.statusItem.menu else { return }
            NSMenu.popUpContextMenu(menu, with: event, for: self.stage.web)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = Self.menuBarIcon()
        statusItem.button?.toolTip = "Wingy"
        rebuildMenu()

        stage.panel.orderFrontRegardless()
        mover.start()
        monitor.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.stage.js("W.react('excited', 900)")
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

        menu.addItem(.separator())

        let roam = ClosureMenuItem("Roam around when idle") { [weak self] in
            guard let self else { return }
            self.mover.roam.toggle()
            self.rebuildMenu()
        }
        roam.state = mover.roam ? .on : .off
        menu.addItem(roam)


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
            self?.stage.js("W.react('excited', 900)")
        })
        menu.addItem(ClosureMenuItem(mover.hidden ? "Show Wingy" : "Hide Wingy", key: "h") { [weak self] in
            guard let self else { return }
            self.mover.hidden.toggle()
            if self.mover.hidden { self.stage.panel.orderOut(nil) } else { self.stage.panel.orderFrontRegardless() }
            self.stage.js("W.setPaused(\(self.mover.hidden))")
            self.rebuildMenu()
        })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Quit Wingy", key: "q") { NSApp.terminate(nil) })
        statusItem.menu = menu
    }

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
