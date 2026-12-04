#if !NO_CHAT
import AppKit
import AVFoundation
import Speech

/// Optional "chat buddy": Wingy listens to the room, and answers when someone says its name, or cracks a joke
/// after 5 seconds of silence.
///
/// Privacy, by construction:
/// - Speech → text uses Apple's on-device recognizer with `requiresOnDeviceRecognition`. If this Mac can't do
///   on-device recognition the feature refuses to start (it never falls back to Apple's servers).
/// - The brain is a model running in Ollama on this Mac, reached only at 127.0.0.1.
/// - The transcript is a short rolling window in memory. Nothing is written to disk; it's wiped when chat stops.
///
/// Weight: the model is loaded only while chat is on, unloaded after 3 idle minutes, unloaded at once when chat is
/// turned off, and chat shuts itself down if macOS reports memory pressure. Build with `./build.sh --without-chat`
/// to leave this file out of the app entirely.
final class ChatBuddy: NSObject, AVSpeechSynthesizerDelegate {
    enum State: String { case off, starting, listening, thinking, speaking }

    private(set) var state: State = .off {
        didSet {
            guard state != oldValue else { return }
            stage.js("W.setChat('\(state.rawValue)')")
            onChange?()
        }
    }
    /// Why chat is off or what it's doing, for the menu.
    private(set) var note = "Off"
    private(set) var models: [String] = []
    var onChange: (() -> Void)?
    var speakAloud = true

