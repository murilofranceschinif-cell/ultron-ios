import AVFoundation
import Speech
import UltronCore

/// O microfone e o reconhecimento de fala em português do Brasil.
@MainActor
final class Listener {
    enum Failure: LocalizedError {
        case microphone, speech, unavailable, needsLocal, audio(String)
        var errorDescription: String? {
            switch self {
            case .microphone: "O microfone está desligado para o ULTRON. Ligue em Ajustes › Apps › ULTRON."
            case .speech: "O reconhecimento de fala está desligado para o ULTRON. Ligue em Ajustes › Apps › ULTRON."
            case .unavailable: "O reconhecimento de fala não está disponível agora. Você pode digitar."
            case .needsLocal: "Este iPhone não reconhece português sem internet, então a ativação por “Ultron” fica desligada para não mandar o som do ambiente para fora."
            case .audio(let why): "Não consegui abrir o microfone: \(why)"
            }
        }
    }

    /// Todo o texto ouvido desde o último `fresh`, e se o reconhecedor fechou o trecho.
    var onHeard: ((String, Bool) -> Void)?
    var onLost: ((Failure) -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pt-BR"))
    private let pump = MicPump()
    private var engine: AVAudioEngine?
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var text = SpokenText()
    private var localOnly = false
    private var preferLocal = true
    private var localFailed = false
    private var failures: [Date] = []
    private var configObserver: NSObjectProtocol?
    #if DEBUG && targetEnvironment(simulator)
    private var testMic: TestMic?
    private var testHeard = ""
    #endif

    var running: Bool { engine != nil }
    var worksOffline: Bool { recognizer?.supportsOnDeviceRecognition ?? false }
    /// 0 a 1, para a esfera.
    var level: Float { running ? pump.level : 0 }

    nonisolated static var allowed: Bool { AVAudioApplication.shared.recordPermission == .granted && SFSpeechRecognizer.authorizationStatus() == .authorized }

    static func askPermission() async throws {
        let mic = await microphonePermission()
        Probe.log("permissão do microfone: \(mic)")
        guard mic else { throw Failure.microphone }
        let speech = await speechPermission()
        Probe.log("permissão da fala: \(speech)")
        guard speech else { throw Failure.speech }
    }

    // Fora do ator principal: o iOS chama estas respostas em outra fila.
    private nonisolated static func microphonePermission() async -> Bool { await AVAudioApplication.requestRecordPermission() }
    private nonisolated static func speechPermission() async -> Bool {
        await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } }
    }

    /// `localOnly`: o som não pode sair do iPhone (espera por “Ultron”).
    func start(localOnly: Bool, preferLocal: Bool) throws {
        self.localOnly = localOnly
        self.preferLocal = preferLocal
        if localOnly, !worksOffline || localFailed { throw Failure.needsLocal }
        if running { return }
        #if DEBUG && targetEnvironment(simulator)
        let ready = Probe.folder != nil || recognizer?.isAvailable == true
        #else
        let ready = recognizer?.isAvailable == true
        #endif
        guard ready else { throw Failure.unavailable }
        failures = []
        do { try open() } catch let f as Failure { throw f } catch { throw Failure.audio(error.localizedDescription) }
        fresh()
    }

    private func open() throws {
        #if DEBUG && targetEnvironment(simulator)
        if Probe.folder != nil {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try AVAudioSession.sharedInstance().setActive(true)
            let mic = TestMic(), pump = self.pump
            mic.start({ pump.take($0) }, word: { [weak self] w in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.testHeard += (self.testHeard.isEmpty ? "" : " ") + w
                        self.got(self.generation, self.testHeard, false, false, true)
                    }
                }
            })
            testMic = mic
            engine = AVAudioEngine()
            return
        }
        #endif
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP])
        try session.setActive(true)
        let e = AVAudioEngine()
        // Cancelamento de eco: o ULTRON não ouve a própria voz. Se o aparelho não tiver, o texto ainda é filtrado.
        try? e.inputNode.setVoiceProcessingEnabled(true)
        e.inputNode.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
        _ = e.mainMixerNode
        let format = e.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Failure.audio("nenhum microfone encontrado") }
        pump.install(on: e.inputNode, format: format)
        e.prepare()
        do { try e.start() } catch {
            e.inputNode.removeTap(onBus: 0)
            throw error
        }
        engine = e
        // Fone conectado ou retirado: o motor para e precisa ser aberto de novo.
        configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reopen() }
        }
    }

    private func close() {
        #if DEBUG && targetEnvironment(simulator)
        if let testMic {
            testMic.stop()
            self.testMic = nil
            engine = nil
            return
        }
        #endif
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func reopen() {
        guard running else { return }
        close()
        do {
            try open()
            fresh()
        } catch { lost(.audio(error.localizedDescription)) }
    }

    /// Começa um reconhecimento novo, sem fechar o microfone.
    func fresh() {
        #if DEBUG && targetEnvironment(simulator)
        if testMic != nil {
            generation += 1
            text = SpokenText()
            testHeard = ""
            return
        }
        #endif
        guard running, let recognizer else { return }
        generation += 1
        let mine = generation
        task?.cancel()
        text = SpokenText()
        let r = SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults = true
        r.taskHint = .dictation
        r.addsPunctuation = true
        r.contextualStrings = ["Ultron"]
        r.requiresOnDeviceRecognition = localOnly || (preferLocal && worksOffline && !localFailed)
        let wasLocal = r.requiresOnDeviceRecognition
        pump.request = r
        task = Self.recognize(recognizer, r) { [weak self] heard, final, failed in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.got(mine, heard, final, failed, wasLocal) }
            }
        }
    }

    private nonisolated static func recognize(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest,
                                              _ done: @escaping @Sendable (String?, Bool, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            if let error { Probe.log("erro do reconhecedor: \((error as NSError).domain) \((error as NSError).code) \(error.localizedDescription)") }
            done(result?.bestTranscription.formattedString, result?.isFinal ?? false, error != nil)
        }
    }

    private func got(_ from: Int, _ heard: String?, _ final: Bool, _ failed: Bool, _ local: Bool) {
        guard from == generation, running else { return }
        if let heard {
            Probe.log("ouviu (\(local ? "no aparelho" : "pela Apple")\(final ? ", fim" : "")): \(heard)")
            onHeard?(text.add(heard), final)
            return
        }
        guard failed else { return }
        // “Nenhuma fala” também chega como erro: recomeça. Vários erros seguidos são um problema de verdade.
        failures = failures.filter { $0.timeIntervalSinceNow > -4 } + [Date()]
        if failures.count >= 3 {
            guard local, !localFailed else { return lost(.unavailable) }
            localFailed = true // o português deste iPhone ainda não foi baixado
            failures = []
            if localOnly { return lost(.needsLocal) }
        }
        let mine = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            MainActor.assumeIsolated { if let self, self.generation == mine { self.fresh() } }
        }
    }

    private func lost(_ why: Failure) {
        stop()
        onLost?(why)
    }

    func stop() {
        generation += 1
        task?.cancel()
        task = nil
        pump.request = nil
        close()
    }
}

