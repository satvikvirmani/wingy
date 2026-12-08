import AppKit
import QuartzCore

/// How restless Wingy is.
enum Energy: String, CaseIterable {
    case calm = "Calm", playful = "Playful", chaotic = "Chaotic"
    var speedScale: CGFloat { self == .calm ? 0.6 : self == .playful ? 0.85 : 1 }
}

/// Flies the Wingy window around the screen, handles click / drag / shake, and feeds the cursor position to the
/// eyes. Ticks at 60 Hz while flying, being dragged or with the cursor close by, and drops to 10 Hz while resting
/// so an idle Wingy costs almost nothing.
///
/// Movement is a little planner: Wingy rests for a moment, then picks a maneuver (cruise, hop, loop, zigzag, dash,
/// figure-8, peek from the screen edge, chase the cursor) and flies it as a path of waypoints. While doing something
/// "seated" (watching, coding, music…) it stays around its perch but still hops and loops nearby.
final class Mover {
    private let stage: Stage
    private let defaults = UserDefaults.standard

    var activity: Activity = .idle {
        didSet {
            guard oldValue != activity else { return }
            path.removeAll()
            chaseUntil = 0
            loose = false
            dwellUntil = CACurrentMediaTime() + 1.2
            if activity.perches && activity != .sleeping {
                path = [home()]
                pathSpeed = 560
            }
        }
    }
    var roam: Bool { didSet { defaults.set(roam, forKey: "roam") } }
    var energy: Energy { didSet { defaults.set(energy.rawValue, forKey: "energy") } }
    var hidden = false
    var onRightClick: ((NSEvent) -> Void)?

    private var pos = CGPoint.zero
    private var vel = CGVector.zero
    private var path: [CGPoint] = []
    private var pathSpeed: CGFloat = 200
    private var dwellUntil: CFTimeInterval = 0
    private var chaseUntil: CFTimeInterval = 0
    private var chaseSide: CGFloat = 1
    private var loose = false          // allows tucking half off-screen (peeking)
    private var lastTick = CACurrentMediaTime()
    private var timer: Timer?
    private var fast = false

    // drag & clicks
    private var dragging = false
    private var held = false
    private var grab = CGPoint.zero
    private var dragDistance: CGFloat = 0
    private var shakeFlips = 0
    private var lastDragSign: CGFloat = 0
    private var lastFlip: CFTimeInterval = 0
    private var clickTimes: [CFTimeInterval] = []

    // bridge throttling
    private var lastLook = CGPoint(x: 9, y: 9)
    private var lastLookSent: CFTimeInterval = 0
    private var lastVelSent = CGVector(dx: 999, dy: 999)
    private var lastVelTime: CFTimeInterval = 0
    private var lastMouse = CGPoint.zero
    private var curiousCooldown: CFTimeInterval = 0

    init(stage: Stage) {
        self.stage = stage
        roam = defaults.object(forKey: "roam") as? Bool ?? true
        energy = Energy(rawValue: defaults.string(forKey: "energy") ?? "") ?? .chaotic
    }

    private var size: CGSize { stage.panel.frame.size }

    /// The part of the window Wingy is drawn in (the bottom; the top is lyric headroom).
    private var charFrame: CGRect {
        let f = stage.panel.frame
        return CGRect(x: f.minX, y: f.minY, width: f.width, height: f.height / (1 + Stage.headroom))
    }

    private var perch: CGPoint? {
        get { defaults.string(forKey: "perch").map { NSPointFromString($0) } }
        set { defaults.set(newValue.map { NSStringFromPoint($0) }, forKey: "perch") }
    }

    private func home() -> CGPoint { clamp(perch ?? defaultPerch(screenFrame()), screenFrame()) }

