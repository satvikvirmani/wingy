import Foundation

/// What Wingy is doing. Raw values match the names `web/wingy.js` understands.
enum Activity: String, CaseIterable {
    case idle, watching, music, coding, working, browsing, chatting, gaming, meeting, drowsy, sleeping

    /// Perching activities park Wingy in one spot so it doesn't distract you.
    var perches: Bool {
        switch self {
        case .watching, .music, .coding, .working, .gaming, .meeting, .sleeping: return true
        case .idle, .browsing, .chatting, .drowsy: return false
        }
    }

    var label: String {
        switch self {
        case .idle: return "Hanging out"
        case .watching: return "Watching"
        case .music: return "Vibing to music"
        case .coding: return "Coding"
        case .working: return "Working"
        case .browsing: return "Browsing"
        case .chatting: return "Chatting"
        case .gaming: return "Gaming"
        case .meeting: return "In a meeting"
        case .drowsy: return "Getting sleepy"
        case .sleeping: return "Napping"
        }
    }
}

struct Snapshot: Equatable {
    var activity: Activity
    var music: Bool
    var detail: String
    /// For videos: food, travel, music, gaming, sports, comedy, scary, animals, learn (guessed from the title).
    var genre: String? = nil
}

/// Video genres Wingy reacts to, guessed from the video title with keyword matching.
enum Genre {
    static let all = ["food", "travel", "music", "gaming", "sports", "comedy", "scary", "animals", "learn"]
    static let labels = ["food": "🍜 Food", "travel": "✈️ Travel", "music": "🎵 Music video", "gaming": "🎮 Gaming", "sports": "⚽ Sports",
                         "comedy": "😂 Comedy", "scary": "👻 Scary", "animals": "🐶 Animals", "learn": "💡 Learning"]

