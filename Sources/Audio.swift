import Cocoa
import AVFoundation

@MainActor final class Jingle {
    static let shared = Jingle()
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var playbackGeneration: UInt64 = 0

    private init() {}

    func play() {
        let sampleRate = 44_100.0
        let length = 2.1
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
        let frameCount = AVAudioFrameCount(sampleRate * length)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let samples = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = frameCount

        let notes: [(start: Double, duration: Double)] = [
            (0.00, 0.24), (0.30, 0.24), (0.60, 0.36),
            (1.08, 0.24), (1.38, 0.24), (1.68, 0.36),
        ]
        let frequency = 659.25
        for i in 0..<Int(frameCount) {
            let time = Double(i) / sampleRate
            var value = 0.0
            for note in notes {
                let age = time - note.start
                guard age >= 0, age < note.duration else { continue }
                let attack = min(1, age / 0.008)
                let decay = exp(-7 * age / note.duration)
                let phase = 2 * Double.pi * frequency * age
                let bell = sin(phase) + 0.38 * sin(phase * 2.03) + 0.18 * sin(phase * 3.91)
                value += 0.11 * attack * decay * bell
            }
            samples[i] = Float(value)
        }

        play(buffer, format: format)
    }

    /// 圣诞老人登场专属欢快钟琴与雪橇铃铛和弦音效
    func playSantaArrival() {
        let sampleRate = 44100.0
        let duration = 2.4
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let samples = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = frameCount

        // 欢快圣诞钟琴上行琶音 (C5-E5-G5-C6-E6) + 雪橇金铃轻响
        let chimeNotes: [(start: Double, dur: Double, freq: Double)] = [
            (0.00, 0.45, 523.25), (0.14, 0.45, 659.25), (0.28, 0.50, 783.99),
            (0.42, 0.65, 1046.50), (0.62, 0.85, 1318.51),
            (0.95, 0.35, 783.99), (1.12, 0.40, 1046.50), (1.30, 0.85, 1567.98),
        ]
        for i in 0..<Int(frameCount) {
            let time = Double(i) / sampleRate
            var v = 0.0
            for n in chimeNotes {
                let age = time - n.start
                guard age >= 0, age < n.dur else { continue }
                let att = min(1.0, age / 0.006)
                let dec = exp(-5.2 * age / n.dur)
                let p = 2 * Double.pi * n.freq * age
                let bell = sin(p) + 0.36 * sin(p * 2.01) + 0.16 * sin(p * 3.96)
                v += 0.10 * att * dec * bell
            }
            // 细碎清脆的雪橇银铃高频泛音
            let jingleEnv = exp(-1.2 * time) * (0.5 + 0.5 * sin(2 * Double.pi * 7.5 * time))
            let shimmer = sin(2 * Double.pi * 2637.0 * time) * 0.018 + sin(2 * Double.pi * 3136.0 * time) * 0.014
            samples[i] = Float(max(-0.85, min(0.85, v + shimmer * jingleEnv)))
        }

        play(buffer, format: format)
    }

    private func play(_ buffer: AVAudioPCMBuffer, format: AVAudioFormat) {
        playbackGeneration &+= 1
        let generation = playbackGeneration
        let audioEngine: AVAudioEngine
        let audioPlayer: AVAudioPlayerNode
        if let engine, let player {
            audioEngine = engine
            audioPlayer = player
        } else {
            audioEngine = AVAudioEngine()
            audioPlayer = AVAudioPlayerNode()
            audioEngine.attach(audioPlayer)
            audioEngine.connect(audioPlayer, to: audioEngine.mainMixerNode, format: format)
            engine = audioEngine
            player = audioPlayer
        }
        do {
            if !audioEngine.isRunning { try audioEngine.start() }
            audioPlayer.stop()
            audioPlayer.scheduleBuffer(buffer, at: nil, options: .interrupts,
                                       completionCallbackType: .dataPlayedBack) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.playbackGeneration == generation else { return }
                    self.stopEngine()
                }
            }
            audioPlayer.play()
        } catch {
            stopEngine()
        }
    }

    private func stopEngine() {
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
    }
}