/// Recebe o som na fila de áudio, longe da tela.
private final class MicPump: @unchecked Sendable {
    private let lock = NSLock()
    private var _request: SFSpeechAudioBufferRecognitionRequest?
    private var _level: Float = 0

    var request: SFSpeechAudioBufferRecognitionRequest? {
        get { lock.withLock { _request } }
        set {
            let old = lock.withLock { () -> SFSpeechAudioBufferRecognitionRequest? in
                defer { _request = newValue }
                return _request
            }
            old?.endAudio()
        }
    }
    var level: Float { lock.withLock { _level } }

    func install(on node: AVAudioInputNode, format: AVAudioFormat) {
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { [self] buffer, _ in take(buffer) }
    }

    func take(_ buffer: AVAudioPCMBuffer) {
        guard let mono = Self.firstChannel(buffer), let samples = mono.floatChannelData?[0], mono.frameLength > 0 else { return }
        var sum: Float = 0
        for i in 0..<Int(mono.frameLength) { sum += samples[i] * samples[i] }
        let db = 10 * log10(max(1e-9, sum / Float(mono.frameLength)))
        let now = min(1, max(0, (db + 50) / 35))
        let r = lock.withLock { () -> SFSpeechAudioBufferRecognitionRequest? in
            _level += (now - _level) * (now > _level ? 0.6 : 0.2)
            return _request
        }
        r?.append(mono)
    }

    /// Com cancelamento de eco, o iPhone pode entregar vários canais; só o primeiro é a voz limpa.
    private static func firstChannel(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if b.format.channelCount == 1 { return b }
        guard let from = b.floatChannelData, !b.format.isInterleaved,
              let f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: b.format.sampleRate, channels: 1, interleaved: false),
              let out = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: b.frameLength), let to = out.floatChannelData else { return nil }
        out.frameLength = b.frameLength
        to[0].update(from: from[0], count: Int(b.frameLength))
        return out
    }
}