    /// Earlier entries win ties.
    private static let rules: [(String, [String])] = [
        ("scary", ["horror", "scary", "creepy", "haunted", "ghosts?", "paranormal", "true crime", "jump ?scares?", "nightmare", "demon", "exorcism"]),
        ("food", ["foods?", "recipes?", "cook", "cooking", "cooked", "kitchen", "chef", "street food", "eat", "eating", "mukbang", "restaurants?",
                  "taste test", "tasting", "bake", "baking", "pizza", "burgers?", "ramen", "sushi", "biryani", "curry", "desserts?", "cake",
                  "bbq", "barbecue", "grill", "foodie", "noodles", "breakfast", "dinner", "lunch", "snacks?", "khana", "dosa", "tacos?"]),
        ("travel", ["travel", "travell?ing", "trip", "tour", "journey", "explore", "exploring", "visit", "visiting", "things to do", "hotel",
                    "flight", "airport", "island", "beach", "backpacking", "road trip", "hiking", "trek", "trekking", "city guide",
                    "destination", "resort", "cruise", "safari", "mountains", "vacation", "holiday", "abroad", "walking tour", "4k walk"]),
        ("sports", ["highlights", "goals?", "match", "cricket", "football", "soccer", "nba", "nfl", "ipl", "f1", "formula 1", "ufc",
                    "world cup", "premier league", "champions league", "tennis", "olympics", "wwe", "boxing", "basketball", "t20", "odi"]),
        ("gaming", ["gameplay", "minecraft", "fortnite", "gta", "valorant", "let'?s play", "speedrun", "walkthrough", "gaming",
                    "playthrough", "pubg", "bgmi", "roblox", "elden ring", "zelda", "pokemon", "call of duty", "league of legends"]),
        ("music", ["official music video", "official video", "music video", "lyrics?", "lyric video", "official audio", "audio",
                   "live at", "live from", "live in", "live", "live performance", "performance", "performs?", "tiny desk", "unplugged",
                   "live session", "sessions?", "acoustic session", "vevo", "kexp", "colors show", "sings?", "singing", "concert", "ft\\.", "feat\\.", "songs?", "remix", "cover", "playlist", "acoustic", "mv", "jukebox", "album"]),
        ("comedy", ["funny", "comedy", "pranks?", "memes?", "stand[- ]?up", "sketch", "try not to laugh", "roast", "bloopers", "fails"]),
        ("animals", ["dogs?", "cats?", "pupp(y|ies)", "kittens?", "animals?", "wildlife", "pets?", "birds?", "zoo", "aquarium"]),
        ("learn", ["tutorial", "how to", "how-to", "explained", "explainer", "course", "lecture", "lesson", "learn", "learning",
                   "documentary", "science", "history", "review", "unboxing", "tech", "news", "podcast", "interview", "guide", "tips",
                   "physics", "math", "coding"]),
    ]
    private static let compiled: [(String, NSRegularExpression)] = rules.map { genre, words in
        let pattern = "(?<![a-z0-9])(" + words.joined(separator: "|") + ")(?![a-z0-9])"
        return (genre, try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive]))
    }

    static func guess(title raw: String) -> String? {
        var t = raw.replacingOccurrences(of: #"^\(\d+\)\s*"#, with: "", options: .regularExpression)   // "(3) " unread badge
        t = t.replacingOccurrences(of: #"\s*-\s*YouTube$"#, with: "", options: [.regularExpression, .caseInsensitive])
        let range = NSRange(t.startIndex..., in: t)
        var best: (String, Int)?
        for (genre, re) in compiled {
            let n = re.numberOfMatches(in: t, range: range)
            if n > 0 && n > (best?.1 ?? 0) { best = (genre, n) }
        }
        if let best { return best.0 }
        // "Artist - Song Title" with nothing else is almost always a song on YouTube.
        if t.range(of: #"^[^-–—|:]{2,40}\s[-–—]\s[^-–—|]{1,70}$"#, options: .regularExpression) != nil { return "music" }
        return nil
    }
}

/// Maps apps, web pages and App Store categories to activities.
enum Classifier {
    static let safariFamily: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]
    static let chromiumFamily: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "company.thebrowser.Browser", "company.thebrowser.dia", "com.brave.Browser", "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "org.chromium.Chromium",
    ]
    /// Browsers without AppleScript tab access: we can only say "browsing".
    static let otherBrowsers: Set<String> = ["org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "app.zen-browser.zen", "com.kagi.kagimacOS"]
    static var browsers: Set<String> { safariFamily.union(chromiumFamily).union(otherBrowsers) }

    static let apps: [String: Activity] = {
        var m: [String: Activity] = [:]
        let coding = ["com.apple.dt.Xcode", "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium",
                      "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf", "dev.zed.Zed", "dev.zed.Zed-Preview",
                      "com.sublimetext.4", "com.sublimetext.3", "com.apple.Terminal", "com.googlecode.iterm2",
                      "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "com.github.wez.wezterm",
                      "org.alacritty", "io.alacritty", "com.panic.Nova", "com.google.android.studio", "com.fournova.Tower3",
                      "com.DanPristupov.Fork", "com.github.GitHubClient", "com.postmanlabs.mac", "com.tinyapp.TablePlus",
                      "com.docker.docker", "com.apple.iphonesimulator", "com.anthropic.claudefordesktop", "com.openai.codex"]
        let working = ["com.apple.iWork.Pages", "com.apple.iWork.Numbers", "com.apple.iWork.Keynote", "com.microsoft.Word",
                       "com.microsoft.Excel", "com.microsoft.Powerpoint", "com.microsoft.onenote.mac", "notion.id",
                       "md.obsidian", "com.figma.Desktop", "com.linear", "com.apple.Notes", "com.apple.reminders",
                       "com.apple.iCal", "com.apple.Preview", "com.apple.TextEdit", "com.culturedcode.ThingsMac",
                       "com.bohemiancoding.sketch3", "com.lukilabs.lukiapp", "net.shinyfrog.bear", "com.todoist.mac.Todoist",
                       "com.apple.freeform", "com.microsoft.to-do-mac", "com.readdle.PDFExpert-Mac"]
        let chatting = ["com.tinyspeck.slackmacgap", "com.apple.MobileSMS", "com.hnc.Discord", "ru.keepcoder.Telegram",
                        "net.whatsapp.WhatsApp", "desktop.WhatsApp", "com.apple.mail", "com.microsoft.Outlook",
                        "com.readdle.smartemail-Mac", "org.whispersystems.signal-desktop", "com.facebook.archon",
                        "com.superhuman.electron", "com.openai.chat"]
        let meeting = ["us.zoom.xos", "com.microsoft.teams2", "com.microsoft.teams", "com.apple.FaceTime",
                       "com.cisco.webexmeetingsapp", "app.tuple.app", "co.teamport.around"]
        let watching = ["com.apple.TV", "com.colliderli.iina", "org.videolan.vlc", "com.apple.QuickTimePlayerX",
                        "com.firecore.infuse", "tv.plex.desktop", "com.netflix.Netflix"]
        let music = ["com.spotify.client", "com.apple.Music", "com.apple.podcasts", "com.tidal.desktop", "com.deezer.deezer-desktop"]
        let gaming = ["com.valvesoftware.steam", "com.apple.Chess", "com.epicgames.EpicGamesLauncher",
                      "com.mojang.minecraftlauncher", "net.battle.app", "com.apple.GameCenter"]
        for (list, act) in [(coding, Activity.coding), (working, .working), (chatting, .chatting), (meeting, .meeting),
                            (watching, .watching), (music, .music), (gaming, .gaming)] {
            for b in list { m[b] = act }
        }
        return m
    }()

    static func app(_ bundleID: String) -> Activity? {
        if let a = apps[bundleID] { return a }
        if bundleID.hasPrefix("com.jetbrains.") { return .coding }
        if bundleID.hasPrefix("com.adobe.") { return .working }
        return nil
    }

    static func web(url: String, title: String) -> Activity? {
        let u = url.lowercased(), t = title.lowercased()
        func has(_ needles: [String]) -> Bool { needles.contains { u.contains($0) } }
        if has(["music.youtube.com", "open.spotify.com", "soundcloud.com", "music.apple.com", "bandcamp.com", "tidal.com", "deezer.com"]) { return .music }
        if has(["meet.google.com", "zoom.us/wc", "zoom.us/j", "app.zoom.us", "teams.microsoft.com", "teams.live.com", "whereby.com"]) { return .meeting }
        if has(["youtube.com", "youtu.be/", "netflix.com", "twitch.tv", "primevideo.com", "disneyplus.com", "hulu.com",
                "max.com", "hotstar.com", "vimeo.com", "crunchyroll.com", "tv.apple.com", "jiocinema", "dailymotion.com"])
            || t.hasSuffix("- youtube") { return .watching }
        if has(["github.com", "gitlab.com", "bitbucket.org", "stackoverflow.com", "localhost", "127.0.0.1", "codepen.io",
                "codesandbox.io", "replit.com", "leetcode.com", "vercel.com", "developer.apple.com", "developer.mozilla.org",
                "npmjs.com", "pypi.org", "huggingface.co", "claude.ai/code"]) { return .coding }
        if has(["docs.google.com", "notion.so", "figma.com", "linear.app", "canva.com", "airtable.com", "miro.com",
                "trello.com", "asana.com", "atlassian.net", "overleaf.com", "office.com", "sharepoint.com"]) { return .working }
        if has(["mail.google.com", "outlook.live.com", "outlook.office.com", "web.whatsapp.com", "discord.com", "slack.com",
                "messenger.com", "web.telegram.org", "chatgpt.com", "claude.ai", "gemini.google.com"]) { return .chatting }
        if has(["store.steampowered.com", "chess.com", "lichess.org", "poki.com", "itch.io", "crazygames.com"]) { return .gaming }
        return nil
    }

    /// Fallback using the app's `LSApplicationCategoryType`.
    static func category(_ raw: String) -> Activity? {
        let c = raw.lowercased()
        if c.contains("games") { return .gaming }
        if c.contains("developer-tools") { return .coding }
        if c.contains("video") || c.contains("entertainment") { return .watching }
        if c.contains("music") { return .music }
        if c.contains("social-networking") { return .chatting }
        if ["productivity", "business", "graphics-design", "finance", "education", "reference", "photography"].contains(where: { c.contains($0) }) {
            return .working
        }
        return nil
    }
}

/// The Apple Music track that's playing, with the position sampled at `sampledAt` (CACurrentMediaTime).
struct NowPlaying: Equatable {
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var position: Double
    var sampledAt: Double
    var key: String { "\(artist)\u{1}\(title)" }
}
