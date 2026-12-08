import Foundation
import QuartzCore

struct LyricLine {
    let time: Double
    let text: String
    var sing: Bool
}

/// Looks up time-stamped lyrics on LRCLIB (https://lrclib.net, free and open).
/// Only the track's artist, title, album and length are sent. Nothing is written to disk.
enum LyricsService {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpAdditionalHeaders = ["User-Agent": "Wingy/0.1 (macOS desktop companion)"]
        c.timeoutIntervalForRequest = 8
        return URLSession(configuration: c)
    }()

    static func fetch(_ track: NowPlaying, completion: @escaping ([LyricLine]) -> Void) {
        Task {
            var lrc = await exact(track)
            if lrc == nil { lrc = await search(track) }
            let lines = lrc.map { highlight(parse($0)) } ?? []
            DispatchQueue.main.async { completion(lines) }
        }
    }

    private static func request(_ path: String, _ items: [URLQueryItem]) async -> Any? {
        var c = URLComponents(string: "https://lrclib.net\(path)")!
        c.queryItems = items
        guard let url = c.url,
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private static func exact(_ t: NowPlaying) async -> String? {
        var items = [URLQueryItem(name: "artist_name", value: t.artist), URLQueryItem(name: "track_name", value: t.title)]
        if !t.album.isEmpty { items.append(URLQueryItem(name: "album_name", value: t.album)) }
        if t.duration > 0 { items.append(URLQueryItem(name: "duration", value: String(Int(t.duration.rounded())))) }
        guard let obj = await request("/api/get", items) as? [String: Any], let lrc = obj["syncedLyrics"] as? String, !lrc.isEmpty else { return nil }
        return lrc
    }

    private static func search(_ t: NowPlaying) async -> String? {
        let items = [URLQueryItem(name: "track_name", value: cleanTitle(t.title)), URLQueryItem(name: "artist_name", value: t.artist)]
        guard let results = await request("/api/search", items) as? [[String: Any]] else { return nil }
        let candidates: [(gap: Double, lrc: String)] = results.compactMap { r in
            guard let lrc = r["syncedLyrics"] as? String, !lrc.isEmpty else { return nil }
            let d = (r["duration"] as? Double) ?? 0
            return (t.duration > 0 && d > 0 ? abs(d - t.duration) : 0, lrc)
        }
        return candidates.filter { $0.gap < 8 }.min { $0.gap < $1.gap }?.lrc
    }

    /// "Song (feat. X) - Remastered 2011" → "Song"
    static func cleanTitle(_ t: String) -> String {
        var s = t.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        if let r = s.range(of: " - ") { s = String(s[..<r.lowerBound]) }
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// Parses LRC ("[01:23.45] line"); lines with several stamps are repeated at each time.
    static func parse(_ lrc: String) -> [LyricLine] {
        let re = try! NSRegularExpression(pattern: #"\[(\d+):(\d+(?:[.:]\d+)?)\]"#)
        var out: [LyricLine] = []
        for raw in lrc.components(separatedBy: .newlines) {
            let ns = raw as NSString
            let stamps = re.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            guard let last = stamps.last else { continue }
            let text = ns.substring(from: last.range.location + last.range.length).trimmingCharacters(in: .whitespaces)
            for m in stamps {
                let min = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let sec = Double(ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ":", with: ".")) ?? 0
                out.append(LyricLine(time: min * 60 + sec, text: text, sing: false))
            }
        }
        return out.sorted { $0.time < $1.time }
    }

    /// Picks the "best bits": the chorus (the most-repeated lines) plus the two opening lines.
    /// Songs with no repeats get four lines from about a third of the way in.
    static func highlight(_ input: [LyricLine]) -> [LyricLine] {
        var lines = input
        func norm(_ s: String) -> String {
            let kept = s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
            return String(String.UnicodeScalarView(kept)).split(separator: " ").joined(separator: " ")
        }
        let norms = lines.map { norm($0.text) }
        let sung = lines.indices.filter { !norms[$0].isEmpty }
        guard !sung.isEmpty else { return lines }

        var counts: [String: Int] = [:]
        for i in sung where norms[i].count >= 4 { counts[norms[i], default: 0] += 1 }
        var keep = Set(counts.filter { $0.value >= 2 }.keys)
        let covered = sung.filter { keep.contains(norms[$0]) }.count
        if Double(covered) > Double(sung.count) * 0.5, let top = counts.values.max() {
            keep = Set(counts.filter { $0.value >= max(2, top - 1) }.keys)   // repetitive song: only the biggest hook
        }
        for i in sung where keep.contains(norms[i]) { lines[i].sing = true }
        for i in sung.prefix(2) { lines[i].sing = true }
        if keep.isEmpty {
            for i in sung.dropFirst(sung.count / 3).prefix(4) { lines[i].sing = true }
        }
        return lines
    }
}

/// Keeps the lyric bubble in time with Apple Music while Wingy is in music mode.
final class Singer {
    private let stage: Stage
    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "singAlong"); if !enabled { hush() }; updateTimer() }
    }
    /// True while Wingy is in the music activity.
    var active = false {
        didSet { if active != oldValue { lastIndex = -2; if !active { hush() }; updateTimer() } }
    }
    private(set) var status = ""

    private var track: NowPlaying?
    private var lines: [LyricLine] = []
    private var loadedKey = ""
    private var cache: [String: [LyricLine]] = [:]   // this session only
    private var lastIndex = -2
    private var showing = false
    private var timer: Timer?

    init(stage: Stage) {
        self.stage = stage
        enabled = UserDefaults.standard.object(forKey: "singAlong") as? Bool ?? true
    }

    /// The lyric clock only runs while Wingy is in music mode with sing-along on.
    private func updateTimer() {
        let want = active && enabled
        if want, timer == nil {
            let t = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in self?.tick() }
            t.tolerance = 0.03
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !want {
            timer?.invalidate()
            timer = nil
        }
    }

    func update(_ np: NowPlaying?) {
        track = np
        guard let np, enabled, !np.title.isEmpty else { return }
        guard np.key != loadedKey else { return }
        loadedKey = np.key
        lastIndex = -2
        hush()
        if let cached = cache[np.key] { lines = cached; return }
        lines = []
        status = "looking up lyrics…"
        LyricsService.fetch(np) { [weak self] found in
            guard let self else { return }
            self.cache[np.key] = found
            self.status = found.isEmpty ? "no synced lyrics for this one" : "singing along"
            if self.loadedKey == np.key { self.lines = found; self.lastIndex = -2 }
        }
    }

    private func tick() {
        guard active, enabled, let t = track, !lines.isEmpty else { hush(); return }
        let elapsed = CACurrentMediaTime() - t.sampledAt
        guard elapsed < 8 else { hush(); return }          // stale: polls stopped arriving
        let pos = t.position + elapsed
        var idx = -1
        for (i, l) in lines.enumerated() { if l.time <= pos + 0.1 { idx = i } else { break } }
        guard idx != lastIndex else { return }
        lastIndex = idx
        guard idx >= 0, lines[idx].sing, !lines[idx].text.isEmpty else { hush(); return }
        let next = idx + 1 < lines.count ? lines[idx + 1].time : lines[idx].time + 4
        let ms = Int(max(1.2, min(7, next - lines[idx].time)) * 1000)
        stage.js("W.sing(\(Self.jsString(lines[idx].text)), \(ms))")
        showing = true
    }

    private func hush() {
        guard showing else { return }
        showing = false
        stage.js("W.sing(null)")
    }

    private static func jsString(_ s: String) -> String {
        guard let data = try? JSONEncoder().encode(s), let out = String(data: data, encoding: .utf8) else { return "''" }
        return out
    }
}
