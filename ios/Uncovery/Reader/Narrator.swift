import SwiftUI
import AVFoundation
import MediaPlayer
import NaturalLanguage
import Network
@preconcurrency import KokoroTTS

/// A natural (Kokoro) voice the app offers. Each preview clip ships in the app, so people can hear
/// every voice before the shared model downloads.
nonisolated struct NaturalVoice: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let blurb: String
}

nonisolated let naturalVoices: [NaturalVoice] = [
    .init(id: "af_heart", name: "Heart", blurb: "Warm and gentle"),
    .init(id: "af_bella", name: "Bella", blurb: "Bright and encouraging"),
    .init(id: "af_nicole", name: "Nicole", blurb: "Soft and close, good for nights"),
    .init(id: "af_sarah", name: "Sarah", blurb: "Clear and steady"),
    .init(id: "bf_emma", name: "Emma", blurb: "Calm, British"),
    .init(id: "am_michael", name: "Michael", blurb: "Grounded and steady"),
    .init(id: "am_fenrir", name: "Fenrir", blurb: "Deep and slow-paced"),
    .init(id: "am_puck", name: "Puck", blurb: "Upbeat and friendly"),
    .init(id: "bm_fable", name: "Fable", blurb: "Thoughtful, British"),
]

/// Owns the Kokoro model off the main thread; synthesis is synchronous and heavy.
private actor KokoroWorker {
    private var model: KokoroTTSModel?

    func load(cacheDir: URL, offline: Bool, progress: @escaping @Sendable (Double) -> Void) async throws {
        if model != nil { return }
        let loaded = try await KokoroTTSModel.fromPretrained(
            // Neural Engine and CPU only. Left to choose (.all), Core ML put some sentences on the GPU,
            // where Metal aborts the whole app (TestFlight crash, iPhone 17 Pro Max, iOS 27.2).
            modelId: Narrator.modelId, cacheDir: cacheDir, offlineMode: offline,
            computeUnits: .cpuAndNeuralEngine, warmUp: false,
            progressHandler: { fraction, _ in progress(fraction) })
        // The engine garbles some words with endings ("believed", "restored").
        // Pronunciations.json corrects every such word in the devotions, matching reference Kokoro.
        if let url = Bundle.main.url(forResource: "Pronunciations", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let fixes = try? JSONDecoder().decode([String: String].self, from: data) {
            loaded.addPronunciations(fixes)
        }
        loaded.addPronunciations(SpokenText.placeholderPronunciations)
        model = loaded
    }

    func synthesize(_ text: String, voice: String, speed: Float) throws -> [Float] {
        guard let model else { return [] }
        Narrator.markInFlight(true)
        defer { Narrator.markInFlight(false) }
        return try model.synthesize(text: text, voice: voice, language: "en", speed: speed)
    }

    /// A tiny synthesis: false (or a throw) when Core ML can't run the graph on this device.
    func check() throws -> Bool {
        guard let model else { return false }
        Narrator.markInFlight(true)
        defer { Narrator.markInFlight(false) }
        return try !model.synthesize(text: "Hello.", voice: "af_heart", language: "en", speed: 1).isEmpty
    }

    func unload() { model = nil }
}

/// "Listen" for the whole app: Kokoro when its model is on the phone and a natural voice is chosen,
/// otherwise the system voice. Reads section by section, sentence by sentence, so audio starts fast
/// and keeps playing with the screen locked.
@Observable
final class Narrator {
    static let shared = Narrator()
    #if targetEnvironment(simulator)
    /// The simulator's CPU Core ML can't compile the INT8 graph; the full model behaves the same.
    nonisolated static let modelId = "aufklarer/Kokoro-82M-CoreML"
    #else
    /// Compressed (about 90 MB with dictionaries); runs on the Neural Engine.
    nonisolated static let modelId = "aufklarer/Kokoro-82M-CoreML-INT8"
    #endif
    static let voiceKey = "uncovery_natural_voice"
    static let kindKey = "uncovery_voice_kind" // "natural" or "system"
    static let speedKey = "uncovery_listen_speed"
    /// Set when the model is on disk but failed to run, so launch doesn't claim it's ready.
    static let brokenKey = "uncovery_kokoro_broken"
    /// Set only while Kokoro is generating audio. Still set at launch means the app died inside
    /// the engine (a Core ML or Metal abort can't be caught), so natural voices are turned off.
    nonisolated static let inFlightKey = "uncovery_kokoro_in_flight"
    nonisolated static func markInFlight(_ on: Bool) { UserDefaults.standard.set(on, forKey: inFlightKey) }
    static let downloadSizeText = "about 90 MB"

    enum ModelState: Equatable { case absent, downloading(Double), ready, failed }

    private(set) var modelState: ModelState = .absent
    private(set) var speaking = false
    private(set) var paused = false
    /// True between tapping Listen and the first sound.
    private(set) var preparing = false
    /// Title of the last devotion read aloud to the very end (not stopped early); the reader
    /// counts it as read, so listening keeps a streak just like scrolling to the end.
    private(set) var finishedTitle: String?
    /// The voice whose sample is playing right now, so its row can show it.
    private(set) var previewing: String?
    @ObservationIgnored private var currentTitle: String?
    @ObservationIgnored private var currentSections: [String] = []

    var voiceId: String { didSet { UserDefaults.standard.set(voiceId, forKey: Self.voiceKey) } }
    /// Natural voices unless the person picked one of the phone's voices.
    var useNatural: Bool { didSet { UserDefaults.standard.set(useNatural ? "natural" : "system", forKey: Self.kindKey) } }
    var speed: Double { didSet { UserDefaults.standard.set(speed, forKey: Self.speedKey) } }

    var voice: NaturalVoice { naturalVoices.first { $0.id == voiceId } ?? naturalVoices[0] }
    /// What the Listen button says it will use.
    var currentVoiceName: String { useNatural ? voice.name : (SpeechReader.preferredVoice()?.name ?? "Phone voice") }
    /// The voice a Listen tap will actually use right now (the phone's while natural voices aren't ready).
    var speakingVoiceName: String { naturalReady || !useNatural ? currentVoiceName : "Phone voice" }
    /// Why the chosen natural voice isn't the one reading, for a line under the Listen button.
    var fallbackNote: String? {
        guard useNatural else { return nil }
        switch modelState {
        case .ready: return nil
        case .downloading(let f): return "Getting \(voice.name) ready · \(Int(f * 100))%. The phone voice reads until then."
        case .absent: return "\(voice.name) needs a one-time download (\(Narrator.downloadSizeText)). The phone voice reads until then."
        case .failed: return "\(voice.name) couldn\u{2019}t start on this device, so the phone voice is reading."
        }
    }
    /// Whether a Listen tap right now will use Kokoro.
    var naturalReady: Bool { useNatural && modelState == .ready }

    @ObservationIgnored private let worker = KokoroWorker()
    @ObservationIgnored private let system = SpeechReader()
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private let format = AVAudioFormat(standardFormatWithSampleRate: Double(KokoroTTSModel.outputSampleRate), channels: 1)!
    @ObservationIgnored private var producer: Task<Void, Never>?
    /// Bumped by every start and stop: stopping the player still fires the old buffers' callbacks,
    /// and those must not finish (and count as heard) a session started after them.
    @ObservationIgnored private var naturalSession = 0
    @ObservationIgnored private var downloadTask: Task<Void, Never>?
    @ObservationIgnored private var previewPlayer: AVAudioPlayer?
    @ObservationIgnored private var engineReady = false
    /// Cellular or another metered connection: the 90 MB download waits for Wi-Fi unless chosen.
    @ObservationIgnored private var onMeteredNetwork = false
    @ObservationIgnored private let pathMonitor = NWPathMonitor()

    private init() {
        let d = UserDefaults.standard
        voiceId = d.string(forKey: Self.voiceKey) ?? "af_heart"
        useNatural = d.string(forKey: Self.kindKey) != "system"
        let s = d.double(forKey: Self.speedKey)
        speed = s == 0 ? 1.0 : s
        #if DEBUG
        // Showcase recordings in the simulator: forget the model, so the reader shows the
        // first-run "one-time download" note real people see.
        if ProcessInfo.processInfo.arguments.contains("-resetVoices") {
            d.removeObject(forKey: Self.brokenKey)
            try? FileManager.default.removeItem(at: Self.cacheDir.deletingLastPathComponent())
        }
        #endif
        if d.bool(forKey: Self.inFlightKey) {
            d.set(false, forKey: Self.inFlightKey)
            d.set(true, forKey: Self.brokenKey)
        }
        if Self.modelOnDisk {
            modelState = d.bool(forKey: Self.brokenKey) ? .failed : .ready
        }
        setupRemoteCommands()
        pathMonitor.pathUpdateHandler = { path in
            let metered = path.isExpensive || path.isConstrained
            Task { @MainActor in Narrator.shared.onMeteredNetwork = metered }
        }
        pathMonitor.start(queue: DispatchQueue(label: "uncovery.narrator.path"))
        // A phone call, Siri, or unplugged headphones stops the audio engine: pause cleanly so a
        // later Resume restarts it instead of playing on a stopped engine.
        let nc = NotificationCenter.default
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            if began { Task { @MainActor in Narrator.shared.pause() } }
        }
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { _ in
            Task { @MainActor in Narrator.shared.pause() }
        }
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                Task { @MainActor in Narrator.shared.pause() }
            }
        }
    }

    // MARK: Model download

    static var cacheDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        // One folder per model, so switching models never mixes files.
        return base.appendingPathComponent("Kokoro", isDirectory: true)
            .appendingPathComponent(modelId.split(separator: "/").last.map(String.init) ?? "model", isDirectory: true)
    }

    private static var modelOnDisk: Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: cacheDir.appendingPathComponent("kokoro_5s.mlmodelc").path)
            && fm.fileExists(atPath: cacheDir.appendingPathComponent("voices").path)
            && fm.fileExists(atPath: cacheDir.appendingPathComponent("us_gold.json").path)
    }

    /// Fetches the shared model once (all voices come with it). Safe to call repeatedly.
    func download() {
        if modelState == .ready || downloadTask != nil { return }
        modelState = .downloading(0)
        downloadTask = Task {
            let dir = Self.cacheDir
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            // A re-downloadable model has no place in iCloud backups.
            var url = dir.deletingLastPathComponent()
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
            do {
                try await worker.load(cacheDir: dir, offline: false) { fraction in
                    Task { @MainActor in
                        // The package reports 0–0.7 for the download and the rest for loading.
                        Narrator.shared.modelState = .downloading(min(0.99, fraction / 0.7))
                    }
                }
                // Only call it ready once it has actually spoken a word on this phone.
                let ok = try await worker.check()
                modelState = ok && Self.modelOnDisk ? .ready : .failed
                UserDefaults.standard.set(modelState == .failed, forKey: Self.brokenKey)
                handOffToNatural()
            } catch {
                // A dropped or missing connection isn't the phone's fault: allow a later retry.
                let ns = error as NSError
                let network = error is URLError || ns.domain == NSURLErrorDomain || !Self.modelOnDisk
                modelState = network ? .absent : .failed
                UserDefaults.standard.set(!network, forKey: Self.brokenKey)
            }
            if modelState == .failed { await worker.unload() }
            downloadTask = nil
        }
    }

    /// The voices just arrived while the phone voice is reading: carry on in the chosen natural
    /// voice from the start of the section being read, without the person doing anything.
    private func handOffToNatural() {
        guard naturalReady, speaking, producer == nil, let title = currentTitle else { return }
        let parts = currentSections.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let index = max(0, min(parts.count - 1, parts.count - system.remaining))
        let wasPaused = paused
        system.stop()
        startNatural(title: title, sections: Array(parts[index...]))
        if wasPaused { pause() }
        setNowPlaying(title: title)
    }

    /// Frees the space; the natural voices download again next time.
    func removeDownload() {
        stop()
        downloadTask?.cancel()
        downloadTask = nil
        Task { await worker.unload() }
        try? FileManager.default.removeItem(at: Self.cacheDir.deletingLastPathComponent())
        modelState = .absent
    }

    // MARK: Previews

    /// The bundled "Hi, I'm Heart…" clip.
    func preview(_ v: NaturalVoice) {
        stop()
        guard let url = Bundle.main.url(forResource: v.id, withExtension: "m4a") else { return }
        activateSession()
        previewPlayer = try? AVAudioPlayer(contentsOf: url)
        guard let player = previewPlayer, player.play() else { previewing = nil; return }
        previewing = v.id
        let id = v.id, length = player.duration
        Task {
            try? await Task.sleep(for: .seconds(length))
            if previewing == id && !(previewPlayer?.isPlaying ?? false) { previewing = nil }
        }
    }

    func stopPreview() {
        previewPlayer?.stop()
        previewing = nil
    }

    // MARK: Listening

    func toggle(title: String, sections: [String]) {
        if speaking {
            if paused { resume() } else { pause() }
            return
        }
        start(title: title, sections: sections)
    }

    func start(title: String, sections: [String]) {
        stop()
        stopPreview()
        activateSession()
        if naturalReady {
            startNatural(title: title, sections: sections)
        } else {
            // Fetch once if missing, and only off cellular (onboarding and settings offer it there).
            // Don't retry a model that already failed to run here on every tap.
            if useNatural && modelState == .absent && !onMeteredNetwork { download() }
            system.speak(sections.map(SpokenText.references), voice: nil)
            speaking = true
            paused = false
            watchSystem()
        }
        currentTitle = title
        currentSections = sections
        finishedTitle = nil
        setNowPlaying(title: title)
    }

    func pause() {
        guard speaking else { return }
        if producer != nil { if engineReady { player.pause() } } else { system.pause() }
        paused = true
        updateNowPlayingRate()
    }

    func resume() {
        guard speaking else { return }
        if producer != nil {
            if !engine.isRunning { try? engine.start() }
            guard engine.isRunning else {
                // The engine won't come back (audio hardware busy): carry on with the phone voice.
                let title = currentTitle ?? "", sections = currentSections
                stop()
                startSystem(title: title, sections: sections)
                return
            }
            player.play()
        } else {
            system.resume()
        }
        paused = false
        updateNowPlayingRate()
    }

    func stop() {
        naturalSession += 1
        producer?.cancel()
        producer = nil
        if engineReady { player.stop() }
        if engine.isRunning { engine.stop() }
        system.stop()
        speaking = false
        paused = false
        preparing = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        deactivateSession()
    }

    private func startNatural(title: String, sections: [String]) {
        if !engineReady {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            engineReady = true
        }
        do { try engine.start() } catch {
            startSystem(title: title, sections: sections)
            return
        }
        speaking = true
        paused = false
        preparing = true
        player.play()

        naturalSession += 1
        let sessionId = naturalSession
        let voice = voiceId
        let rate = Float(speed)
        let format = format
        producer = Task {
            do {
                try await worker.load(cacheDir: Self.cacheDir, offline: true) { _ in }
            } catch {
                // Files went missing: fall back to the phone voice and fetch the model again.
                modelState = .absent
                preparing = false
                speaking = false
                start(title: title, sections: sections)
                return
            }
            let pending = PendingCounter(session: sessionId)
            var spoken = 0
            for (i, section) in sections.enumerated() {
                // Numbers and references spelled out first (the engine reads digits as "ex-ex").
                // Then cut into pieces that fit the engine's five-second window at natural points.
                for sentence in Self.sentences(SpokenText.normalize(section)).flatMap({ SpokenText.pieces($0) }) {
                    if Task.isCancelled { return }
                    let t0 = Date.now
                    guard let samples = try? await worker.synthesize(sentence, voice: voice, speed: rate), !samples.isEmpty else { continue }
                    if Task.isCancelled { return }
                    #if DEBUG
                    Self.debugDump(samples, seconds: Date.now.timeIntervalSince(t0), sentence: sentence)
                    #endif
                    schedule(samples, format: format, pending: pending)
                    spoken += 1
                    preparing = false
                }
                // A breath between title, verse, paragraphs and prayer.
                let pause = i == 0 ? 0.7 : 0.55
                schedule([Float](repeating: 0, count: Int(Double(format.sampleRate) * pause)), format: format, pending: pending)
            }
            if spoken == 0 {
                // Nothing could be voiced: read it with the phone voice rather than play silence
                // (and never count silence as having listened).
                producer = nil
                player.stop()
                engine.stop()
                startSystem(title: title, sections: sections)
                return
            }
            pending.finishedScheduling = true
            if pending.outstanding == 0 { finishNatural() }
        }
    }

    private final class PendingCounter: @unchecked Sendable {
        let session: Int
        init(session: Int) { self.session = session }
        var outstanding = 0
        var finishedScheduling = false
    }

    private func schedule(_ samples: [Float], format: AVAudioFormat, pending: PendingCounter) {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            buffer.floatChannelData![0].update(from: src.baseAddress!, count: samples.count)
        }
        pending.outstanding += 1
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                pending.outstanding -= 1
                if pending.finishedScheduling && pending.outstanding == 0 && pending.session == self?.naturalSession { self?.finishNatural() }
            }
        }
    }

    private func finishNatural() {
        guard speaking, producer != nil else { return }
        producer = nil
        speaking = false
        paused = false
        preparing = false
        if engine.isRunning { engine.stop() }
        finishedTitle = currentTitle
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        deactivateSession()
    }

    private func startSystem(title: String, sections: [String]) {
        preparing = false
        system.speak(sections.map(SpokenText.references), voice: nil)
        speaking = true
        paused = false
        currentTitle = title
        currentSections = sections
        watchSystem()
        setNowPlaying(title: title)
    }

    /// Mirrors the system synthesizer's state while it reads (it has no Kokoro producer).
    private func watchSystem() {
        Task {
            while speaking && producer == nil {
                try? await Task.sleep(for: .milliseconds(400))
                if producer == nil && !system.speaking && !paused {
                    speaking = false
                    finishedTitle = currentTitle
                    deactivateSession()
                }
            }
        }
    }

    #if DEBUG
    /// Saves the first sentence spoken per launch, with timing, to Documents for inspection.
    @ObservationIgnored private static var dumped = false
    private static func debugDump(_ samples: [Float], seconds: Double, sentence: String) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let log = docs.appendingPathComponent("narration-log.txt")
        let line = String(format: "%.2fs to make %.2fs audio: %@\n", seconds, Double(samples.count) / 24000, sentence)
        if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        else { try? line.write(to: log, atomically: true, encoding: .utf8) }
        guard !dumped else { return }
        dumped = true
        let fmt = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
        guard let file = try? AVAudioFile(forWriting: docs.appendingPathComponent("narration-first.caf"), settings: fmt.settings),
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buf.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        try? file.write(from: buf)
    }
    #endif

    nonisolated static func sentences(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var out: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let s = text[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { out.append(s) }
            return true
        }
        return out.isEmpty ? [text] : out
    }

    // MARK: Audio session, lock screen

    private func activateSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    /// Lets music or a podcast the person had playing pick up again.
    private func deactivateSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func setNowPlaying(title: String) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: "The Uncovery Devotional · \(speakingVoiceName)",
            MPNowPlayingInfoPropertyPlaybackRate: 1.0,
        ]
    }

    private func updateNowPlayingRate() {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyPlaybackRate] = paused ? 0.0 : 1.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { _ in Task { @MainActor in Narrator.shared.resume() }; return .success }
        c.pauseCommand.addTarget { _ in Task { @MainActor in Narrator.shared.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { _ in
            Task { @MainActor in
                let n = Narrator.shared
                if n.paused { n.resume() } else { n.pause() }
            }
            return .success
        }
    }
}