    func start() {
        let frame = screenFrame()
        pos = clamp(perch ?? defaultPerch(frame), frame)
        stage.panel.setFrameOrigin(pos)
        schedule(fast: true)

        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, event.window === self.stage.panel else { return event }
            if event.type == .leftMouseDown { self.beginDrag() } else { self.onRightClick?(event) }
            return nil
        }
    }

    /// Fly over to the cursor (and make that the new perch).
    func summon() {
        let m = NSEvent.mouseLocation
        let p = clamp(CGPoint(x: m.x - size.width / 2, y: m.y - size.height / 2), screenFrame(for: m))
        if activity.perches { perch = p }
        path = [p]
        pathSpeed = 650
        chaseUntil = 0
        dwellUntil = CACurrentMediaTime() + 8
    }

    func resize(to newSize: CGSize) {
        let c = CGPoint(x: pos.x + size.width / 2, y: pos.y + size.height / 2)
        pos = CGPoint(x: c.x - newSize.width / 2, y: c.y - newSize.height / 2)
        stage.panel.setFrame(NSRect(origin: pos, size: newSize), display: true)
    }

    // MARK: - loop

    private func schedule(fast: Bool) {
        timer?.invalidate()
        let t = Timer(timeInterval: fast ? 1.0 / 60.0 : 0.1, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = fast ? 0.002 : 0.03
        RunLoop.main.add(t, forMode: .common)
        timer = t
        self.fast = fast
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.05, now - lastTick))
        lastTick = now
        let mouse = NSEvent.mouseLocation
        if hidden && !dragging {
            if fast { schedule(fast: false) }
            return
        }
        let before = pos

        if dragging {
            drag(mouse: mouse, dt: dt, now: now)
        } else {
            steer(dt: dt, now: now, mouse: mouse)
        }
        if pos != before { stage.panel.setFrameOrigin(pos) }

        let cf = charFrame
        let hit = cf.insetBy(dx: cf.width * 0.22, dy: cf.height * 0.1)
        let wantsMouse = dragging || hit.contains(mouse)
        if stage.panel.ignoresMouseEvents == wantsMouse { stage.panel.ignoresMouseEvents = !wantsMouse }

        feedEyes(mouse: mouse, now: now)
        // Velocity only tilts the body, so ~30 updates a second in coarse steps is plenty.
        let v = CGVector(dx: (vel.dx / 16).rounded() * 16, dy: (vel.dy / 16).rounded() * 16)
        if v != lastVelSent && (now - lastVelTime > 1.0 / 30.0 || v == .zero) {
            lastVelSent = v
            lastVelTime = now
            stage.js("W.setVelocity(\(Int(v.dx)),\(Int(v.dy)))")
        }

        let near = hypot(mouse.x - cf.midX, mouse.y - cf.midY) < 320
        let busy = dragging || !path.isEmpty || now < chaseUntil || hypot(vel.dx, vel.dy) > 2 || near
        if busy != fast { schedule(fast: busy) }
    }

    private func steer(dt: CGFloat, now: CFTimeInterval, mouse: CGPoint) {
        let frame = screenFrame()

        switch activity {
        case .sleeping:   // drift down to the bottom edge and stay there
            fly(to: CGPoint(x: pos.x, y: frame.minY - charFrame.height * 0.08), maxSpeed: 45, arrive: true, dt: dt, frame: frame)
            return
        case .drowsy:     // too sleepy to fly: slowly sink a little
            fly(to: CGPoint(x: pos.x, y: max(frame.minY, pos.y - 40)), maxSpeed: 12, arrive: true, dt: dt, frame: frame)
            return
        default: break
        }

        if now < chaseUntil {
            let p = CGPoint(x: mouse.x - size.width / 2 + chaseSide * size.width * 0.75, y: mouse.y - charFrame.height * 0.45)
            fly(to: p, maxSpeed: 340 * energy.speedScale, arrive: true, dt: dt, frame: frame)
            return
        }

        if path.isEmpty {
            if now >= dwellUntil {
                plan(frame: frame, now: now)
            } else {
                let damp = CGFloat(pow(0.04, Double(dt)))   // coast to a stop
                vel.dx *= damp; vel.dy *= damp
                pos.x += vel.dx * dt; pos.y += vel.dy * dt
                pos = clamp(pos, frame)
                return
            }
        }
        guard let goal = path.first else { return }
        let isLast = path.count == 1
        let target = clamp(goal, frame)
        fly(to: target, maxSpeed: pathSpeed, arrive: isLast, dt: dt, frame: frame)
        let dist = hypot(target.x - pos.x, target.y - pos.y)
        if dist < max(isLast ? 2 : 14, pathSpeed * dt * 1.2) {
            path.removeFirst()
            if path.isEmpty { dwellUntil = now + dwellTime() }
        }
    }

    /// Spring-steer toward a point. `arrive` slows down near the end; otherwise it carries speed through waypoints.
    private func fly(to goal: CGPoint, maxSpeed: CGFloat, arrive: Bool, dt: CGFloat, frame: CGRect) {
        let dx = goal.x - pos.x, dy = goal.y - pos.y
        let dist = hypot(dx, dy)
        if arrive && dist < 1.5 && hypot(vel.dx, vel.dy) < 15 { pos = goal; vel = .zero; return }
        guard dist > 0.01 else { return }
        let speed = arrive ? maxSpeed * min(1, dist / 160) : maxSpeed
        let k = min(1, dt * (arrive ? 3 : 5.5))
        vel.dx += (dx / dist * speed - vel.dx) * k
        vel.dy += (dy / dist * speed - vel.dy) * k
        pos.x += vel.dx * dt
        pos.y += vel.dy * dt
        pos = clamp(pos, frame)
    }

    private func dwellTime() -> Double {
        let seated = activity.perches
        switch energy {
        case .calm: return seated ? 30 : Double.random(in: 4...10)
        case .playful: return seated ? Double.random(in: 7...15) : Double.random(in: 2...5)
        case .chaotic: return seated ? Double.random(in: 3...8) : Double.random(in: 0.5...2.2)
        }
    }

    // MARK: - maneuvers

    private enum Move { case cruise, hop, loop, zigzag, dash, figure8, peek, chase, wiggle }

    private func plan(frame: CGRect, now: CFTimeInterval) {
        loose = false
        let s = energy.speedScale
        let seated = activity.perches
        let h = home()

        // In a meeting, with roaming off, or calm while seated: just keep to the perch.
        if activity == .meeting || !roam || (seated && energy == .calm) {
            if seated && hypot(pos.x - h.x, pos.y - h.y) > 4 { path = [h]; pathSpeed = 500 }
            dwellUntil = now + 4
            return
        }

        if seated {
            let radius: CGFloat = energy == .chaotic ? 380 : 180
            if hypot(pos.x - h.x, pos.y - h.y) > radius * 1.2 { path = hopPath(to: h, height: 90); pathSpeed = 560 * s; return }
            let near = { () -> CGPoint in
                let a = Double.random(in: 0..<(2 * .pi)), r = CGFloat.random(in: radius * 0.3...radius)
                return self.clamp(CGPoint(x: h.x + cos(a) * r, y: h.y + sin(a) * r * 0.6), frame)
            }
            switch pick([(.hop, 40), (.loop, 18), (.zigzag, 14), (.wiggle, 18), (.cruise, 10)]) {
            case .hop: path = hopPath(to: near(), height: CGFloat.random(in: 50...130)); pathSpeed = 560 * s
            case .loop: path = loopPath(radius: CGFloat.random(in: 50...100), loops: 1); pathSpeed = 420 * s
            case .zigzag: path = zigzagPath(toward: near()); pathSpeed = 460 * s
            case .wiggle: path = wigglePath(); pathSpeed = 260 * s
            default: path = [near()]; pathSpeed = 300 * s
            }
            return
        }

        let weights: [(Move, Int)]
        switch energy {
        case .calm: weights = [(.cruise, 100)]
        case .playful: weights = [(.cruise, 40), (.hop, 15), (.loop, 15), (.zigzag, 15), (.dash, 10), (.wiggle, 5)]
        case .chaotic: weights = [(.cruise, 14), (.dash, 18), (.zigzag, 16), (.loop, 14), (.hop, 12), (.figure8, 8), (.peek, 7), (.chase, 6), (.wiggle, 5)]
        }
        switch pick(weights) {
        case .cruise: path = [randomPoint(frame, minDist: 160, maxDist: 520)]; pathSpeed = 200 * s
        case .hop:
            path = hopPath(to: randomPoint(frame, minDist: 120, maxDist: 360), height: CGFloat.random(in: 80...180))
            pathSpeed = 600 * s
            if Int.random(in: 0..<3) == 0 { stage.js("W.sfx('boing')") }
        case .loop: path = loopPath(radius: CGFloat.random(in: 70...150), loops: Int.random(in: 1...2)); pathSpeed = 480 * s
        case .zigzag: path = zigzagPath(toward: randomPoint(frame, minDist: 300, maxDist: 650)); pathSpeed = 520 * s
        case .figure8: path = figure8Path(size: CGFloat.random(in: 90...160)); pathSpeed = 460 * s
        case .wiggle: path = wigglePath(); pathSpeed = 300 * s
        case .dash:
            path = [randomPoint(frame, minDist: 600, maxDist: 1400)]
            pathSpeed = 1150 * s
            stage.js("W.sfx('whoosh')")
            if Bool.random() { stage.js("W.react('excited', 700)") }
        case .peek:
            loose = true
            let left = Bool.random()
            let x = left ? frame.minX - size.width * 0.5 : frame.maxX - size.width * 0.5
            path = [CGPoint(x: x, y: CGFloat.random(in: frame.minY...(frame.maxY - size.height)))]
            pathSpeed = 600 * s
        case .chase:
            chaseSide = Bool.random() ? 1 : -1
            chaseUntil = now + Double.random(in: 2.5...4.5)
            dwellUntil = chaseUntil + 1
            stage.js("W.react('curious', 1200)")
        }
    }

    private func pick(_ weights: [(Move, Int)]) -> Move {
        var r = Int.random(in: 0..<weights.reduce(0) { $0 + $1.1 })
        for (m, w) in weights { if r < w { return m }; r -= w }
        return weights[0].0
    }

    private func randomPoint(_ frame: CGRect, minDist: CGFloat, maxDist: CGFloat) -> CGPoint {
        for _ in 0..<12 {
            let a = Double.random(in: 0..<(2 * .pi)), r = CGFloat.random(in: minDist...maxDist)
            let p = CGPoint(x: pos.x + cos(a) * r, y: pos.y + sin(a) * r)
            if clamp(p, frame) == p { return p }
        }
        return CGPoint(x: CGFloat.random(in: frame.minX...max(frame.minX, frame.maxX - size.width)),
                       y: CGFloat.random(in: frame.minY...max(frame.minY, frame.maxY - size.height)))
    }

    /// A parabolic hop (AppKit y is up, so the arc bulges upward).
    private func hopPath(to p: CGPoint, height: CGFloat) -> [CGPoint] {
        (1...9).map { i in
            let t = CGFloat(i) / 9
            return CGPoint(x: pos.x + (p.x - pos.x) * t, y: pos.y + (p.y - pos.y) * t + sin(t * .pi) * height)
        }
    }

    /// Loop-de-loop starting and ending where Wingy is.
    private func loopPath(radius: CGFloat, loops: Int) -> [CGPoint] {
        let dir: CGFloat = Bool.random() ? 1 : -1
        let start = CGFloat.random(in: 0..<(2 * .pi))
        let center = CGPoint(x: pos.x - cos(start) * radius, y: pos.y - sin(start) * radius)
        let n = 14 * loops
        return (1...n).map { i in
            let a = start + dir * CGFloat(i) / 14 * 2 * .pi
            return CGPoint(x: center.x + cos(a) * radius, y: center.y + sin(a) * radius)
        }
    }

    private func zigzagPath(toward p: CGPoint) -> [CGPoint] {
        let n = Int.random(in: 4...6)
        let dx = p.x - pos.x, dy = p.y - pos.y, len = max(1, hypot(dx, dy))
        let nx = -dy / len, ny = dx / len
        let amp = CGFloat.random(in: 50...120)
        return (1...n).map { i in
            let t = CGFloat(i) / CGFloat(n)
            let side: CGFloat = i == n ? 0 : (i % 2 == 0 ? 1 : -1)
            return CGPoint(x: pos.x + dx * t + nx * amp * side, y: pos.y + dy * t + ny * amp * side)
        }
    }

    private func figure8Path(size s: CGFloat) -> [CGPoint] {
        let c = pos
        return (1...24).map { i in
            let t = CGFloat(i) / 24 * 2 * .pi
            return CGPoint(x: c.x + s * sin(t), y: c.y + s * 0.6 * sin(t) * cos(t))
        }
    }

    /// Excited little shuffle in place.
    private func wigglePath() -> [CGPoint] {
        let c = pos
        return (0..<6).map { i in
            i == 5 ? c : CGPoint(x: c.x + CGFloat.random(in: -28...28), y: c.y + CGFloat.random(in: -18...18))
        }
    }

    // MARK: - mouse

    private func beginDrag() {
        dragging = true
        held = false
        dragDistance = 0
        shakeFlips = 0
        lastDragSign = 0
        path.removeAll()
        chaseUntil = 0
        let m = NSEvent.mouseLocation
        grab = CGPoint(x: m.x - pos.x, y: m.y - pos.y)
        vel = .zero
    }

    private func drag(mouse: CGPoint, dt: CGFloat, now: CFTimeInterval) {
        if NSEvent.pressedMouseButtons & 1 == 0 { endDrag(now: now); return }
        let np = CGPoint(x: mouse.x - grab.x, y: mouse.y - grab.y)
        let dx = np.x - pos.x, dy = np.y - pos.y
        dragDistance += abs(dx) + abs(dy)
        if !held && dragDistance > 6 { held = true; stage.js("W.hold(true)") }
        if abs(dx) > 4 {
            let sign: CGFloat = dx > 0 ? 1 : -1
            if lastDragSign != 0 && sign != lastDragSign { shakeFlips += 1; lastFlip = now }
            lastDragSign = sign
        }
        if shakeFlips > 0 && now - lastFlip > 0.8 { shakeFlips = 0 }
        vel = CGVector(dx: dx / max(dt, 0.001), dy: dy / max(dt, 0.001))
        pos = np
    }

    private func endDrag(now: CFTimeInterval) {
        dragging = false
        if held { held = false; stage.js("W.hold(false)") }
        if dragDistance <= 6 {
            clickTimes = clickTimes.filter { now - $0 < 0.7 } + [now]
            if clickTimes.count >= 3 {
                stage.js("W.react('love', 1800)")
                clickTimes.removeAll()
            } else {
                stage.js(Double.random(in: 0...1) < 0.3 ? "W.react('wink', 1100)" : "W.react('happy', 1100)")
            }
        } else {
            stage.js(shakeFlips >= 4 ? "W.react('dizzy', 2600)" : "W.react('happy', 900)")
            if activity.perches { perch = pos }
            dwellUntil = now + 6
        }
        vel = .zero
    }

    private func feedEyes(mouse: CGPoint, now: CFTimeInterval) {
        guard mouse != lastMouse else { return }
        lastMouse = mouse
        let f = charFrame
        // Face centre in the art's viewBox is (582, 434) of (100…1100, 20…820).
        let cx = f.minX + f.width * 0.482
        let cy = f.maxY - f.height * 0.5175
        let dx = mouse.x - cx, dy = cy - mouse.y
        let d = max(1, hypot(dx, dy))
        let s = min(1, d / 260)
        let look = CGPoint(x: dx / d * s, y: dy / d * s)
        if (abs(look.x - lastLook.x) > 0.02 || abs(look.y - lastLook.y) > 0.02) && now - lastLookSent > 1.0 / 30.0 {
            lastLook = look
            lastLookSent = now
            stage.js(String(format: "W.look(%.3f,%.3f)", look.x, look.y))
        }
        if d < 150 && !dragging && !activity.perches && now > curiousCooldown {
            curiousCooldown = now + 25
            stage.js("W.react('curious', 1400)")
        }
    }

    // MARK: - geometry

    private func screenFrame(for point: CGPoint? = nil) -> CGRect {
        let p = point ?? CGPoint(x: pos.x + size.width / 2, y: pos.y + size.height / 2)
        let screen = NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main ?? NSScreen.screens[0]
        return screen.visibleFrame
    }

    private func defaultPerch(_ frame: CGRect) -> CGPoint {
        CGPoint(x: frame.maxX - size.width - 24, y: frame.minY + 6)
    }

    /// Keeps the window on screen. It may tuck a little below the bottom edge (napping), or halfway off a side
    /// edge while peeking.
    private func clamp(_ p: CGPoint, _ frame: CGRect) -> CGPoint {
        let side: CGFloat = loose ? 0.55 : 0.15
        return CGPoint(x: min(max(p.x, frame.minX - size.width * side), frame.maxX - size.width * (1 - side)),
                       y: min(max(p.y, frame.minY - charFrame.height * 0.1), frame.maxY - size.height))
    }
}
