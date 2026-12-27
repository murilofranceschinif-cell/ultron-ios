import AVFoundation
import Network
import Observation
import SwiftUI
import UltronCore

/// Junta tudo: o que está na tela, a conversa, a voz, a memória e o computador.
@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    // MARK: Na tela

    var prefs: Preferences { didSet { prefsChanged(oldValue) } }
    private(set) var turns: [Turn] = []
    /// A resposta que está chegando.
    private(set) var live = ""
    /// “Consultando a agenda”, “Aguardando sua confirmação”.
    private(set) var status: String?
    private(set) var answeredBy: String?
    /// Aviso curto, com o que fazer.
    var notice: String?
    private(set) var phase: VoiceFlow.Phase = .idle
    private(set) var transcript = ""
    private(set) var pcState: PCState = .unlinked
    private(set) var pcHost: String?
    private(set) var online = true
    private(set) var savedKeys: Set<Provider> = []
    private(set) var conversation = UUID()
    var locked: Bool

    let confirm = ConfirmCenter()
    let memory: MemoryStore
    let history: HistoryStore
    let log: ActionLog

    // MARK: Por dentro

    @ObservationIgnored private let http = URLSessionTransport()
    @ObservationIgnored private let pc: PCLink
    @ObservationIgnored let listener = Listener()
    @ObservationIgnored let speaker = Speaker()
    @ObservationIgnored let local: LocalModel?
    @ObservationIgnored private var assistant: Assistant!
    @ObservationIgnored private var flow: VoiceFlow
    @ObservationIgnored private var answering: Task<Void, Never>?
    @ObservationIgnored private var answerID = UUID()
    @ObservationIgnored private var answerDone = true
    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var pcLoop: Task<Void, Never>?
    @ObservationIgnored private let network = NWPathMonitor()
    @ObservationIgnored private var visible = false
    // Para a esfera
    @ObservationIgnored private var tools = 0
    @ObservationIgnored private var thinkingSince = Date.distantPast
    @ObservationIgnored private var wokeAt = Date.distantPast
    @ObservationIgnored private var doneAt = Date.distantPast
    @ObservationIgnored private var failedAt = Date.distantPast

    private init() {
        let test = ProcessInfo.processInfo.arguments.contains("-teste")
        if test || UserDefaults.standard.object(forKey: "installed") == nil {
            Vault.forgetEverything()
            if test { ["brain", "persona", "voice", "memory", "lock", "onboarded"].forEach { UserDefaults.standard.removeObject(forKey: $0) } }
            UserDefaults.standard.set(true, forKey: "installed")
        }
        let p = Preferences.load()
        prefs = p
        locked = p.lock
        flow = VoiceFlow(options: p.voice.flow)

        let folder = (test ? URL.temporaryDirectory.appending(path: UUID().uuidString) : URL.applicationSupportDirectory).appending(path: "ULTRON")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        memory = MemoryStore(url: folder.appending(path: "memorias.json"), enabled: p.memory)
        history = HistoryStore(url: folder.appending(path: "conversas.json"))
        log = ActionLog(url: folder.appending(path: "acoes.json"))
        let address = Vault.pc
        pc = PCLink(http: http, address: address)
        pcHost = address?.host
        pcState = address == nil ? .unlinked : .checking
        local = AppleModel.make()
        savedKeys = Set(Vault.allKeys().keys)

        let tools = CoreTools.all(http: http, memory: memory, history: history, homeCity: { Preferences.load().persona.homeCity })
            + PhoneTools.all() + AgendaTools.all() + AlarmTools.all() + [AskPC(pc: pc, confirmer: confirm)]
        assistant = Assistant(http: http, tools: tools, memory: memory, log: log, pc: pc, local: local, confirmer: confirm) {
            await MainActor.run { () -> Assistant.Config in
                let p = AppModel.shared.prefs
                return Assistant.Config(brain: p.brain, persona: p.persona, keys: Vault.allKeys())
            }
        }
        wire()
    }

    private func wire() {
        listener.onHeard = { [weak self] text, final in
            guard let self else { return }
            self.perform(self.flow.heard(text, final: final, said: self.speaker.recent, self.now))
        }
        listener.onLost = { [weak self] why in
            guard let self else { return }
            self.notice = why.localizedDescription
            Probe.log("microfone perdido: \(why.localizedDescription)")
            self.perform(self.flow.micLost(self.now))
        }
        speaker.onStart = { [weak self] in
            self?.flow.startedSpeaking()
            self?.show()
        }
        speaker.onIdle = { [weak self] in
            guard let self else { return }
            if self.flow.confirming { self.listener.fresh() } // ouve o “sim” sem o eco da pergunta
            self.maybeFinish()
        }
        confirm.onAsk = { [weak self] request in self?.asked(request) }
        confirm.onClose = { [weak self] in 
            self?.flow.confirmationClosed()
            self?.syncMic(fresh: false)
        }
        applyVoice()

        network.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let back = up && !self.online
                self.online = up
                if back { await self.checkPC() }
            }
        }
        network.start(queue: DispatchQueue(label: "rede"))
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let type = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            MainActor.assumeIsolated {
                guard let self else { return }
                if type == .began { // uma ligação chegou: solta o microfone e se cala
                    self.cancelAnswer()
                    _ = self.flow.stop(self.now)
                    self.perform(self.flow.setVisible(false, self.now))
                } else { self.perform(self.flow.setVisible(self.visible, self.now)) }
            }
        }
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func prefsChanged(_ old: Preferences) {
        guard prefs != old else { return }
        prefs.save(changedFrom: old)
        if prefs.voice != old.voice { applyVoice() }
        if prefs.voice.flow != old.voice.flow {
            flow.options = prefs.voice.flow
            if !prefs.voice.flow.wakeWord, flow.phase == .waiting { _ = flow.setVisible(false, now) }
            perform(flow.setVisible(visible, now))
        }
        if prefs.memory != old.memory {
            let on = prefs.memory
            Task { await memory.setEnabled(on) }
        }
    }

    private func applyVoice() {
        speaker.speed = prefs.voice.speed
        speaker.voiceID = prefs.voice.voiceID
        let pc = self.pc
        if prefs.voice.fromPC && pcState.isOnline { speaker.fromPC = { try await pc.speech($0) } } else { speaker.fromPC = nil }
    }

    // MARK: - Voz

    /// O microfone e a esfera.
    func tapMic() {
        notice = nil
        Probe.log("tocou no microfone; permitido: \(Listener.allowed)")
        if flow.phase == .listening { return perform(flow.tap(now)) }
        guard Listener.allowed else {
            Task {
                do {
                    try await Listener.askPermission()
                    self.perform(self.flow.tap(self.now))
                } catch { self.notice = error.localizedDescription }
            }
            return
        }
        perform(flow.tap(now))
    }

    /// Parar tudo: a voz, a resposta e o que ainda não foi feito.
    func stop() { perform(flow.stop(now)) }

    func startListening() {
        if flow.phase == .idle || flow.phase == .waiting { tapMic() }
    }

    private func perform(_ effects: [VoiceFlow.Effect]) {
        var fresh = false
        for e in effects {
            switch e {
            case .fresh: fresh = true
            case .send(let text): ask(text, spoken: true)
            case .stopAnswer: cancelAnswer()
            case .confirm(let yes): if let id = confirm.pending?.id { confirm.answer(yes, to: id) }
            case .woke:
                wokeAt = Date()
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            case .gaveUp: break
            }
        }
        syncMic(fresh: fresh)
        show()
        tick()
    }

    private func syncMic(fresh: Bool) {
        guard flow.wantsMic else {
            if listener.running {
                listener.stop()
                speaker.micIsOpen = false
                if !speaker.busy { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
            }
            return
        }
        // Esperando o nome, o som do ambiente nunca sai do iPhone.
        let waiting = flow.phase == .waiting
        if waiting, !Listener.allowed { return perform(flow.micLost(now)) }
        do {
            let was = listener.running
            try listener.start(localOnly: waiting, preferLocal: prefs.voice.onDevice)
            speaker.micIsOpen = true
            if was, fresh { listener.fresh() }
        } catch {
            notice = error.localizedDescription
            Probe.log("microfone não abriu: \(error.localizedDescription)")
            listener.stop()
            speaker.micIsOpen = false
            perform(flow.micLost(now))
            if waiting, case Listener.Failure.needsLocal = error { prefs.voice.flow.wakeWord = false }
        }
    }

    private func show() {
        if phase != flow.phase {
            Probe.log("fase \(flow.phase.rawValue)")
            if flow.phase == .thinking { thinkingSince = Date() }
            phase = flow.phase
            UIApplication.shared.isIdleTimerDisabled = phase != .idle && phase != .waiting
        }
        if transcript != flow.transcript { transcript = flow.transcript }
    }

    private func tick() {
        guard flow.phase != .idle, ticking == nil else { return }
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                guard let self else { return }
                if self.flow.phase == .idle { break }
                let effects = self.flow.tick(self.now)
                if !effects.isEmpty { self.perform(effects) }
            }
            self?.ticking = nil
        }
    }

    private func asked(_ request: ActionRequest) {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        guard flow.byVoice else { return }
        // Com texto de fora na conversa, um “sim” falado não basta: precisa do toque na tela.
        let byTouch = request.warning != nil && request.tool != "ask_pc"
        speaker.say(request.summary)
        speaker.say(byTouch ? "Confirme na tela." : "Posso fazer?")
        guard !byTouch else { return }
        flow.askConfirmation()
        syncMic(fresh: true)
    }

    // MARK: - Conversa

    func send(_ typed: String) {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        cancelAnswer()
        perform(flow.typed().filter { $0 != .stopAnswer })
        ask(text, spoken: false)
    }

    private func ask(_ text: String, spoken: Bool) {
        notice = nil
        let before = turns.filter { $0.speaker != .note }.map { ChatMessage($0.speaker == .user ? .user : .assistant, $0.text) }
        add(Turn(speaker: .user, text: text))
        live = ""
        status = nil
        answeredBy = nil
        tools = 0
        answerDone = false
        let id = UUID()
        answerID = id
        let speaks = prefs.voice.speaks == .always || (prefs.voice.speaks == .whenSpoken && spoken)
        let stream = assistant.respond(to: text, history: before, conversation: conversation, spoken: speaks)
        answering = Task { [weak self] in
            var sentences = Speech.Sentences()
            for await event in stream {
                guard let self, self.answerID == id else { return }
                switch event {
                case .text(let t):
                    self.live += t
                    self.status = nil
                    if speaks { for s in sentences.add(t) { self.speaker.say(s) } }
                case .status(let s): self.status = s
                case .toolStarted: self.tools += 1
                case .toolEnded(_, let ok):
                    self.tools = max(0, self.tools - 1)
                    if !ok { self.failedAt = Date() }
                case .answeredBy(let who): self.answeredBy = who
                case .note(let why):
                    self.failedAt = Date()
                    self.add(Turn(speaker: .note, text: why))
                    if speaks { self.speaker.say(Speech.speakable(why)) }
                }
            }
            guard let self, self.answerID == id else { return }
            if speaks, let rest = sentences.flush() { self.speaker.say(rest) }
            self.keepReply()
            self.answerDone = true
            self.maybeFinish()
        }
    }

    private func maybeFinish() {
        guard answerDone, !speaker.busy, flow.phase == .thinking || flow.phase == .speaking else { return }
        if failedAt.timeIntervalSinceNow < -3 { doneAt = Date() }
        status = nil
        perform(flow.finished(now))
        syncPC()
    }

    private func keepReply(cut: Bool = false) {
        let text = live.trimmingCharacters(in: .whitespacesAndNewlines)
        live = ""
        if !text.isEmpty { add(Turn(speaker: .ultron, text: cut ? text + " …" : text)) }
    }

    private func cancelAnswer() {
        answerID = UUID()
        answering?.cancel()
        answering = nil
        speaker.hush()
        keepReply(cut: true)
        answerDone = true
        status = nil
        tools = 0
        if let id = confirm.pending?.id { confirm.answer(false, to: id) }
    }

    private func add(_ turn: Turn) {
        Probe.log("\(turn.speaker == .user ? "você" : turn.speaker == .ultron ? "ultron" : "aviso"): \(turn.text)")
        turns.append(turn)
        let id = conversation, linked = pcHost != nil
        Task { await history.append([turn], to: id, queue: linked) }
    }

    func newConversation() {
        stop()
        conversation = UUID()
        turns = []
        answeredBy = nil
        notice = nil
    }

    func open(_ c: Conversation) {
        stop()
        conversation = c.id
        turns = c.turns
        answeredBy = nil
    }

    func forget(_ id: UUID) async {
        await history.delete(id)
        if id == conversation { newConversation() }
    }

    static let shortcuts = UUID(uuidString: "00000000-0000-0000-0000-0000000000AD")!

    /// Pergunta vinda da Siri ou dos Atalhos, sem abrir a tela.
    func answerShortcut(_ text: String) async -> String {
        if pcHost != nil, !pcState.isOnline { await checkPC() }
        var reply = "", note = ""
        for await e in assistant.respond(to: text, history: [], conversation: Self.shortcuts, spoken: true) {
            if case .text(let t) = e { reply += t }
            if case .note(let n) = e { note = n }
        }
        let said = Speech.speakable(reply.isEmpty ? note : reply)
        let isNew = await history.conversation(Self.shortcuts) == nil
        await history.append([Turn(speaker: .user, text: text), Turn(speaker: reply.isEmpty ? .note : .ultron, text: said)], to: Self.shortcuts, queue: pcHost != nil)
        if isNew { await history.rename(Self.shortcuts, "Siri e Atalhos") }
        return said.isEmpty ? "Não consegui responder agora." : said
    }

    // MARK: - Chaves

    func setKey(_ p: Provider, _ value: String?) throws {
        try Vault.setKey(p, value?.trimmingCharacters(in: .whitespacesAndNewlines))
        savedKeys = Set(Vault.allKeys().keys)
    }

    /// nil = funcionou; senão, o motivo em português.
    func test(_ p: Provider) async -> String? {
        var b = prefs.brain
        b.paidEnabled.insert(p)
        b.disabled.remove(p)
        b.preferred = p
        guard let route = b.cloudRoutes(keys: Vault.allKeys()).first(where: { $0.name == p.name }) else { return "Falta preencher a chave, o endereço ou o modelo." }
        return await ModelClient(http: http).tryRoute(route)
    }

    // MARK: - Computador

    func link(_ address: PCAddress) async throws -> PCState {
        try Vault.setPC(address)
        await pc.setAddress(address)
        pcHost = address.host
        await checkPC()
        watchPC()
        return pcState
    }

    func unlink() async throws {
        try Vault.setPC(nil)
        await pc.setAddress(nil)
        pcHost = nil
        pcState = .unlinked
        applyVoice()
    }

    /// Copia as chaves gratuitas do computador. Devolve quais vieram.
    func copyFreeKeys() async throws -> [Provider] {
        let keys = try await pc.freeKeys()
        for (p, k) in keys { try setKey(p, k) }
        return keys.keys.sorted { $0.name < $1.name }
    }

    func pcTools() async throws -> [PCLink.Tool] { try await pc.tools() }

    func checkPC() async {
        guard pcHost != nil else { return }
        let was = pcState.isOnline
        let s = await pc.check()
        guard pcHost != nil else { return }
        if pcState != s { pcState = s }
        if was != s.isOnline { applyVoice() }
        if s.isOnline { _ = try? await pc.sync(history) }
    }

    private func syncPC() {
        guard pcState.isOnline else { return }
        Task { _ = try? await pc.sync(history) }
    }

    /// Só com o app na tela: confere o computador a cada 15 segundos e junta o histórico.
    private func watchPC() {
        pcLoop?.cancel()
        guard visible, pcHost != nil else { return }
        pcLoop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkPC()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    // MARK: - Tela visível ou não

    func scene(_ s: ScenePhase) {
        switch s {
        case .active:
            visible = true
            if !locked { perform(flow.setVisible(true, now)) }
            watchPC()
        case .background:
            visible = false
            if prefs.lock { locked = true }
            pcLoop?.cancel()
            perform(flow.setVisible(false, now))
        default: break
        }
    }

    func unlocked() {
        locked = false
        perform(flow.setVisible(visible, now))
    }

    // MARK: - Esfera

    func orb() -> OrbInput {
        let amp = speaker.level, hear = flow.phase == .listening ? listener.level : 0
        func ago(_ d: Date) -> Double { -d.timeIntervalSinceNow }
        let state: OrbState
        if ago(failedAt) < 2.6, flow.phase != .listening { state = .error }
        else if ago(wokeAt) < 0.7 { state = .wake }
        else {
            switch flow.phase {
            case .listening: state = .listen
            case .speaking where speaker.busy: state = .speak
            case .thinking, .speaking:
                let t = ago(thinkingSince)
                state = tools > 0 || confirm.pending != nil ? .tool : t < 1.5 ? .easy : t < 6 ? .normal : .hard
            default: state = ago(doneAt) < 1.8 ? .success : .idle
            }
        }
        return OrbInput(state: state, amp: amp, listen: hear, sinceWake: Float(min(100, ago(wokeAt))), sinceDone: Float(min(100, ago(doneAt))))
    }
}

struct OrbInput {
    var state = OrbState.idle
    var amp: Float = 0, listen: Float = 0
    var sinceWake: Float = 100, sinceDone: Float = 100
}