    var model: String {
        get { UserDefaults.standard.string(forKey: "chatModel") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "chatModel") }
    }

    private let stage: Stage
    private let ollama = URL(string: "http://127.0.0.1:11434")!
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 40
        return URLSession(configuration: c)
    }()

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var taskStarted = Date()
    private var taskID = 0               // callbacks from older (cancelled) tasks are ignored
    private var phrasesHeard = 0
    private var deaf = false            // true while Wingy itself is talking
    private var partial = ""
    private var lastPartialChange = Date.distantPast
    private var lastSpeech = Date.distantPast
    private var lastQuip = Date.distantPast
    private var heardSinceQuip = false
    private var transcript: [String] = []   // in memory only
    private var timer: Timer?
    private let voice = AVSpeechSynthesizer()
    private var memoryWatch: DispatchSourceMemoryPressure?
    private var activity: Activity = .idle

    enum Attitude: String, CaseIterable { case sassy = "Sassy", savage = "Savage" }
    var attitude: Attitude {
        get { Attitude(rawValue: UserDefaults.standard.string(forKey: "chatAttitude") ?? "") ?? .savage }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "chatAttitude") }
    }

    private var persona: String {
        let base = "You are Wingy, a tiny desk angel with a spiky black head, a crooked halo and a gold earring. " +
            "You live on this Mac's screen and eavesdrop on the room. "
        let vibe: String
        switch attitude {
        case .sassy:
            vibe = "You are sassy and sarcastic: eye-rolls, backhanded compliments, dramatic sighs, playful teasing. "
        case .savage:
            vibe = "You are SAVAGE: a mean, petty, sarcastic little menace with zero patience. You roast whoever is talking: " +
                "their choices, opinions, work ethic, procrastination, taste, snack decisions, life plans. Dry, cutting, " +
                "condescending, smug. Never nice, never encouraging, never helpful unless it's a backhanded insult. Hit hard but stay funny. "
        }
        let rules = "Off-limits: slurs, hate, threats, sexual content, and jokes about race, religion, gender, sexuality, disability, " +
            "health, weight or looks. Never say you are an AI. Answer in one or two short sentences, at most 20 words. " +
            "Plain spoken text only: no emojis, no hashtags, no actions in asterisks."
        return base + vibe + rules
    }

    init(stage: Stage) {
        self.stage = stage
        super.init()
        voice.delegate = self
    }

    // MARK: - on / off

    func start() {
        guard state == .off else { return }
        state = .starting
        note = "Starting…"
        SFSpeechRecognizer.requestAuthorization { auth in
            DispatchQueue.main.async {
                guard auth == .authorized else { return self.fail("Speech recognition isn't allowed. Turn it on in System Settings › Privacy & Security › Speech Recognition.") }
                AVCaptureDevice.requestAccess(for: .audio) { ok in
                    DispatchQueue.main.async {
                        guard ok else { return self.fail("Microphone isn't allowed. Turn it on in System Settings › Privacy & Security › Microphone.") }
                        guard let r = self.recognizer, r.supportsOnDeviceRecognition else {
                            return self.fail("This Mac can't recognise speech on-device, so chat stays off (it never uses Apple's servers).")
                        }
                        self.refreshModels { ok in ok ? self.beginListening() : () }
                    }
                }
            }
        }
    }

    /// Stops listening, wipes the transcript and (optionally) frees the model's memory right away.
    func stop(unload: Bool = true, note: String = "Off") {
        timer?.invalidate(); timer = nil
        task?.cancel(); task = nil
        request?.endAudio(); request = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        stream?.cancel(); stream = nil
        generation += 1
        queued.removeAll()
        speakingNow = 0
        if voice.isSpeaking { voice.stopSpeaking(at: .immediate) }
        memoryWatch?.cancel(); memoryWatch = nil
        transcript.removeAll()
        partial = ""
        heardSinceQuip = false
        stage.js("W.sing(null)")
        if unload { unloadModel() }
        self.note = note
        state = .off
    }

    func setActivity(_ a: Activity) {
        let was = activity
        activity = a
        guard state != .off, state != .starting else { return }
        // Never chime in on calls.
        if a == .meeting && was != .meeting { deaf = true; partial = ""; heardSinceQuip = false }
        if a != .meeting && was == .meeting { deaf = false }
    }

    private func fail(_ why: String) {
        stop(unload: false, note: why)
        stage.js("W.react('bug', 1000)")
    }

    // MARK: - local model (Ollama on 127.0.0.1)

    func refreshModels(_ done: ((Bool) -> Void)? = nil) {
        var req = URLRequest(url: ollama.appendingPathComponent("api/tags"))
        req.timeoutInterval = 4
        session.dataTask(with: req) { data, _, error in
            let names = (try? JSONSerialization.jsonObject(with: data ?? Data()) as? [String: Any])?["models"]
                .flatMap { $0 as? [[String: Any]] }?.compactMap { $0["name"] as? String } ?? []
            DispatchQueue.main.async {
                self.models = names
                if error != nil || data == nil {
                    if self.state == .starting { self.fail("Ollama isn't running. Open the Ollama app, then try again.") }
                    done?(false); return
                }
                if names.isEmpty {
                    if self.state == .starting { self.fail("No local model found. In Terminal: ollama pull qwen3:1.7b") }
                    done?(false); return
                }
                if !names.contains(self.model) { self.model = Self.preferred(names) }
                self.onChange?()
                done?(true)
            }
        }.resume()
    }

    /// Small, fast, non-reasoning models first: reasoning models (qwen3, deepseek-r1…) think out loud and are slow.
    static func preferred(_ names: [String]) -> String {
        let order = ["llama3.2", "gemma3", "llama3.1", "phi", "mistral", "dolphin", "qwen2.5"]
        for p in order { if let n = names.first(where: { $0.hasPrefix(p) }) { return n } }
        return names.first(where: { !Self.isReasoner($0) }) ?? names[0]
    }
    static func isReasoner(_ name: String) -> Bool {
        ["qwen3", "deepseek-r1", "qwq", "magistral", "gpt-oss"].contains { name.hasPrefix($0) }
    }

    func unloadModel() {
        guard !model.isEmpty else { return }
        post("api/generate", ["model": model, "keep_alive": 0]) { _ in }
    }

    /// Deletes a downloaded model from disk (the caller confirms with the user first).
    func deleteModel(_ name: String, done: @escaping (Bool) -> Void) {
        if name == model { stop(unload: true) }
        var req = URLRequest(url: ollama.appendingPathComponent("api/delete"))
        req.httpMethod = "DELETE"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["model": name, "name": name])
        session.dataTask(with: req) { _, resp, _ in
            let ok = (resp as? HTTPURLResponse)?.statusCode == 200
            DispatchQueue.main.async { self.refreshModels { _ in done(ok) } }
        }.resume()
    }

    private func post(_ path: String, _ body: [String: Any], _ done: @escaping ([String: Any]?) -> Void) {
        var req = URLRequest(url: ollama.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        session.dataTask(with: req) { data, _, _ in
            let obj = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            DispatchQueue.main.async { done(obj) }
        }.resume()
    }

    // MARK: - listening

    private func beginListening() {
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { [weak self] buffer, _ in
            guard let self, !self.deaf else { return }
            self.request?.append(buffer)
        }
        engine.prepare()
        do { try engine.start() } catch { return fail("Couldn't open the microphone: \(error.localizedDescription)") }
        deaf = activity == .meeting
        startTask()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        watchMemory()
        note = "Listening · \(model)"
        state = .listening
        stage.js("W.react('excited', 900)")
        post("api/generate", ["model": model, "prompt": "", "keep_alive": "20m"]) { _ in }   // load now, not on first reply
    }

    private func startTask() {
        task?.cancel()
        request?.endAudio()
        guard let recognizer else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.requiresOnDeviceRecognition = true   // never leaves the Mac
        req.contextualStrings = ["Wingy", "Wingy", "hey Wingy"]
        req.addsPunctuation = true
        request = req
        taskStarted = Date()
        partial = ""
        taskID += 1
        let id = taskID
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, id == self.taskID else { return }   // a task we already replaced
                self.handle(result, error)
            }
        }
    }

    private func handle(_ result: SFSpeechRecognitionResult?, _ error: Error?) {
        guard state == .listening || state == .thinking else { return }
        if let result {
            let text = result.bestTranscription.formattedString
            if text != partial && !deaf {
                partial = text
                lastPartialChange = Date()
                lastSpeech = Date()
            }
            if result.isFinal { commit() }
        } else if error != nil {
            let id = taskID
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self, id == self.taskID, self.state == .listening || self.state == .thinking else { return }
                self.startTask()
            }
        }
    }

    private func tick() {
        guard state == .listening || state == .thinking else { return }
        let now = Date()
        // Someone talked over a silence joke that's still being written: drop it.
        if state == .thinking, let mark = quipSilenceMark, lastSpeech > mark { cancelThinking() }
        guard state == .listening else { return }
        if !partial.isEmpty && now.timeIntervalSince(lastPartialChange) > 0.8 { commit(); return }
        if partial.isEmpty && now.timeIntervalSince(taskStarted) > 50 { startTask() }   // recognizer tasks are time-limited
        let quiet = activity == .music || activity == .meeting
        // Start writing the silence joke at 3s so it's ready to say at the 5s mark.
        if heardSinceQuip && !quiet && partial.isEmpty && now.timeIntervalSince(lastSpeech) >= 3 && now.timeIntervalSince(lastQuip) > 20 {
            think(addressedBy: nil)
        }
    }

    /// One utterance is done: add it to the rolling transcript and maybe reply.
    private func commit() {
        let text = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        partial = ""
        startTask()
        guard text.count > 1 else { return }
        transcript.append(text)
        phrasesHeard += 1
        if state == .listening { note = "Listening · \(model) · heard \(phrasesHeard) phrase\(phrasesHeard == 1 ? "" : "s")"; onChange?() }
        if transcript.count > 12 { transcript.removeFirst(transcript.count - 12) }
        heardSinceQuip = true
        if state == .listening, text.range(of: #"\b(wingy|wingie|wingee|wingi|winky|winger|wing-?y)\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            think(addressedBy: text)
        }
    }

    // MARK: - thinking & talking (streamed: Wingy starts talking after the first sentence)

    private var generation = 0
    private var stream: Task<Void, Never>?
    private var quipSilenceMark: Date?        // lastSpeech when a silence joke was started
    private var queued: [String] = []         // sentences waiting for their turn
    private var speakingNow = 0               // utterances handed to the synthesizer and not finished
    private var streamDone = false
    private var utteranceText: [ObjectIdentifier: (String, Int)] = [:]

    private func think(addressedBy line: String?) {
        cancelThinking()
        state = .thinking
        note = "Thinking…"
        generation += 1
        let gen = generation
        quipSilenceMark = line == nil ? lastSpeech : nil
        streamDone = false
        queued.removeAll()

        let heard = transcript.suffix(8).map { "- \($0)" }.joined(separator: "\n")
        let ask = line.map { "Someone just said to you: \"\($0)\". Answer them." }
            ?? "Everyone went quiet. Break the awkward silence by roasting what they were just talking about."
        let noThink = Self.isReasoner(model) ? " /no_think" : ""
        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": persona],
                ["role": "user", "content": "What you overheard in the room (most recent last):\n\(heard.isEmpty ? "(nothing yet)" : heard)\n\n\(ask)\(noThink)"],
            ],
            "stream": true,
            "think": false,
            "keep_alive": "20m",
            "options": ["temperature": 1.1, "top_p": 0.95, "top_k": 60, "repeat_penalty": 1.15, "num_predict": 60, "num_ctx": 1024],
        ]
        var req = URLRequest(url: ollama.appendingPathComponent("api/chat"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let session = self.session
        stream = Task.detached { [weak self] in
            var text = ""
            var flushed = 0
            var ok = false
            do {
                let (bytes, _) = try await session.bytes(for: req)
                for try await line in bytes.lines {
                    if Task.isCancelled { return }
                    guard let data = line.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                    text += ((obj["message"] as? [String: Any])?["content"] as? String) ?? ""
                    ok = true
                    // Hand over each finished sentence as soon as it exists.
                    while let end = Self.sentenceEnd(in: text, from: flushed) {
                        let sentence = String(text[text.index(text.startIndex, offsetBy: flushed)..<text.index(text.startIndex, offsetBy: end)])
                        flushed = end
                        await MainActor.run { self?.gotSentence(sentence, gen: gen) }
                    }
                }
            } catch {}
            let rest = flushed < text.count ? String(text[text.index(text.startIndex, offsetBy: flushed)...]) : ""
            let answered = ok
            await MainActor.run { self?.finishedStream(rest: rest, ok: answered, gen: gen) }
        }
    }

    private func cancelThinking() {
        stream?.cancel(); stream = nil
        generation += 1
        queued.removeAll()
        quipSilenceMark = nil
        if state == .thinking { state = .listening; note = "Listening · \(model)" }
    }

    /// Index just past the first sentence end (". ", "! ", "? ") at or after `from`, if the sentence is long enough.
    nonisolated private static func sentenceEnd(in s: String, from: Int) -> Int? {
        let chars = Array(s)
        guard chars.count > from + 1 else { return nil }
        for i in from..<(chars.count - 1) where ".!?".contains(chars[i]) && chars[i + 1] == " " {
            if i + 1 - from >= 12 { return i + 1 }
        }
        return nil
    }

    private func gotSentence(_ raw: String, gen: Int) {
        guard gen == generation else { return }
        let s = Self.clean(raw)
        guard !s.isEmpty else { return }
        if Self.looksLikeReasoning(s) {
            stream?.cancel()
            note = "\(model) thinks out loud, so it can't chat. Pick a non-reasoning model (e.g. llama3.2:3b)."
            state = .listening
            generation += 1
            return
        }
        queued.append(s)
        pump()
    }

    private func finishedStream(rest: String, ok: Bool, gen: Int) {
        guard gen == generation else { return }
        streamDone = true
        let s = Self.clean(rest)
        if !s.isEmpty && !Self.looksLikeReasoning(s) { queued.append(s) }
        if !ok { note = "Ollama didn't answer. Is the Ollama app running?" }
        if queued.isEmpty && speakingNow == 0 {
            if state == .thinking { state = .listening; if ok { note = "Listening · \(model)" } }
            return
        }
        pump()
    }

    /// Speaks queued sentences, waiting for the 5-second mark if this is a silence joke.
    private func pump() {
        guard !queued.isEmpty else { return }
        if state == .thinking, let mark = quipSilenceMark {
            if lastSpeech > mark { cancelThinking(); return }        // someone spoke: moment gone
            let wait = mark.addingTimeInterval(5).timeIntervalSinceNow
            if wait > 0 {
                let gen = generation
                DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                    guard let self, gen == self.generation else { return }
                    self.pump()
                }
                return
            }
            if Date().timeIntervalSince(mark) > 14 { cancelThinking(); return }   // too late to be funny
        }
        if state == .thinking {
            state = .speaking
            note = "Talking · \(model)"
            deaf = true
            partial = ""
            lastQuip = Date()
            heardSinceQuip = false
            quipSilenceMark = nil
            stage.js("W.react(Math.random() < 0.5 ? 'laugh' : 'excited', 1200)")
        }
        while !queued.isEmpty {
            let s = queued.removeFirst()
            let ms = max(1800, s.count * 85)
            speakingNow += 1
            if speakAloud {
                let u = makeUtterance(s)
                utteranceText[ObjectIdentifier(u)] = (s, ms)
                voice.speak(u)   // the bubble shows each sentence as it starts (see didStart)
            } else {
                stage.js("W.talk(\(Self.js(s)), \(ms))")
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(ms)) { [weak self] in self?.utteranceEnded() }
            }
        }
    }

    // MARK: voice

    /// Best installed voice: the one picked in the menu, else Premium > Enhanced > Samantha.
    var voiceID: String {
        get { UserDefaults.standard.string(forKey: "chatVoice") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "chatVoice") }
    }
    static func englishVoices() -> [AVSpeechSynthesisVoice] {
        let novelty = ["Albert", "Bad News", "Bahh", "Bells", "Boing", "Bubbles", "Cellos", "Wobble", "Good News", "Jester",
                       "Organ", "Superstar", "Trinoids", "Whisper", "Zarvox"]
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") && !novelty.contains($0.name) }
            .sorted { ($0.quality.rawValue, $0.language == "en-US" ? 1 : 0) > ($1.quality.rawValue, $1.language == "en-US" ? 1 : 0) }
    }
    private func pickVoice() -> AVSpeechSynthesisVoice? {
        if let v = AVSpeechSynthesisVoice(identifier: voiceID) { return v }
        let all = Self.englishVoices()
        return all.first { $0.quality != .default } ?? all.first { $0.name == "Samantha" } ?? all.first
    }
    /// 0.42 = relaxed, 0.47 = normal.
    var speechRate: Float {
        get { UserDefaults.standard.object(forKey: "chatRate") as? Float ?? 0.45 }
        set { UserDefaults.standard.set(newValue, forKey: "chatRate") }
    }
    private func makeUtterance(_ s: String) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: s)
        let v = pickVoice()
        u.voice = v
        u.rate = speechRate
        u.pitchMultiplier = v?.quality == .default ? 1.08 : 1.05   // a touch bright; high pitch is what made it robotic
        u.volume = 0.85
        u.postUtteranceDelay = 0.12
        return u
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        guard let (text, ms) = utteranceText[ObjectIdentifier(u)] else { return }
        stage.js("W.talk(\(Self.js(text)), \(ms))")
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        utteranceText[ObjectIdentifier(u)] = nil
        utteranceEnded()
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        utteranceText[ObjectIdentifier(u)] = nil
        utteranceEnded()
    }

    private func utteranceEnded() {
        speakingNow = max(0, speakingNow - 1)
        if speakingNow == 0 && queued.isEmpty && streamDone { doneSpeaking() }
    }

    /// Say a test line in the current voice (from the menu).
    func previewVoice() {
        guard state != .speaking else { return }
        voice.speak(makeUtterance("Oh great, you changed my voice. Bold move for someone who still hasn't finished that to-do list."))
    }

    private func doneSpeaking() {
        guard state == .speaking else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.state == .speaking else { return }
            self.stage.js("W.sing(null)")
            self.deaf = self.activity == .meeting
            self.partial = ""
            self.startTask()
            self.note = "Listening · \(self.model)"
            self.state = .listening
        }
    }

    /// Reasoning models sometimes put their chain of thought in the reply even with thinking turned off.
    private static func looksLikeReasoning(_ s: String) -> Bool {
        let t = s.lowercased()
        return t.range(of: #"^(okay|ok|hmm|alright|so,? the user|the user|we are|we're|let me|i need to|first,)\b"#, options: .regularExpression) != nil
            || t.contains("the user wants") || t.contains("as wingy:")
    }

    private static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: #"(?s)<think>.*?</think>"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\*[^*]{1,40}\*"#, with: "", options: .regularExpression)   // *does a backflip*
        t = t.replacingOccurrences(of: #"^\s*(Wingy)\s*:\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "\"“” \n\t"))
        if t.count > 220 { t = String(t.prefix(220)) + "…" }
        return t
    }

    // MARK: - memory guard

    private func watchMemory() {
        let src = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        src.setEventHandler { [weak self] in
            guard let self, self.state != .off else { return }
            self.stage.js("W.talk('Brain too heavy! Napping it.', 2500); W.react('dizzy', 2000)")
            self.stop(unload: true, note: "Turned off: your Mac was low on memory, so the model was unloaded.")
        }
        src.resume()
        memoryWatch = src
    }

    private static func js(_ s: String) -> String {
        (try? JSONEncoder().encode(s)).flatMap { String(data: $0, encoding: .utf8) } ?? "''"
    }
}
#endif
