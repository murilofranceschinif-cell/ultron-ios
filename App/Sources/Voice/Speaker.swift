import AVFoundation

/// A voz do ULTRON: a do iPhone ou, se você escolher, a do computador.
@MainActor
final class Speaker: NSObject {
    /// 1 = normal.
    var speed = 1.0
    var voiceID: String?
    /// Gera o áudio no computador. nil = usa a voz do iPhone.
    var fromPC: (@Sendable (String) async throws -> Data)?
    /// O microfone já preparou a sessão de áudio.
    var micIsOpen = false
    var onStart: (() -> Void)?
    /// Falou tudo o que estava na fila.
    var onIdle: (() -> Void)?

    private let synth = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var queue: [(text: String, audio: Task<Data?, Never>?)] = []
    private var current: String?
    private var turn = 0
    private var wordAt = Date.distantPast
    private var ended = Date.distantPast
    private var spoken: [String] = []

    var busy: Bool { current != nil || !queue.isEmpty }

    /// As últimas falas, para não confundir a própria voz com a sua. Some logo depois que ele se cala.
    var recent: [String] { busy || ended.timeIntervalSinceNow > -2.5 ? spoken : [] }

    /// Volume da fala agora, de 0 a 1.
    var level: Float {
        if let player, player.isPlaying {
            player.updateMeters()
            return min(1, max(0, (player.averagePower(forChannel: 0) + 45) / 38))
        }
        guard synth.isSpeaking else { return 0 }
        return 0.25 + 0.7 * Float(exp(wordAt.timeIntervalSinceNow * 6))
    }

    override init() {
        super.init()
        synth.delegate = self
    }

    static var brazilian: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == "pt-BR" && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { ($0.quality.rawValue, $1.name) > ($1.quality.rawValue, $0.name) }
    }

    private var voice: AVSpeechSynthesisVoice? {
        voiceID.flatMap { AVSpeechSynthesisVoice(identifier: $0) } ?? Self.brazilian.first ?? AVSpeechSynthesisVoice(language: "pt-BR")
    }

    func say(_ text: String) {
        if !busy { spoken = [] }
        Probe.log("vai falar: \(text)")
        let make = fromPC
        queue.append((text, make.map { f in Task { try? await f(text) } }))
        next()
    }

    func hush() {
        turn += 1
        for q in queue { q.audio?.cancel() }
        queue = []
        if current != nil {
            ended = Date()
            Probe.log("calou")
        }
        current = nil
        synth.stopSpeaking(at: .immediate)
        player?.stop()
        player = nil
        release()
    }

    private func next() {
        guard current == nil, !queue.isEmpty else { return }
        let item = queue.removeFirst()
        current = item.text
        turn += 1
        let mine = turn
        spoken = (spoken + [item.text]).suffix(6)
        guard let audio = item.audio else { return speakHere(item.text) }
        Task {
            let data = await audio.value
            guard mine == self.turn else { return }
            guard let data, self.play(data) else { return self.speakHere(item.text) } // o computador não gerou: usa a voz do iPhone
        }
    }

    private func prepareSession() {
        guard !micIsOpen else { return }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? s.setActive(true)
    }

    private func release() {
        guard !micIsOpen else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func speakHere(_ text: String) {
        prepareSession()
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        u.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate,
                                                             AVSpeechUtteranceDefaultSpeechRate * Float(1 + (speed - 1) * 0.4)))
        u.pitchMultiplier = 0.92
        u.postUtteranceDelay = 0.05
        Probe.log("voz: \(u.voice?.name ?? "nenhuma") \(u.voice?.language ?? "")")
        synth.speak(u)
        onStart?()
    }

    private func play(_ data: Data) -> Bool {
        prepareSession()
        guard let p = try? AVAudioPlayer(data: data) else { return false }
        p.delegate = self
        p.enableRate = true
        p.rate = Float(speed)
        p.isMeteringEnabled = true
        guard p.play() else { return false }
        player = p
        onStart?()
        return true
    }

    private func finished(_ stillMine: Bool) {
        guard current != nil, stillMine else { return }
        current = nil
        player = nil
        if queue.isEmpty {
            ended = Date()
            release()
            onIdle?()
        } else { next() }
    }
}

extension Speaker: AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance: AVSpeechUtterance) {
        Task { @MainActor in self.wordAt = Date() }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let text = u.speechString
        Probe.log("falou: \(text)")
        Task { @MainActor in self.finished(self.player == nil && self.current == text) }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully ok: Bool) {
        let id = ObjectIdentifier(p)
        Task { @MainActor in self.finished(self.player.map(ObjectIdentifier.init) == id) }
    }
}