// MARK: - 圣诞音乐播放器（内置 CC-BY 4.0 原声录制曲目 + 本地音乐导入）

@MainActor final class HolidayPlayer: NSObject, AVAudioPlayerDelegate {
    static let shared = HolidayPlayer()

    struct Track {
        let url: URL?
        let builtInTitleKey: String?

        var isBuiltIn: Bool { builtInTitleKey != nil }
        var title: String {
            if let builtInTitleKey { return L10n.text(builtInTitleKey) }
            return url?.deletingPathExtension().lastPathComponent ?? ""
        }
        var subtitle: String {
            guard isBuiltIn else { return L10n.text("music.local") }
            return L10n.text(url == nil ? "music.unavailable.hint" : "music.track.license")
        }
    }

    private(set) var tracks: [Track] = []
    private(set) var currentIndex = 0
    private(set) var isPlaying = false
    private(set) var wantsPlayback = false
    var isShuffle = false
    var volume: Float = 0.68 {
        didSet { filePlayer?.volume = volume }
    }
    var onStateChange: (() -> Void)?

    private var filePlayer: AVAudioPlayer?
    private var workspaceSuspended = false
    private var resumePoint: (url: URL, time: TimeInterval)?
    private var resumeTask: Task<Void, Never>?
    private let savedURLsKey = "wic_local_music_paths"

    private static let builtInDefs: [(file: String, titleKey: String)] = [
        ("We Wish You.mp3", "music.track.weWishYou"),
        ("Jingle Bells.mp3", "music.track.jingleBells"),
        ("Deck the Halls B.mp3", "music.track.deckTheHalls"),
        ("Silent Night.mp3", "music.track.silentNight"),
        ("Dance Of The Sugar Plum Fairies.mp3", "music.track.sugarPlum"),
    ]

    static var creditsText: String {
        let tracks = builtInDefs.map { "• " + L10n.text($0.titleKey) }.joined(separator: "\n")
        return L10n.format("music.credits.body", tracks)
    }

    private override init() {
        super.init()
        for def in Self.builtInDefs {
            if let u = Self.resolveBuiltInURL(fileName: def.file) {
                tracks.append(Track(url: u, builtInTitleKey: def.titleKey))
            }
        }
        if tracks.isEmpty {
            tracks.append(Track(url: nil, builtInTitleKey: "music.unavailable"))
        }
        if let paths = UserDefaults.standard.stringArray(forKey: savedURLsKey) {
            for p in paths where FileManager.default.fileExists(atPath: p) {
                let u = URL(fileURLWithPath: p)
                tracks.append(Track(url: u, builtInTitleKey: nil))
            }
        }
    }

    private static func resolveBuiltInURL(fileName: String) -> URL? {
        let fm = FileManager.default
        if let res = Bundle.main.resourceURL {
            let bundled = res.appendingPathComponent("Music").appendingPathComponent(fileName)
            if fm.fileExists(atPath: bundled.path) { return bundled }
        }
        if let exeDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            let local1 = exeDir.appendingPathComponent("assets/music").appendingPathComponent(fileName)
            if fm.fileExists(atPath: local1.path) { return local1 }
        }
        let cwdLocal = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("assets/music").appendingPathComponent(fileName)
        if fm.fileExists(atPath: cwdLocal.path) { return cwdLocal }
        return nil
    }

    var currentTrack: Track { tracks[max(0, min(currentIndex, tracks.count - 1))] }

    func togglePlay() {
        if wantsPlayback { pause() } else { playCurrent() }
    }

    func playTrack(at index: Int) {
        guard tracks.indices.contains(index) else { return }
        currentIndex = index
        playCurrent()
    }

    func pause() {
        wantsPlayback = false
        resumeTask?.cancel()
        resumeTask = nil
        isPlaying = false
        filePlayer?.pause()
        onStateChange?()
    }

    func nextTrack() {
        guard !tracks.isEmpty else { return }
        if isShuffle && tracks.count > 1 {
            var next = Int.random(in: 0..<tracks.count)
            if next == currentIndex { next = (currentIndex + 1) % tracks.count }
            currentIndex = next
        } else {
            currentIndex = (currentIndex + 1) % tracks.count
        }
        if wantsPlayback { playCurrent() } else { onStateChange?() }
    }

    func prevTrack() {
        guard !tracks.isEmpty else { return }
        currentIndex = (currentIndex - 1 + tracks.count) % tracks.count
        if wantsPlayback { playCurrent() } else { onStateChange?() }
    }

    func addLocalFiles(_ urls: [URL]) {
        var existing = Set(tracks.compactMap { $0.url?.path })
        var addedFirst: Int?
        for u in urls where !existing.contains(u.path) {
            existing.insert(u.path)
            if addedFirst == nil { addedFirst = tracks.count }
            tracks.append(Track(url: u, builtInTitleKey: nil))
        }
        UserDefaults.standard.set(tracks.filter { !$0.isBuiltIn }.compactMap { $0.url?.path }, forKey: savedURLsKey)
        if let first = addedFirst {
            currentIndex = first
            playCurrent()
        } else {
            onStateChange?()
        }
    }

    func playCurrent() {
        resumeTask?.cancel()
        resumeTask = nil
        wantsPlayback = currentTrack.url != nil
        if !wantsPlayback {
            if !workspaceSuspended { releasePlayer() }
            isPlaying = false
        } else if !workspaceSuspended {
            isPlaying = startCurrentTrack()
            wantsPlayback = isPlaying
        }
        onStateChange?()
    }

    func suspendForWorkspace() {
        guard !workspaceSuspended else { return }
        workspaceSuspended = true
        resumeTask?.cancel()
        resumeTask = nil
        if let filePlayer, let url = filePlayer.url {
            resumePoint = (url, filePlayer.currentTime)
            filePlayer.delegate = nil
            filePlayer.pause()
        }
        isPlaying = false
        onStateChange?()
    }

    func resumeAfterWorkspaceSuspension() {
        guard workspaceSuspended else { return }
        workspaceSuspended = false
        guard wantsPlayback else { return }

        // Audio routes can take longer than the display to reappear after wake.
        resumeTask = Task { [weak self] in
            for delay: Duration in [.milliseconds(250), .milliseconds(650), .seconds(1.5)] {
                do { try await Task.sleep(for: delay) } catch { return }
                guard !Task.isCancelled, let self, self.wantsPlayback, !self.workspaceSuspended else { return }
                if self.startCurrentTrack() {
                    self.isPlaying = true
                    self.resumeTask = nil
                    self.onStateChange?()
                    return
                }
            }
            self?.wantsPlayback = false
            self?.resumeTask = nil
            self?.onStateChange?()
        }
    }

    private func startCurrentTrack() -> Bool {
        guard let url = currentTrack.url else {
            releasePlayer()
            return false
        }
        // Suspended players have detached delegates and must be recreated for the current audio route.
        if let filePlayer, filePlayer.delegate === self, filePlayer.url == url, !filePlayer.isPlaying {
            filePlayer.volume = volume
            if filePlayer.play() {
                resumePoint = nil
                return true
            }
            resumePoint = (url, filePlayer.currentTime)
            releasePlayer()
            return false
        }

        releasePlayer()
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.volume = volume
            if let resumePoint, resumePoint.url == url {
                player.currentTime = min(max(0, resumePoint.time), player.duration)
            }
            filePlayer = player
            guard player.play() else {
                releasePlayer()
                return false
            }
            resumePoint = nil
            return true
        } catch {
            return false
        }
    }

    private func releasePlayer() {
        filePlayer?.delegate = nil
        filePlayer?.stop()
        filePlayer = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.filePlayer === player, self.isPlaying, !self.workspaceSuspended else { return }
            if flag {
                self.nextTrack()
            } else {
                self.pause()
            }
        }
    }
}
